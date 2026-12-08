<?php
/**
 * Router — intercepts /frontman/* requests at the WordPress level.
 *
 * Uses parse_request to catch requests before WordPress tries to resolve
 * them as posts/pages. This means the client can call the same paths as
 * all other Frontman adapters:
 *
 *   GET  /frontman                        → Serve the UI (preview: homepage)
 *   GET  /about/frontman                  → Serve the UI (preview: /about)
 *   GET  /frontman/tools                  → Tool list
 *   GET  /frontman/plugin-update          → Plugin update status
 *   POST /frontman/tools/call             → Dispatch tool call (SSE)
 *   POST /frontman/resolve-source-location → Not supported in WordPress PHP mode
 *
 * Suffix-based routing: appending /frontman to any WordPress URL opens
 * the Frontman UI with that page loaded in the web preview. The browser
 * URL stays in sync as the user navigates within the preview iframe.
 *
 * Every route is guarded by Frontman_Auth::check() — only logged-in
 * administrators can access any Frontman endpoint.
 *
 * @package Frontman
 */

declare(strict_types=1);

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

class Frontman_Router {
	private Frontman_Tools    $tools;
	private Frontman_UI       $ui;

	public function __construct(
		Frontman_Tools $tools,
		Frontman_UI $ui
	) {
		$this->tools    = $tools;
		$this->ui       = $ui;
	}

	/**
	 * Register hooks.
	 */
	public function register(): void {
		add_action( 'parse_request', [ $this, 'intercept' ], 1 );
		add_action( 'rest_api_init', static function(): void {
			$permission = static function() {
				wp_get_current_user();
				global $wp_rest_application_password_uuid;
				if ( empty( $wp_rest_application_password_uuid ) || ! current_user_can( 'manage_options' )
					|| ! Frontman_Sentry::sanitize_enabled( get_option( 'frontman_mcp_enabled', false ) ) ) {
					return new WP_Error( 'frontman_mcp_forbidden', 'MCP access denied.', [ 'status' => 403 ] );
				}
				return true;
			};
			register_rest_route( 'frontman/v1', '/tools', [
				'methods' => 'GET',
				'permission_callback' => $permission,
				'callback' => static function() {
					return [ 'tools' => Frontman_Tools::instance()->all_definitions() ];
				},
			] );
			register_rest_route( 'frontman/v1', '/tools/call', [
				'methods' => 'POST',
				'permission_callback' => $permission,
				'callback' => static function( WP_REST_Request $request ) {
					$tools = Frontman_Tools::instance();
					$name = $request->get_param( 'name' );
					$tool = is_string( $name ) ? $tools->get( $name ) : null;
					if ( ! $tool ) {
						return new WP_Error( 'frontman_mcp_forbidden', 'MCP access denied.', [ 'status' => 403 ] );
					}
					$body = json_decode( $request->get_body() );
					if ( ! is_object( $body ) || ! isset( $body->arguments ) || ! is_object( $body->arguments ) ) {
						return new WP_Error( 'frontman_mcp_arguments', 'Invalid tool arguments.', [ 'status' => 400 ] );
					}
					try {
						return $tools->call( $name, $tools->sanitize_input( $name, $body->arguments, true ) );
					} catch ( Frontman_Tool_Error $e ) {
						return new WP_Error( 'frontman_mcp_arguments', $e->getMessage(), [ 'status' => 400 ] );
					}
				},
			] );
		} );
	}

	/**
	 * Intercept Frontman requests before WordPress resolves them.
	 *
	 * Handles two route styles:
	 *   Prefix: /frontman/tools, /frontman/tools/call (API endpoints)
	 *   Suffix: /any/path/frontman (UI with that path in the web preview)
	 */
	public function intercept( \WP $wp ): void {
		Frontman_Sentry::boundary( 'request', function () use ( $wp ): void {
			$this->dispatch( $wp );
		} );
	}

