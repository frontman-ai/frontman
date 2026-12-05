<?php
/** Administrator consent for a Frontman assistant connection, outside the editor. */

declare(strict_types=1);

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

class Frontman_Assistant_Setup {
	public const PAGE = 'frontman-assistant-approval';
	private const RESUME = 'frontman_resume_assistant';
	private const APPROVE = 'frontman_approve_assistant';
	private const TTL = 15 * MINUTE_IN_SECONDS;

	public static function register(): void {
		add_action( 'admin_post_' . self::RESUME, [ self::class, 'resume' ] );
		add_action( 'admin_post_' . self::APPROVE, [ self::class, 'approve' ] );
		add_action( 'admin_menu', static function (): void {
			$title = __( 'Connect an AI assistant', 'frontman-agentic-ai-editor' );
			$hook = add_submenu_page( '', $title, $title, 'manage_options', self::PAGE, [ self::class, 'render' ] );
			add_action( 'load-' . $hook, static function (): void {
				header( 'Referrer-Policy: no-referrer' );
			} );
		} );
		add_action( 'rest_api_init', static function (): void {
			register_rest_route( 'frontman/v1', '/setup-proof/(?P<challenge>[A-Za-z0-9_-]{43})', [
				'methods' => 'GET',
				'permission_callback' => '__return_true',
				'callback' => static function ( WP_REST_Request $request ): WP_REST_Response {
					// Only the path may identify this proof. Never disclose a verifier or a user.
					$challenge = $request->get_url_params()['challenge'];
					$live = false !== get_transient( self::proof_key( $challenge ) );
					return new WP_REST_Response( $live ? [ 'challenge' => $challenge ] : [], $live ? 200 : 404, [ 'Cache-Control' => 'private, no-store' ] );
				},
			] );
		} );
	}

	public static function page_url( string $request = '' ): string {
		$url = add_query_arg( 'page', self::PAGE, admin_url( 'admin.php' ) );
		return '' === $request ? $url : add_query_arg( 'request', $request, $url );
	}

	public static function resume_form(): void {
		$endpoints = self::setup_endpoints();
		if ( is_wp_error( $endpoints ) ) {
			echo '<p>' . esc_html( $endpoints->get_error_message() ) . '</p>';
			return;
		}
		?>
		<form method="post" action="<?php echo esc_url( admin_url( 'admin-post.php' ) ); ?>">
			<input type="hidden" name="action" value="<?php echo esc_attr( self::RESUME ); ?>">
			<?php wp_nonce_field( self::RESUME, '_wpnonce', false ); ?>
			<p><button class="button" type="submit"><?php esc_html_e( 'Continue assistant setup', 'frontman-agentic-ai-editor' ); ?></button></p>
		</form>
		<?php
	}

	private static function origin(): string {
		$host = Frontman_UI::host();
		if ( ! preg_match( '/\A(?:[a-z0-9.-]+|\[[0-9a-f:]+\])(?::[0-9]{1,5})?\z/i', $host ) || ! wp_parse_url( 'https://' . $host ) ) {
			wp_die( esc_html__( 'Check the FRONTMAN_HOST setting in wp-config.php.', 'frontman-agentic-ai-editor' ), '', [ 'response' => 500 ] );
		}
		return 'https://' . $host;
	}

	/** @return array|WP_Error The exact URL pair to send, or why this installation cannot connect. */
	private static function setup_endpoints() {
		$site = untrailingslashit( site_url() );
		if ( $site !== untrailingslashit( home_url() ) ) {
			return new WP_Error( 'split_install', __( 'Assistant setup does not support sites with different WordPress Address and Site Address settings. You can still use the Frontman editor.', 'frontman-agentic-ai-editor' ) );
		}
		$endpoints = Frontman_Router::mcp_endpoints();
		foreach ( $endpoints as $key => $url ) {
			$route = Frontman_Router::MCP_ROUTES[ $key ];
			[ $path, $query ] = array_pad( explode( '?', $url, 2 ), 2, null );
			if ( null === $query && in_array( $path, [ $site . '/wp-json' . $route, $site . '/index.php/wp-json' . $route ], true ) ) {
				continue;
			}
			if ( null !== $query && in_array( $path, [ $site, $site . '/', $site . '/index.php' ], true )
				&& 0 === strpos( $query, 'rest_route=' ) && $route === rawurldecode( substr( $query, strlen( 'rest_route=' ) ) ) ) {
				continue;
			}
			return new WP_Error( 'unsupported_rest_urls', __( 'Assistant setup requires the standard WordPress REST URLs. This site uses a different REST address. You can still use the Frontman editor.', 'frontman-agentic-ai-editor' ) );
		}
		return $endpoints;
	}

