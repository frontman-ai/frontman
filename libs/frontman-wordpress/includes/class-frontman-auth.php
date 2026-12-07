<?php
/**
 * Auth — centralized cookie-based authentication for Frontman routes.
 *
 * Every request to /frontman/* is verified here before any handler runs.
 * Uses WordPress cookie auth — the same mechanism that protects wp-admin.
 *
 * Security model:
 * - User must be logged in (WordPress auth cookie present + valid)
 * - User must have manage_options capability (administrator)
 * - Returns 401 for unauthenticated, 403 for insufficient permissions
 *
 * @package Frontman
 */

declare(strict_types=1);

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

class Frontman_Auth {
	private const NONCE_ACTION = 'frontman_request';
	private static ?string $cookie_failure = null;
	private static bool $diagnostic_logged = false;

	public static function register(): void {
		foreach ( [
			'auth_cookie_malformed' => 'malformed',
			'auth_cookie_expired' => 'expired',
			'auth_cookie_bad_username' => 'bad_username',
			'auth_cookie_bad_hash' => 'bad_hash',
			'auth_cookie_bad_session_token' => 'bad_session',
		] as $hook => $category ) {
			add_action( $hook, static function () use ( $category ): void {
				if ( 'malformed' !== $category || null === self::$cookie_failure ) {
					self::$cookie_failure = $category;
				}
			}, 10, 0 );
		}
	}

	private static function log_auth_rejection(): void {
		if ( self::$diagnostic_logged || ! Frontman_Sentry::sanitize_enabled( get_option( 'frontman_auth_diagnostics', false ) ) ) {
			return;
		}

		$has_cookie = defined( 'LOGGED_IN_COOKIE' ) && isset( $_COOKIE[ LOGGED_IN_COOKIE ] );
		$category = $has_cookie ? ( self::$cookie_failure ?? 'no_native_reason' ) : 'absent_cookie';
		self::$diagnostic_logged = true;
		if ( ! self::claim_diagnostic_window( $category ) ) {
		        return;
		}
		error_log( 'Frontman auth diagnostics: ' . wp_json_encode( [
			'category' => $category,
			'wordpress_version' => get_bloginfo( 'version' ),
			'php_version' => PHP_VERSION,
			'plugin_version' => FRONTMAN_VERSION,
		] ) );
	}

	private static function claim_diagnostic_window( string $category ): bool {
	        global $wpdb;
	        $key = 'frontman_auth_diagnostic_' . $category;
	        $now = time();
	        if ( add_option( $key, $now, '', false ) ) {
	                return true;
	        }

	        return 1 === $wpdb->query( $wpdb->prepare(
	                "UPDATE {$wpdb->options} SET option_value = %s WHERE option_name = %s AND CAST(option_value AS UNSIGNED) <= %d",
	                (string) $now,
	                $key,
	                $now - 300
	        ) );
	}

	/**
	 * Check if the current request is authorized.
	 *
	 * Must be called after WordPress has loaded cookies and determined the
	 * current user (i.e. after 'init' or later).
	 *
	 * @return true|\WP_Error True if authorized, WP_Error with status code on failure.
	 */
	public static function check() {
		if ( ! did_action( 'set_current_user' ) ) {
			wp_get_current_user();
		}

		if ( ! is_user_logged_in() ) {
			return new \WP_Error(
				'frontman_not_authenticated',
				__( 'Authentication required. Please log in to WordPress.', 'frontman-agentic-ai-editor' ),
				[ 'status' => 401 ],
			);
		}

		if ( ! current_user_can( 'manage_options' ) ) {
			return new \WP_Error(
				'frontman_forbidden',
				__( 'Insufficient permissions. Administrator access required.', 'frontman-agentic-ai-editor' ),
				[ 'status' => 403 ],
			);
		}

		return true;
	}