	private function dispatch( \WP $wp ): void {
		$request_uri = $this->get_request_path();
		$method      = isset( $_SERVER['REQUEST_METHOD'] ) ? strtoupper( sanitize_key( wp_unslash( $_SERVER['REQUEST_METHOD'] ) ) ) : 'GET';
		$route       = $this->classify_route( $request_uri, $method );
		if ( 'none' === $route['type'] ) {
			return;
		}

		$auth = Frontman_Auth::check();
		if ( is_wp_error( $auth ) ) {
			Frontman_Auth::send_error( $auth, 'prefix' === $route['type'] );
		}

		if ( 'prefix' === $route['type'] ) {
			$sub_path = $route['subPath'];
			$body = $method === 'POST' ? $this->read_json_body() : [];

			switch ( true ) {
				case $method === 'GET' && $sub_path === 'tools':
					$this->handle_get_tools();
					exit;

				case $method === 'GET' && $sub_path === 'plugin-update':
					$this->handle_get_update();
					exit;

				case $method === 'GET' && $sub_path === 'mcp/status':
					header( 'Cache-Control: no-store, private' );
					wp_send_json( [ 'catalog_url' => get_rest_url( null, 'frontman/v1/tools' ), 'enabled' => Frontman_Sentry::sanitize_enabled( get_option( 'frontman_mcp_enabled', false ) ) ] );
					exit;

				case $method === 'POST' && $sub_path === 'tools/call':
					$this->handle_tool_call( $body );
					exit;

				case $method === 'POST' && in_array( $sub_path, [ 'mcp/connect', 'mcp/connect-if-enabled' ], true ):
					$this->handle_mcp_connect( 'mcp/connect' === $sub_path );
					exit;

				case $method === 'POST' && in_array( $sub_path, [ 'mcp/enable', 'mcp/disable' ], true ):
					$enabled = 'mcp/enable' === $sub_path;
					update_option( 'frontman_mcp_enabled', $enabled );
					$saved = Frontman_Sentry::sanitize_enabled( get_option( 'frontman_mcp_enabled', false ) );
					header( 'Cache-Control: no-store, private' );
					if ( $saved !== $enabled ) {
						wp_send_json( [ 'error' => 'Could not save MCP access. Check your WordPress settings and try again.' ], 500 );
					}
					wp_send_json( [ 'enabled' => $saved ] );
					exit;

				case $method === 'POST' && $sub_path === 'resolve-source-location':
					$this->handle_resolve_source_location();
					exit;

				case $method === 'OPTIONS':
					status_header( 204 );
					exit;

				default:
					wp_send_json( [ 'error' => 'Not found' ], 404 );
			}
		}

		$suffix_prefix = $route['prefix'];

		$canonical = $this->get_canonical_redirect( $suffix_prefix );
		if ( $canonical !== null ) {
			wp_safe_redirect( Frontman_UI::url( $canonical ), 302 );
			exit;
		}

		$preview_path = ( $suffix_prefix === '' ) ? '/' : '/' . $suffix_prefix;
		$this->ui->render_page( $preview_path );
		exit;
	}

	/**
	 * Classify a request path as a prefix API route, suffix UI route, or neither.
	 *
	 * @return array{type:string, subPath?:string, prefix?:string}
	 */
	private function classify_route( string $request_uri, string $method ): array {
		if ( 'GET' === $method ) {
			$suffix_prefix = $this->get_suffix_prefix( $request_uri );
			if ( null !== $suffix_prefix ) {
				return [
					'type'   => 'suffix',
					'prefix' => $suffix_prefix,
				];
			}
		}

		if ( preg_match( '#^/frontman/(.+)$#', $request_uri, $matches ) ) {
			return [
				'type'    => 'prefix',
				'subPath' => $matches[1],
			];
		}

		return [ 'type' => 'none' ];
	}