	private static function session_key(): string {
		return 'frontman_setup_' . hash( 'sha256', site_url() . '|' . get_current_user_id() . '|' . wp_get_session_token() );
	}

	private static function base64url( string $bytes ): string {
		return rtrim( strtr( base64_encode( $bytes ), '+/', '-_' ), '=' );
	}

	private static function challenge( string $verifier ): string {
		return self::base64url( hash( 'sha256', $verifier, true ) );
	}

	private static function proof_key( string $challenge ): string {
		return 'frontman_proof_' . hash( 'sha256', $challenge );
	}

	private static function require_admin(): void {
		if ( ! current_user_can( 'manage_options' ) || '' === wp_get_session_token() ) {
			wp_die( esc_html__( 'Administrator access required.', 'frontman-agentic-ai-editor' ), '', [ 'response' => 403 ] );
		}
	}

	private static function require_post(): void {
		self::require_admin();
		if ( 'POST' !== ( $_SERVER['REQUEST_METHOD'] ?? '' ) ) {
			wp_die( esc_html__( 'Submit the WordPress setup form to continue.', 'frontman-agentic-ai-editor' ), '', [ 'response' => 405 ] );
		}
	}

	private static function require_nonce( string $action ): void {
		$nonce = $_POST['_wpnonce'] ?? null;
		if ( ! is_string( $nonce ) || ! wp_verify_nonce( wp_unslash( $nonce ), $action ) ) {
			wp_die( esc_html__( 'This form has expired. Go back and reload the page.', 'frontman-agentic-ai-editor' ), '', [ 'response' => 403 ] );
		}
	}

	public static function resume(): void {
		self::require_post();
		self::require_nonce( self::RESUME );
		$endpoints = self::setup_endpoints();
		if ( is_wp_error( $endpoints ) ) {
			wp_die( esc_html( $endpoints->get_error_message() ), '', [ 'response' => 409 ] );
		}
		$url = self::origin() . '/wordpress/connect/resume';
		$key = self::session_key();
		$old = get_transient( $key );
		if ( is_string( $old ) ) {
			delete_transient( self::proof_key( self::challenge( $old ) ) );
		}
		$verifier = self::base64url( random_bytes( 32 ) );
		$challenge = self::challenge( $verifier );
		if ( ! set_transient( $key, $verifier, self::TTL ) || ! set_transient( self::proof_key( $challenge ), 1, self::TTL ) ) {
			wp_die( esc_html__( 'WordPress could not start assistant setup. Try again.', 'frontman-agentic-ai-editor' ), '', [ 'response' => 500 ] );
		}
		header( 'Referrer-Policy: no-referrer' );
		// Fixed external HTTPS destination, not a return URL supplied by the caller.
		wp_redirect( add_query_arg( [ 'site' => rawurlencode( site_url() ), 'challenge' => $challenge ], $url ) );
		exit;
	}

	private static function request_id( $value ): string {
		return is_string( $value ) && preg_match( '/\A[A-Za-z0-9_-]{1,256}\z/', $value ) ? $value : '';
	}

	private static function nonce_action( string $request, string $verifier, bool $check_only = false ): string {
		return ( $check_only ? 'frontman_check_assistant' : self::APPROVE ) . ':' . $request . ':' . self::challenge( $verifier );
	}

	private static function credential_name( string $request ): string {
		return 'Frontman MCP (' . substr( hash( 'sha256', $request ), 0, 12 ) . ')';
	}

	/** Only plugin code selects the endpoint. Do not follow redirects with the proof or password. */
	private static function api( string $endpoint, string $request, string $verifier, array $connection = [] ): array {
		$response = wp_remote_post( self::origin() . '/api/wordpress/setup/' . $endpoint, [
			'headers' => [ 'Content-Type' => 'application/json', 'Accept' => 'application/json' ],
			'body' => wp_json_encode( [ 'request' => $request, 'site_url' => site_url(), 'verifier' => $verifier ] + $connection ),
			'redirection' => 0,
			'sslverify' => true,
			'timeout' => 20,
			'limit_response_size' => 8192,
		] );
		return [ (int) wp_remote_retrieve_response_code( $response ), json_decode( wp_remote_retrieve_body( $response ), true ) ];
	}

	private static function inspect( string $request, string $verifier ): ?array {
		[ $status, $data ] = self::api( 'inspect', $request, $verifier );
		return 200 === $status && is_array( $data ) && is_string( $data['email'] ?? null ) && is_email( $data['email'] )
			&& in_array( $data['status'] ?? null, [ 'pending', 'approved' ], true ) ? $data : null;
	}

	private static function recovery_message( string $request ): string {
		/* translators: %s: the unique name of this setup attempt's WordPress Application Password. */
		return sprintf( __( 'If you already submitted approval, refresh this page to check the result. Before starting over, check your saved sites in Frontman. If this site was not saved, revoke “%s” under Users → Profile → Application Passwords, if present.', 'frontman-agentic-ai-editor' ), self::credential_name( $request ) );
	}