	/**
	 * Issue an administrator's MCP Application Password after the caller has
	 * checked explicit consent and its browser nonce. Keep the UUID local so
	 * the caller can revoke exactly this password on a confirmed save failure.
	 *
	 * @return array|\WP_Error Credential fields and local UUID, or a safe error.
	 */
	public static function create_mcp_credential( string $name = 'Frontman MCP', bool $enable_mcp = true ) {
		$auth = self::check();
		if ( is_wp_error( $auth ) ) {
			return $auth;
		}
		if ( ! $enable_mcp && ! Frontman_Sentry::sanitize_enabled( get_option( 'frontman_mcp_enabled', false ) ) ) {
			return new WP_Error( 'frontman_mcp_disabled', 'MCP access is turned off for this site.', [ 'status' => 409 ] );
		}
		$user = wp_get_current_user();
		$site_url = get_option( 'siteurl' );
		$parts = is_string( $site_url ) ? wp_parse_url( $site_url ) : false;
		if ( ! is_ssl() ) {
			return new WP_Error( 'frontman_https_required', 'Open this WordPress site over HTTPS before connecting.', [ 'status' => 403 ] );
		}
		if ( ! is_array( $parts ) || 'https' !== ( $parts['scheme'] ?? '' ) || empty( $parts['host'] )
			|| isset( $parts['user'] ) || isset( $parts['pass'] ) || isset( $parts['query'] ) || isset( $parts['fragment'] ) ) {
			return new WP_Error( 'frontman_invalid_site_url', 'Check the HTTPS WordPress Address in Settings > General.', [ 'status' => 403 ] );
		}
		if ( ! current_user_can( 'create_app_password', $user->ID )
			|| ! wp_is_application_passwords_available_for_user( $user ) ) {
			return new WP_Error( 'frontman_application_passwords_unavailable', 'WordPress Application Passwords are unavailable for your account. Ask your site administrator.', [ 'status' => 403 ] );
		}
		$password = WP_Application_Passwords::create_new_application_password( $user->ID, [ 'name' => $name ] );
		if ( is_wp_error( $password ) ) {
			return new WP_Error( 'frontman_password_creation_failed', 'Could not create an Application Password. Try again or ask your site administrator.', [ 'status' => 500 ] );
		}
		if ( $enable_mcp ) {
			update_option( 'frontman_mcp_enabled', true );
			if ( ! Frontman_Sentry::sanitize_enabled( get_option( 'frontman_mcp_enabled', false ) ) ) {
				return new WP_Error( 'frontman_mcp_enable_failed', 'Could not enable MCP access. Check the Frontman settings in WordPress.', [ 'status' => 500, 'uuid' => $password[1]['uuid'] ] );
			}
		}
		return [
			'uuid'        => $password[1]['uuid'],
			'credentials' => [
				'username' => $user->user_login,
				'password' => $password[0],
			],
		];
	}

	/**
	 * Create a nonce for authenticated Frontman browser requests.
	 */
	public static function create_nonce(): string {
		return wp_create_nonce( self::NONCE_ACTION );
	}

	/**
	 * Get the nonce action shared by UI generation and request validation.
	 */
	public static function nonce_action(): string {
		return self::NONCE_ACTION;
	}

	/**
	 * Read the browser nonce from the X-WP-Nonce request header.
	 */
	public static function request_nonce(): string {
		if ( ! isset( $_SERVER['HTTP_X_WP_NONCE'] ) ) {
			return '';
		}

		return sanitize_text_field( wp_unslash( $_SERVER['HTTP_X_WP_NONCE'] ) );
	}

	/**
	 * Send an error response and exit.
	 *
	 * Handles both JSON API errors and HTML redirects depending on context.
	 *
	 * @param \WP_Error $error   The auth error.
	 * @param bool      $is_api  Whether this is an API request (JSON) or page request (redirect).
	 */
	public static function send_error( \WP_Error $error, bool $is_api = true ): void {
		$error_data = $error->get_error_data();
		$status     = is_array( $error_data ) && isset( $error_data['status'] ) ? (int) $error_data['status'] : 403;

		if ( $is_api ) {
			nocache_headers();
			$code = $error->get_error_code();
			if ( 'frontman_not_authenticated' === $code && 401 === $status ) {
				self::log_auth_rejection();
			}
			if ( in_array( $code, [ 'frontman_missing_nonce', 'frontman_invalid_nonce' ], true ) && true === self::check() ) {
				header( 'X-WP-Nonce: ' . self::create_nonce() );
			}
			wp_send_json( [ 'code' => $code, 'error' => $error->get_error_message() ], $status );
			return;
		}

		$redirect_url = Frontman_UI::launch_url();
		wp_safe_redirect( wp_login_url( $redirect_url ) );
		exit;
	}
}