	/**
	 * Extract the prefix path from a suffix-based UI route.
	 *
	 * Mirrors FrontmanCore__Middleware.getSuffixRoutePrefix().
	 *
	 * /frontman           → '' (bare route, preview homepage)
	 * /about/frontman     → 'about'
	 * /blog/post/frontman → 'blog/post'
	 * /frontman/tools     → null (not a suffix route — has sub-path)
	 *
	 * @return string|null The prefix path (may be empty), or null if not a suffix route.
	 */
	private function get_suffix_prefix( string $path ): ?string {
		$base = 'frontman';

		if ( $path === '/' . $base ) {
			return '';
		}

		$suffix = '/' . $base;
		if ( substr( $path, -strlen( $suffix ) ) === $suffix ) {
			$prefix = substr( $path, 1, strlen( $path ) - 1 - strlen( $suffix ) );
			return $prefix;
		}

		return null;
	}

	/**
	 * Detect nested /frontman/frontman segments and return canonical path.
	 *
	 * Mirrors FrontmanCore__Middleware.getCanonicalRedirect().
	 * Prevents frontman-in-frontman loops when the iframe navigates
	 * to a URL that already contains /frontman.
	 *
	 * @return string|null Canonical path to redirect to, or null if already canonical.
	 */
	private function get_canonical_redirect( string $prefix_path ): ?string {
		$base   = 'frontman';
		$suffix = '/' . $base;

		if ( $prefix_path === $base ) {
			return '/' . $base;
		}

		if ( substr( $prefix_path, -strlen( $suffix ) ) === $suffix ) {
			$stripped = substr( $prefix_path, 0, strlen( $prefix_path ) - strlen( $suffix ) );
			return ( $stripped === '' ) ? '/' . $base : '/' . $stripped . '/' . $base;
		}

		if ( strpos( $prefix_path, $base . '/' ) === 0 ) {
			$rest = substr( $prefix_path, strlen( $base ) + 1 );
			return ( $rest === '' ) ? '/' . $base : '/' . $rest . '/' . $base;
		}

		return null;
	}

	/**
	 * Get the request path relative to the site root.
	 *
	 * Handles WordPress installed in a subdirectory (e.g. /blog/frontman).
	 */
	private function get_request_path(): string {
		$request_uri = isset( $_SERVER['REQUEST_URI'] ) ? wp_unslash( $_SERVER['REQUEST_URI'] ) : '/';

		$path = strtok( $request_uri, '?' );
		if ( false === $path ) {
			$path = '/';
		}

		$home_url_parts = wp_parse_url( home_url() );
		$home_path      = is_array( $home_url_parts ) ? ( $home_url_parts['path'] ?? '' ) : '';
		if ( $home_path !== '' && $home_path !== '/' ) {
			$home_path = rtrim( $home_path, '/' );
			if ( strpos( $path, $home_path ) === 0 ) {
				$path = (string) substr( $path, strlen( $home_path ) );
			}
		}

		if ( '/index.php' === $path ) {
			$path = '/';
		} elseif ( 0 === strpos( $path, '/index.php/' ) ) {
			$path = substr( $path, strlen( '/index.php' ) );
		}

		$path = rtrim( $path, '/' );

		if ( $path === '' || $path[0] !== '/' ) {
			$path = '/' . $path;
		}

		return $path;
	}