	/** Only the authenticated inspect response can opt this approval into returning to Frontman. */
	private static function continuation( ?array $attempt ): ?string {
		$mode = $attempt['continuation'] ?? null;
		return in_array( $mode, [ 'checkout', 'assistant' ], true ) ? $mode : null;
	}

	/** Destination for an explicit POST only. Never copy a URL or request reference from the payload. */
	public static function confirmed_return_url( ?array $attempt ): ?string {
		return 'approved' === ( $attempt['status'] ?? null ) && null !== self::continuation( $attempt )
			? self::origin() . '/wordpress/connect/returned' : null;
	}

	private static function approval_form( string $request, string $verifier, string $label, bool $check_only = false ): void {
		?>
		<form method="post" action="<?php echo esc_url( admin_url( 'admin-post.php' ) ); ?>">
			<input type="hidden" name="action" value="<?php echo esc_attr( self::APPROVE ); ?>">
			<input type="hidden" name="request" value="<?php echo esc_attr( $request ); ?>">
			<?php wp_nonce_field( self::nonce_action( $request, $verifier, $check_only ), '_wpnonce', false ); ?>
			<?php if ( $check_only ) : ?>
				<input type="hidden" name="check_status" value="1">
			<?php endif; ?>
			<button class="button button-primary" type="submit"><?php echo esc_html( $label ); ?></button>
			<?php if ( ! $check_only ) : ?>
				<button class="button" type="submit" name="cancel" value="1"><?php esc_html_e( 'Cancel', 'frontman-agentic-ai-editor' ); ?></button>
			<?php endif; ?>
		</form>
		<?php
	}

	/** Render the inspected state. Viewing or refreshing this page never returns the browser to Frontman. */
	public static function render_inspected_request( string $request, string $verifier, array $attempt ): void {
		$mode = self::continuation( $attempt );
		if ( 'approved' === $attempt['status'] ) {
			/* translators: %s: the WordPress installation URL. */
			$message = null === $mode ? __( 'Frontman saved the connection to %s. Return to your Frontman setup tab to continue.', 'frontman-agentic-ai-editor' ) : __( 'Frontman saved the connection to %s.', 'frontman-agentic-ai-editor' );
			echo '<div class="notice notice-success inline"><p>' . esc_html( sprintf( $message, site_url() ) ) . '</p></div>';
			if ( null !== $mode ) {
				self::approval_form( $request, $verifier, __( 'Continue to Frontman', 'frontman-agentic-ai-editor' ), true );
			}
			return;
		}
		if ( false === get_transient( self::proof_key( self::challenge( $verifier ) ) ) ) {
			echo '<p>' . esc_html( self::recovery_message( $request ) ) . '</p>';
			if ( null !== $mode ) {
				self::approval_form( $request, $verifier, __( 'Check connection status', 'frontman-agentic-ai-editor' ), true );
			}
			return;
		}
		?>
		<p><strong><?php esc_html_e( 'WordPress site:', 'frontman-agentic-ai-editor' ); ?></strong> <?php echo esc_html( site_url() ); ?></p>
		<p><strong><?php esc_html_e( 'Frontman account:', 'frontman-agentic-ai-editor' ); ?></strong> <?php echo esc_html( $attempt['email'] ); ?></p>
		<p><strong><?php esc_html_e( 'WordPress administrator:', 'frontman-agentic-ai-editor' ); ?></strong> <?php echo esc_html( wp_get_current_user()->user_login ); ?></p>
		<p><?php esc_html_e( 'Connecting enables MCP access and sends Frontman a WordPress Application Password. It grants your administrator permissions across the WordPress REST API, not just Frontman tools. Your AI assistant can read, change, and delete site content.', 'frontman-agentic-ai-editor' ); ?></p>
		<p><?php esc_html_e( 'Turning off MCP access does not revoke this password. To revoke it, go to Users → Profile → Application Passwords.', 'frontman-agentic-ai-editor' ); ?></p>
		<?php
		if ( 'checkout' === $mode ) {
			$label = __( 'Connect site and continue to checkout', 'frontman-agentic-ai-editor' );
		} elseif ( 'assistant' === $mode ) {
			$label = __( 'Connect site and continue', 'frontman-agentic-ai-editor' );
		} else {
			$label = __( 'Connect this site', 'frontman-agentic-ai-editor' );
		}
		self::approval_form( $request, $verifier, $label );
	}

