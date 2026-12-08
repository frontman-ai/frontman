<?php

declare(strict_types=1);

require_once ABSPATH . 'wp-admin/includes/plugin.php';
$welcome_plugin = plugin_basename( FRONTMAN_PLUGIN_FILE );
$welcome_admin = get_user_by( 'login', 'admin' );
$welcome_subscriber = get_user_by( 'login', 'runtime-subscriber' );
$welcome_previous_user = get_current_user_id();
$welcome_permalink = get_option( 'permalink_structure' );
$welcome_marker = get_option( 'frontman_welcome_activated' );
$welcome_mcp = get_option( 'frontman_mcp_enabled', null );
$welcome_dismissed = get_user_option( 'frontman_welcome_dismissed', $welcome_admin->ID );
$welcome_active_plugins = get_option( 'active_plugins' );
$welcome_session = static function( int $user_id ): array {
	$token = WP_Session_Tokens::get_instance( $user_id )->create( time() + HOUR_IN_SECONDS );
	$auth = wp_generate_auth_cookie( $user_id, time() + HOUR_IN_SECONDS, 'auth', $token ) . '; ' . LOGGED_IN_COOKIE . '=' . wp_generate_auth_cookie( $user_id, time() + HOUR_IN_SECONDS, 'logged_in', $token );
	return [ $auth, $token ];
};
$welcome_request = static function( string $cookie, array $fields ): array {
	return frontman_runtime_http( 'POST', '/wp-admin/admin-post.php', $cookie, null, http_build_query( $fields ), '', '', AUTH_COOKIE, false, 'application/x-www-form-urlencoded' );
};
try {
	delete_option( 'frontman_welcome_activated' );
	delete_option( 'frontman_mcp_enabled' );
	delete_user_option( $welcome_admin->ID, 'frontman_welcome_dismissed' );
	[ $admin_cookie, $admin_token ] = $welcome_session( $welcome_admin->ID );
	[ $subscriber_cookie, $subscriber_token ] = $welcome_session( $welcome_subscriber->ID );
	$welcome_page = static function( string $cookie ): string {
		$response = frontman_runtime_http( 'GET', '/wp-admin/profile.php', $cookie, null, null, '', '', AUTH_COOKIE );
		frontman_runtime_same( 200, $response['status'], 'Admin page must load: ' . implode( ' | ', $response['headers'] ) );
		return $response['body'];
	};
	$mcp_enabled = static function() use ( $admin_cookie ): bool {
		$response = frontman_runtime_http( 'GET', '/index.php/frontman/mcp/status', $admin_cookie, null, null, '', '', AUTH_COOKIE );
		frontman_runtime_same( 200, $response['status'], 'Administrator can check MCP status.' );
		return json_decode( $response['body'], true, 512, JSON_THROW_ON_ERROR )['enabled'];
	};
	wp_set_current_user( $welcome_admin->ID );
	frontman_runtime_assert( false === strpos( $welcome_page( $admin_cookie ), 'Frontman is active. Start here.' ), 'An upgrade without activation must not show the welcome.' );
	frontman_runtime_same( false, $mcp_enabled(), 'Loading an existing installation without a preference must not enable MCP.' );
	$passwords = WP_Application_Passwords::get_user_application_passwords( $welcome_admin->ID );
	deactivate_plugins( $welcome_plugin );
	frontman_runtime_assert( ! is_wp_error( activate_plugin( $welcome_plugin ) ), 'Welcome activation failed.' );
	frontman_runtime_same( true, $mcp_enabled(), 'First site activation enables authenticated MCP.' );
	frontman_runtime_same( 403, frontman_runtime_http( 'GET', '/?rest_route=/frontman/v1/tools' )['status'], 'Activation does not grant anonymous catalog access.' );
	wp_cache_delete( $welcome_admin->ID, 'user_meta' );
	frontman_runtime_assert( $passwords === WP_Application_Passwords::get_user_application_passwords( $welcome_admin->ID ), 'Activation creates no Application Password for the administrator.' );
	foreach ( [ '' => '/index.php/frontman', '/index.php/%postname%/' => '/index.php/frontman', '/%postname%/' => '/frontman' ] as $structure => $path ) {
		update_option( 'permalink_structure', $structure );
		$notice = $welcome_page( $admin_cookie );
		foreach ( [ 'Frontman is active. Start here.', 'Choose Open Frontman and sign in to link this site.', 'use the same account', 'Your assistant supplies the model.', 'backup', 'live site', esc_url( home_url( $path ) ) ] as $text ) {
			frontman_runtime_assert( false !== strpos( $notice, $text ), 'Activation notice missing: ' . $text );
		}
		frontman_runtime_assert( 1 === preg_match( '~<form method="post" action="' . preg_quote( esc_url( admin_url( 'admin-post.php' ) ), '~' ) . '">\\s*<input type="hidden" name="action" value="frontman_dismiss_welcome">\\s*<input type="hidden" id="_wpnonce" name="_wpnonce" value="([^"]+)"~', $notice, $nonce_match ), 'Welcome form must submit its action and nonce to admin-post.' );
		$admin_nonce = $nonce_match[1];
		$links = apply_filters( 'plugin_action_links_' . $welcome_plugin, [] );
		frontman_runtime_assert( false !== strpos( $links[0], esc_url( home_url( $path ) ) ) && false !== strpos( $links[0], 'Open Frontman' ), 'Plugin action uses the active permalink mode.' );
		$assistant_url = add_query_arg( 'frontman_intent', 'assistant', home_url( $path ) );
		frontman_runtime_assert( false !== strpos( implode( '', $links ), esc_url( $assistant_url ) ), 'Assistant launch action uses the active permalink mode.' );
		foreach ( [ '' => '', '&frontman_intent=assistant' => 'assistant', '&frontman_intent=editor' => '', '&frontman_intent[]=assistant' => '' ] as $query => $intent ) {
			$response = frontman_runtime_http( 'GET', '/wp-admin/admin.php?page=frontman' . $query . '&ref=private-reference', $admin_cookie, null, null, '', '', AUTH_COOKIE, false );
			$expected_url = 'assistant' === $intent ? $assistant_url : home_url( $path );
			frontman_runtime_same( 302, $response['status'], 'Admin launch redirects.' );
			frontman_runtime_assert( in_array( 'Location: ' . $expected_url, $response['headers'], true ), 'Admin launch forwards only the recognized UI intent.' );
		}
	}
	update_option( 'permalink_structure', '' );
	foreach ( [ '' => '', '?frontman_intent=assistant' => 'assistant', '?frontman_intent=unknown' => '', '?frontman_intent[]=assistant' => '' ] as $query => $intent ) {
		$response = frontman_runtime_http( 'GET', '/index.php/frontman' . $query, $admin_cookie, null, null, '', '', AUTH_COOKIE );
		frontman_runtime_same( 200, $response['status'], 'Frontman page loads for an administrator.' );
		frontman_runtime_assert( false === strpos( $response['body'], 'frontman-warning-overlay' ), 'Neither editor nor assistant setup renders a first-use acknowledgement.' );
		frontman_runtime_assert( false !== strpos( $response['body'], 'data-frontman-intent="' . $intent . '"' ), 'Client config carries only recognized assistant intent.' );
		$denied = frontman_runtime_http( 'GET', '/index.php/frontman' . $query, $subscriber_cookie, null, null, '', '', AUTH_COOKIE, false );
		frontman_runtime_same( 302, $denied['status'], 'UI intent does not bypass WordPress authentication.' );
		$login_return = 'assistant' === $intent ? add_query_arg( 'frontman_intent', 'assistant', Frontman_UI::url( '/frontman' ) ) : Frontman_UI::url( '/frontman' );
		frontman_runtime_assert( in_array( 'Location: ' . wp_login_url( $login_return ), $denied['headers'], true ), 'WordPress login preserves only recognized UI intent.' );
	}
	frontman_runtime_assert( false === strpos( $welcome_page( $subscriber_cookie ), 'Frontman is active. Start here.' ), 'Subscribers must not see the welcome.' );
	$fields = [ 'action' => 'frontman_dismiss_welcome', '_wpnonce' => $admin_nonce ];
	$subscriber_response = $welcome_request( $subscriber_cookie, $fields );
	frontman_runtime_same( 403, $subscriber_response['status'], 'Subscribers cannot dismiss the welcome: ' . implode( ' | ', $subscriber_response['headers'] ) );
	$fields['_wpnonce'] = 'invalid';
	$invalid_response = $welcome_request( $admin_cookie, $fields );
	frontman_runtime_same( 403, $invalid_response['status'], 'Invalid nonces cannot dismiss the welcome: ' . implode( ' | ', $invalid_response['headers'] ) );
	unset( $fields['_wpnonce'] );
	frontman_runtime_same( 403, $welcome_request( $admin_cookie, $fields )['status'], 'Missing nonces cannot dismiss the welcome.' );
	wp_cache_delete( $welcome_admin->ID, 'user_meta' );
	wp_set_current_user( $welcome_admin->ID );
	frontman_runtime_assert( false !== strpos( $welcome_page( $admin_cookie ), 'Frontman is active. Start here.' ), 'Rejected requests must leave the notice visible.' );
	$fields['_wpnonce'] = $admin_nonce;
	$admin_response = $welcome_request( $admin_cookie, $fields );
	frontman_runtime_same( 302, $admin_response['status'], 'Valid dismissal completes through WordPress admin-post.' );
	frontman_runtime_assert( false !== strpos( implode( ' | ', $admin_response['headers'] ), 'Location: ' . admin_url( 'plugins.php' ) ), 'Valid dismissal redirects to plugins.' );
	wp_cache_delete( $welcome_admin->ID, 'user_meta' );
	frontman_runtime_assert( false === strpos( $welcome_page( $admin_cookie ), 'Frontman is active. Start here.' ), 'Dismissal persists across requests.' );
	update_option( 'frontman_mcp_enabled', false );
	$editor = frontman_runtime_http( 'GET', '/index.php/frontman', $admin_cookie, null, null, '', '', AUTH_COOKIE );
	frontman_runtime_assert( 1 === preg_match( '/data-wp-nonce="([^"]+)"/', $editor['body'], $match ), 'The editor includes the administrator session nonce.' );
	$attempt = frontman_runtime_http( 'POST', '/index.php/frontman/mcp/connect-if-enabled', $admin_cookie, $match[1], '{}', '', '', AUTH_COOKIE );
	frontman_runtime_same( 409, $attempt['status'], 'Editor sign-in respects an administrator who disabled MCP.' );
	$error = json_decode( $attempt['body'], true, 512, JSON_THROW_ON_ERROR );
	frontman_runtime_same( 'frontman_mcp_disabled', $error['code'], 'The editor can distinguish an opt-out from a failed grant.' );
	frontman_runtime_same( false, $error['credential_created'], 'An opt-out reports that no password was created.' );
	wp_cache_delete( $welcome_admin->ID, 'user_meta' );
	frontman_runtime_assert( $passwords === WP_Application_Passwords::get_user_application_passwords( $welcome_admin->ID ), 'Editor navigation and opted-out sign-in create no Application Password.' );
	frontman_runtime_same( false, $mcp_enabled(), 'Automatic linking must not restore MCP access.' );
	deactivate_plugins( $welcome_plugin );
	frontman_runtime_assert( ! is_wp_error( activate_plugin( $welcome_plugin ) ), 'Reactivation failed.' );
	frontman_runtime_same( false, $mcp_enabled(), 'Reactivation preserves explicit MCP opt-out.' );
	frontman_runtime_assert( false === strpos( $welcome_page( $admin_cookie ), 'Frontman is active. Start here.' ), 'Reactivation must not reset a dismissal.' );
	frontman_runtime_assert( false !== strpos( apply_filters( 'plugin_action_links_' . $welcome_plugin, [] )[0], 'Open Frontman' ), 'Plugin action remains after dismissal.' );
	delete_option( 'frontman_mcp_enabled' );
	deactivate_plugins( $welcome_plugin );
	frontman_runtime_assert( ! is_wp_error( activate_plugin( $welcome_plugin ) ), 'Legacy site reactivation failed.' );
	frontman_runtime_same( false, $mcp_enabled(), 'A previously activated site with no saved preference stays off.' );
} finally {
	if ( isset( $admin_token ) ) {
		WP_Session_Tokens::get_instance( $welcome_admin->ID )->destroy( $admin_token );
	}
	if ( isset( $subscriber_token ) ) {
		WP_Session_Tokens::get_instance( $welcome_subscriber->ID )->destroy( $subscriber_token );
	}
	if ( false === $welcome_marker ) {
		delete_option( 'frontman_welcome_activated' );
	} else {
		update_option( 'frontman_welcome_activated', $welcome_marker );
	}
	if ( null === $welcome_mcp ) {
		delete_option( 'frontman_mcp_enabled' );
	} else {
		update_option( 'frontman_mcp_enabled', $welcome_mcp );
	}
	if ( false === $welcome_dismissed ) {
		delete_user_option( $welcome_admin->ID, 'frontman_welcome_dismissed' );
	} else {
		update_user_option( $welcome_admin->ID, 'frontman_welcome_dismissed', $welcome_dismissed );
	}
	update_option( 'permalink_structure', $welcome_permalink );
	update_option( 'active_plugins', $welcome_active_plugins );
	wp_set_current_user( $welcome_previous_user );
}