	/**
	 * Read JSON body from the request. Decoded values are sanitized against the
	 * destination tool schema before dispatch in handle_tool_call().
	 */
	private function read_json_body(): array {
		if ( ! current_user_can( 'manage_options' ) ) {
			Frontman_Auth::send_error(
				new \WP_Error(
					'frontman_forbidden',
					__( 'Insufficient permissions. Administrator access required.', 'frontman-agentic-ai-editor' ),
					[ 'status' => 403 ]
				),
				true
			);
		}

		$nonce = Frontman_Auth::request_nonce();
		if ( '' === $nonce || ! wp_verify_nonce( $nonce, Frontman_Auth::nonce_action() ) ) {
			Frontman_Auth::send_error(
				new \WP_Error(
					'' === $nonce ? 'frontman_missing_nonce' : 'frontman_invalid_nonce',
					'' === $nonce ? __( 'Missing request nonce.', 'frontman-agentic-ai-editor' ) : __( 'Invalid request nonce.', 'frontman-agentic-ai-editor' ),
					[ 'status' => 403 ]
				),
				true
			);
		}

		$raw = file_get_contents( 'php://input' );
		if ( ! is_string( $raw ) || '' === $raw ) {
			return [];
		}

		$data = json_decode( $raw, true );
		if ( ! is_array( $data ) ) {
			$raw  = (string) wp_check_invalid_utf8( $raw, true );
			$data = json_decode( $raw, true );
			if ( is_array( $data ) && isset( $data['name'] ) && is_string( $data['name'] )
				&& in_array( sanitize_key( $data['name'] ), array_merge( [ 'wp_read_seo', 'wp_update_seo', 'wp_read_public_file', 'wp_write_public_file' ], Frontman_Tool_Seo::ARCHIVE_TOOLS ), true ) ) {
				return [];
			}
		}
		if ( is_array( $data ) ) {
			$typed = json_decode( $raw );
			foreach ( [ 'arguments', 'input' ] as $key ) {
				if ( $typed instanceof \stdClass && property_exists( $typed, $key ) ) {
					$data[ $key ] = $typed->$key;
				}
			}
		}
		return is_array( $data ) ? $this->sanitize_json_body( $data ) : [];
	}

	/**
	 * Validate the supported top-level JSON shape without altering tool content.
	 */
	private function sanitize_json_body( array $data ): array {
		$body = [
			'name' => sanitize_key( $data['name'] ?? '' ),
		];

		if ( array_key_exists( 'arguments', $data ) ) {
			$body['arguments'] = $data['arguments'];
		}

		if ( array_key_exists( 'input', $data ) ) {
			$body['input'] = $data['input'];
		}

		return $body;
	}

	/**
	 * Editor sign-in respects the site's MCP preference; only a manual grant may enable it.
	 */
	private function handle_mcp_connect( bool $enable_mcp ): void {
		header( 'Cache-Control: no-store, private' );
		if ( ! $enable_mcp && ! Frontman_Sentry::sanitize_enabled( get_option( 'frontman_mcp_enabled', false ) ) ) {
			wp_send_json( [ 'code' => 'frontman_mcp_disabled', 'error' => 'MCP access is turned off for this site.', 'credential_created' => false ], 409 );
		}
		$user = wp_get_current_user();
		$site_url = get_option( 'siteurl' );
		$parts = is_string( $site_url ) ? wp_parse_url( $site_url ) : false;
		if ( ! is_ssl() ) {
			wp_send_json( [ 'code' => 'frontman_https_required', 'error' => 'Open this WordPress site over HTTPS before connecting.' ], 403 );
		}
		if ( ! is_array( $parts ) || 'https' !== ( $parts['scheme'] ?? '' ) || empty( $parts['host'] )
			|| isset( $parts['user'] ) || isset( $parts['pass'] ) || isset( $parts['query'] ) || isset( $parts['fragment'] ) ) {
			wp_send_json( [ 'code' => 'frontman_invalid_site_url', 'error' => 'Check the HTTPS WordPress Address in Settings > General.' ], 403 );
		}
		if ( ! current_user_can( 'create_app_password', $user->ID )
			|| ! wp_is_application_passwords_available_for_user( $user ) ) {
			wp_send_json( [ 'code' => 'frontman_application_passwords_unavailable', 'error' => 'WordPress Application Passwords are unavailable for your account. Ask your site administrator.' ], 403 );
		}
		$password = WP_Application_Passwords::create_new_application_password( $user->ID, [ 'name' => 'Frontman MCP' ] );
		if ( is_wp_error( $password ) ) {
			wp_send_json( [ 'code' => 'frontman_password_creation_failed', 'error' => 'Could not create an Application Password. Try again or ask your site administrator.' ], 500 );
		}
		if ( $enable_mcp ) {
			update_option( 'frontman_mcp_enabled', true );
			if ( ! Frontman_Sentry::sanitize_enabled( get_option( 'frontman_mcp_enabled', false ) ) ) {
				wp_send_json( [ 'code' => 'frontman_mcp_enable_failed', 'error' => 'Could not enable MCP access. Check the Frontman settings in WordPress.', 'credential_created' => true ], 500 );
			}
		}
		wp_send_json( [ 'catalog_url' => get_rest_url( null, 'frontman/v1/tools' ), 'call_url' => get_rest_url( null, 'frontman/v1/tools/call' ), 'username' => $user->user_login, 'password' => $password[0] ] );
	}