	public static function render(): void {
		self::require_admin();
		$request = self::request_id( $_GET['request'] ?? null );
		$verifier = '' !== $request ? get_transient( self::session_key() ) : false;
		$endpoints = '' !== $request ? self::setup_endpoints() : null;
		$attempt = is_string( $verifier ) && ! is_wp_error( $endpoints ) ? self::inspect( $request, $verifier ) : null;
		$approved = 'approved' === ( $attempt['status'] ?? null );
		$title = $approved ? __( 'Site connected', 'frontman-agentic-ai-editor' ) : __( 'Connect an AI assistant', 'frontman-agentic-ai-editor' );
		echo '<div class="wrap"><h1>' . esc_html( $title ) . '</h1>';
		if ( ! isset( $_GET['request'] ) ) {
			self::resume_form();
		} else {
			if ( is_wp_error( $endpoints ) ) {
				echo '<p>' . esc_html( $endpoints->get_error_message() ) . '</p>';
			} elseif ( null === $attempt ) {
				echo '<p>' . esc_html__( 'WordPress could not verify this setup request. Use the same administrator session that started setup.', 'frontman-agentic-ai-editor' ) . '</p>';
				if ( '' !== $request ) {
					echo '<p>' . esc_html( self::recovery_message( $request ) ) . '</p>';
					echo '<p><a class="button" href="' . esc_url( self::page_url( $request ) ) . '">' . esc_html__( 'Check connection status', 'frontman-agentic-ai-editor' ) . '</a></p>';
				}
			} else {
				self::render_inspected_request( $request, $verifier, $attempt );
			}
		}
		echo '</div>';
	}

	public static function approve(): void {
		self::require_post();
		$request = self::request_id( $_POST['request'] ?? null );
		$key = self::session_key();
		$verifier = get_transient( $key );
		if ( '' === $request || ! is_string( $verifier ) ) {
			wp_die( esc_html__( 'Setup expired. Start again from the Plugins page.', 'frontman-agentic-ai-editor' ), '', [ 'response' => 403 ] );
		}
		$check_only = isset( $_POST['check_status'] );
		self::require_nonce( self::nonce_action( $request, $verifier, $check_only ) );
		$proof = self::proof_key( self::challenge( $verifier ) );
		if ( isset( $_POST['cancel'] ) ) {
			delete_transient( $proof );
			delete_transient( $key );
			wp_safe_redirect( admin_url( 'plugins.php' ), 303 );
			exit;
		}
		$endpoints = self::setup_endpoints();
		if ( is_wp_error( $endpoints ) ) {
			wp_die( esc_html( $endpoints->get_error_message() ), '', [ 'response' => 409 ] );
		}
		$attempt = self::inspect( $request, $verifier );
		if ( null === $attempt ) {
			wp_die( esc_html__( 'Frontman could not verify this request. No new password was issued. Go back and reload the approval page to try again.', 'frontman-agentic-ai-editor' ), '', [ 'response' => 409 ] );
		}
		// Deleting the proof is a one-time claim, including across simultaneous form POSTs.
		// Keep the session verifier so another visit can inspect a possibly committed save.
		if ( ! $check_only && 'pending' === $attempt['status'] && delete_transient( $proof ) ) {
			$issued = Frontman_Auth::create_mcp_credential( self::credential_name( $request ) );
			if ( is_wp_error( $issued ) ) {
				$data = $issued->get_error_data();
				if ( isset( $data['uuid'] ) ) {
					self::revoke_unsaved( $data['uuid'], $request );
				}
				wp_die( esc_html( $issued->get_error_message() ), '', [ 'response' => $data['status'] ] );
			}
			[ $code, $body ] = self::api( 'approve', $request, $verifier, $endpoints + $issued['credentials'] );
			if ( 422 === $code && 'connection_failed' === ( $body['error'] ?? null ) ) {
				self::revoke_unsaved( $issued['uuid'], $request );
				wp_die( esc_html__( 'Frontman did not save this site. WordPress revoked the new password. Start again from the Plugins page.', 'frontman-agentic-ai-editor' ), '', [ 'response' => 422 ] );
			}
			if ( null !== self::continuation( $attempt ) ) {
				// The approve response may be lost. Only a fresh inspect can confirm the save.
				$attempt = self::inspect( $request, $verifier );
			}
		}
		$return_url = self::confirmed_return_url( $attempt );
		if ( null !== $return_url ) {
			header( 'Referrer-Policy: no-referrer' );
			wp_redirect( $return_url, 303 );
			exit;
		}
		// Legacy approvals and unconfirmed saves stay in wp-admin. Refresh never resubmits.
		wp_safe_redirect( self::page_url( $request ), 303 );
		exit;
	}

	private static function revoke_unsaved( string $uuid, string $request ): void {
		if ( true !== WP_Application_Passwords::delete_application_password( get_current_user_id(), $uuid ) ) {
			wp_die( esc_html( self::recovery_message( $request ) ), '', [ 'response' => 500 ] );
		}
	}
}