	/**
	 * GET /frontman/tools — return plugin tool definitions.
	 */
	private function handle_get_tools(): void {
		$all_tools = $this->tools->all_definitions();

		wp_send_json(
			[
				'tools'           => $all_tools,
				'serverInfo'      => [
					'name'    => 'frontman-wordpress',
					'version' => FRONTMAN_VERSION,
				],
				'protocolVersion' => '1.0',
			],
			200
		);
	}

	/**
	 * GET /frontman/plugin-update — return WordPress's current plugin update status.
	 */
	private function handle_get_update(): void {
		wp_update_plugins();
		$updates = get_site_transient( 'update_plugins' );
		$plugin  = plugin_basename( FRONTMAN_PLUGIN_FILE );
		$latest  = isset( $updates->response[ $plugin ]->new_version )
			? sanitize_text_field( $updates->response[ $plugin ]->new_version )
			: FRONTMAN_VERSION;

		wp_send_json(
			[
				'installedVersion' => FRONTMAN_VERSION,
				'autoUpdateEnabled' => in_array( $plugin, (array) get_site_option( 'auto_update_plugins', [] ), true ),
				'latestVersion'    => $latest,
			],
			200
		);
	}

	/**
	 * POST /frontman/tools/call — route by tool name.
	 *
	 * Tools are handled locally in the WordPress plugin.
	 */
	private function handle_tool_call( array $body ): void {
		$name      = sanitize_key( $body['name'] ?? '' );
		$raw_input = array_key_exists( 'arguments', $body ) ? $body['arguments'] : ( array_key_exists( 'input', $body ) ? $body['input'] : (object) [] );

		if ( empty( $name ) ) {
			$this->send_sse_tool_result( Frontman_Tools::error_result( 'Missing tool name' ) );
			return;
		}

		if ( $this->tools->is_wp_tool( $name ) ) {
			try {
				$input  = $this->tools->sanitize_input( $name, $raw_input, true );
				$result = $this->tools->call( $name, $input );
				$this->send_sse_tool_result( $result );
			} catch ( \Throwable $e ) {
				Frontman_Sentry::capture( $e, $name );
				$this->send_sse_tool_result( Frontman_Tools::error_result( $e->getMessage() ) );
			}
			return;
		}

		$this->send_sse_tool_result( Frontman_Tools::error_result( 'Unknown tool: ' . $name ) );
	}

	/**
	 * Send an MCP callToolResult payload over SSE.
	 */
	private function send_sse_tool_result( array $result ): void {
		header( 'Content-Type: text/event-stream' );
		header( 'Cache-Control: no-cache' );
		header( 'X-Accel-Buffering: no' );

		$payload = wp_json_encode( $result, JSON_HEX_TAG | JSON_HEX_AMP | JSON_HEX_APOS | JSON_HEX_QUOT );
		if ( ! is_string( $payload ) ) {
			$payload = '{}';
		}

		echo "event: result\ndata: " . $payload . "\n\n";
	}

	/**
	 * POST /frontman/resolve-source-location — not supported in WordPress PHP mode.
	 */
	private function handle_resolve_source_location(): void {
		wp_send_json(
			[
				'error' => 'Source location resolution is not supported by the WordPress PHP tool runtime yet.',
			],
			501
		);
	}
}
