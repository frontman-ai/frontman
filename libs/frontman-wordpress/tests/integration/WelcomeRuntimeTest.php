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
$welcome_html = static function( string $html ): DOMXPath {
	$document = new DOMDocument();
	$document->loadHTML( $html, LIBXML_NONET | LIBXML_NOERROR | LIBXML_NOWARNING );
	return new DOMXPath( $document );
};
$resume_fields = static function( DOMXPath $html ): array {
	$forms = $html->query( '//form[.//input[@name="action" and @value="frontman_resume_assistant"]]' );
	frontman_runtime_same( 1, $forms->length, 'Assistant setup has one resume form.' );
	$form = $forms->item( 0 );
	frontman_runtime_same( 'post', strtolower( $form->getAttribute( 'method' ) ), 'Resuming setup requires a POST.' );
	frontman_runtime_same( admin_url( 'admin-post.php' ), $form->getAttribute( 'action' ), 'The resume form submits to WordPress.' );
	frontman_runtime_assert( in_array( $form->getAttribute( 'target' ), [ '', '_self' ], true ), 'Assistant setup continues in the same tab.' );
	frontman_runtime_assert( $html->evaluate( 'boolean(.//button[not(@type) or @type="submit"][normalize-space(.)="Continue assistant setup"] | .//input[@type="submit" and @value="Continue assistant setup"])', $form ), 'The submit control is labeled Continue assistant setup.' );
	$nonce = $html->evaluate( 'string(.//input[@name="_wpnonce"]/@value)', $form );
	frontman_runtime_assert( '' !== $nonce, 'The resume form includes a WordPress nonce.' );
	return [ 'action' => 'frontman_resume_assistant', '_wpnonce' => $nonce ];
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
	$subscriber_passwords = WP_Application_Passwords::get_user_application_passwords( $welcome_subscriber->ID );
	deactivate_plugins( $welcome_plugin );
	frontman_runtime_assert( ! is_wp_error( activate_plugin( $welcome_plugin ) ), 'Welcome activation failed.' );
	frontman_runtime_same( true, $mcp_enabled(), 'First site activation enables authenticated MCP.' );
	frontman_runtime_same( 403, frontman_runtime_http( 'GET', '/?rest_route=/frontman/v1/tools' )['status'], 'Activation does not grant anonymous catalog access.' );
	wp_cache_delete( $welcome_admin->ID, 'user_meta' );
	frontman_runtime_assert( $passwords === WP_Application_Passwords::get_user_application_passwords( $welcome_admin->ID ), 'Activation creates no Application Password for the administrator.' );
	$approval_url = admin_url( 'admin.php?page=frontman-assistant-approval' );
	foreach ( [ '' => '/index.php/frontman', '/index.php/%postname%/' => '/index.php/frontman', '/%postname%/' => '/frontman' ] as $structure => $path ) {
		update_option( 'permalink_structure', $structure );
		$notice = $welcome_page( $admin_cookie );
		foreach ( [ 'Frontman is active. Start here.', 'If you started in your AI assistant, choose Continue assistant setup.', 'To use the editor, choose Open Frontman and connect a supported AI provider.', 'Separate provider charges may apply.', 'backup', 'live site', esc_url( home_url( $path ) ) ] as $text ) {
			frontman_runtime_assert( false !== strpos( $notice, $text ), 'Activation notice missing: ' . $text );
		}
		frontman_runtime_assert( 1 === preg_match( '~<form method="post" action="' . preg_quote( esc_url( admin_url( 'admin-post.php' ) ), '~' ) . '">\\s*<input type="hidden" name="action" value="frontman_dismiss_welcome">\\s*<input type="hidden" id="_wpnonce" name="_wpnonce" value="([^"]+)"~', $notice, $nonce_match ), 'Welcome form must submit its action and nonce to admin-post.' );
		$admin_nonce = $nonce_match[1];
		$notice_html = $welcome_html( $notice );
		frontman_runtime_same( home_url( $path ), $notice_html->evaluate( 'string(//a[normalize-space(.)="Open Frontman"]/@href)' ), 'The welcome still opens the editor.' );
		$notice_resume = $resume_fields( $notice_html );
		$links = array_values( apply_filters( 'plugin_action_links_' . $welcome_plugin, [] ) );
		frontman_runtime_assert( false !== strpos( $links[0], esc_url( home_url( $path ) ) ) && false !== strpos( $links[0], 'Open Frontman' ), 'Plugin action uses the active permalink mode.' );
		frontman_runtime_assert( isset( $links[1] ), 'The plugin row includes a secondary action.' );
		$secondary = $welcome_html( $links[1] )->query( '//a[normalize-space(.)="Continue assistant setup"]' )->item( 0 );
		frontman_runtime_assert( null !== $secondary, 'The secondary plugin action is labeled Continue assistant setup.' );
		frontman_runtime_same( $approval_url, $secondary->getAttribute( 'href' ), 'The secondary plugin action opens native assistant setup.' );
		frontman_runtime_assert( in_array( $secondary->getAttribute( 'target' ), [ '', '_self' ], true ), 'The plugin action opens in the same tab.' );
		foreach ( [ '' => '', '&frontman_intent=assistant' => 'assistant', '&frontman_intent=editor' => '', '&frontman_intent[]=assistant' => '' ] as $query => $intent ) {
			$response = frontman_runtime_http( 'GET', '/wp-admin/admin.php?page=frontman' . $query . '&ref=private-reference', $admin_cookie, null, null, '', '', AUTH_COOKIE, false );
			$expected_url = 'assistant' === $intent ? add_query_arg( 'frontman_intent', 'assistant', home_url( $path ) ) : home_url( $path );
			frontman_runtime_same( 302, $response['status'], 'Admin launch redirects.' );
			frontman_runtime_assert( in_array( 'Location: ' . $expected_url, $response['headers'], true ), 'Admin launch forwards only the recognized UI intent.' );
		}
	}
	update_option( 'permalink_structure', '' );
	$editor_bundle = defined( 'FRONTMAN_CLIENT_URL' ) ? wp_parse_url( FRONTMAN_CLIENT_URL, PHP_URL_PATH ) : '/frontman.es.js';
	foreach ( [ '' => '', '?frontman_intent=assistant' => 'assistant', '?frontman_intent=unknown' => '', '?frontman_intent[]=assistant' => '' ] as $query => $intent ) {
		$response = frontman_runtime_http( 'GET', '/index.php/frontman' . $query, $admin_cookie, null, null, '', '', AUTH_COOKIE );
		frontman_runtime_same( 200, $response['status'], 'Frontman page loads for an administrator.' );
		frontman_runtime_assert( false !== strpos( $response['body'], $editor_bundle ), 'The editor and legacy intent page still load the editor bundle.' );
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

	// The plugin-row destination remains usable without the activation notice.
	$approval_path = wp_make_link_relative( $approval_url );
	$opaque_request = 'runtime_opaque-request';
	$anonymous_page = frontman_runtime_http( 'GET', $approval_path . '&request=' . $opaque_request );
	frontman_runtime_same( 302, $anonymous_page['status'], 'Anonymous visitors cannot inspect an approval request.' );
	frontman_runtime_assert( false !== strpos( implode( "\n", $anonymous_page['headers'] ), 'Location: ' . wp_login_url() . '?' ), 'Anonymous visitors go to WordPress login.' );
	frontman_runtime_same( 403, frontman_runtime_http( 'GET', $approval_path . '&request=' . $opaque_request, $subscriber_cookie, null, null, '', '', AUTH_COOKIE )['status'], 'Subscribers cannot inspect an approval request.' );
	// A valid request would inspect the handoff remotely. Only exercise local input validation.
	foreach ( [ '', '&request=', '&request%5B%5D=array', '&request=not%20opaque' ] as $query ) {
		$approval_page = frontman_runtime_http( 'GET', $approval_path . $query, $admin_cookie, null, null, '', '', AUTH_COOKIE );
		frontman_runtime_same( 200, $approval_page['status'], 'Missing or malformed requests render inline in wp-admin: ' . $query );
		$html = $welcome_html( $approval_page['body'] );
		frontman_runtime_assert( $html->evaluate( 'boolean(//*[@id="wpbody-content"]//*[contains(concat(" ", normalize-space(@class), " "), " wrap ")]//text()[normalize-space(.) and not(ancestor::h1)])' ), 'The native page includes a visible setup state.' );
		frontman_runtime_assert( false === strpos( $approval_page['body'], 'frontman-runtime-config' ) && false === strpos( $approval_page['body'], $editor_bundle ), 'The native approval page must not load the editor.' );
		frontman_runtime_assert( ! $html->evaluate( 'boolean(//form[.//input[@name="action" and @value="frontman_approve_assistant"]])' ), 'Invalid requests must not offer approval.' );
		frontman_runtime_assert( ! $html->evaluate( 'boolean(//button[normalize-space(.)="Connect this site"] | //a[normalize-space(.)="Connect this site"] | //input[@type="submit" and @value="Connect this site"])' ), 'Blocked states must not offer Connect this site.' );
		if ( '' === $query ) {
			$page_resume = $resume_fields( $html );
		}
	}

	$approve = [ 'action' => 'frontman_approve_assistant', 'request' => $opaque_request ];
	foreach ( [ $approve, $notice_resume ] as $protected_fields ) {
		$action = $protected_fields['action'];
		$anonymous_post = $welcome_request( '', $protected_fields );
		frontman_runtime_assert( in_array( $anonymous_post['status'], [ 400, 401, 403 ], true ), 'Anonymous POST must be denied: ' . $action );
		frontman_runtime_same( 403, $welcome_request( $subscriber_cookie, $protected_fields )['status'], 'Subscriber POST must be denied: ' . $action );
		frontman_runtime_same( 405, frontman_runtime_http( 'GET', '/wp-admin/admin-post.php?action=' . $action, $admin_cookie, null, null, '', '', AUTH_COOKIE )['status'], 'GET must not perform ' . $action );
		unset( $protected_fields['_wpnonce'] );
		frontman_runtime_same( 403, $welcome_request( $admin_cookie, $protected_fields )['status'], 'Administrator POST requires a nonce: ' . $action );
		$protected_fields['_wpnonce'] = 'invalid';
		frontman_runtime_same( 403, $welcome_request( $admin_cookie, $protected_fields )['status'], 'An invalid nonce must be rejected: ' . $action );
	}

	// Exercise both real forms, but never follow the redirect to Frontman.
	$resume_url = 'https://' . ( defined( 'FRONTMAN_HOST' ) ? FRONTMAN_HOST : 'api.frontman.sh' ) . '/wordpress/connect/resume';
	$proof_path = '/index.php?rest_route=/frontman/v1/setup-proof/';
	$unknown = rtrim( strtr( base64_encode( random_bytes( 32 ) ), '+/', '-_' ), '=' );
	frontman_runtime_same( 404, frontman_runtime_http( 'GET', $proof_path . $unknown )['status'], 'There is no public proof for an unknown challenge.' );
	foreach ( [ $notice_resume, $page_resume ] as $resume ) {
		$response = $welcome_request( $admin_cookie, $resume );
		frontman_runtime_same( 302, $response['status'], 'A valid resume POST redirects.' );
		$locations = preg_grep( '/^Location: /i', $response['headers'] );
		frontman_runtime_same( 1, count( $locations ), 'The resume POST has one redirect destination.' );
		$location = substr( reset( $locations ), strlen( 'Location: ' ) );
		[ $destination, $query ] = array_pad( explode( '?', $location, 2 ), 2, '' );
		frontman_runtime_same( $resume_url, $destination, 'Resume redirects only to the configured Frontman HTTPS endpoint.' );
		$params = explode( '&', $query );
		sort( $params );
		frontman_runtime_same( 2, count( $params ), 'Only site and challenge may appear in the redirect; never the verifier.' );
		frontman_runtime_assert( 1 === preg_match( '/^challenge=([A-Za-z0-9_-]{43})$/D', $params[0], $match ), 'Resume sends a base64url PKCE challenge.' );
		frontman_runtime_same( 'site=' . rawurlencode( site_url() ), $params[1], 'Resume sends the encoded WordPress site URL.' );
		$proof = frontman_runtime_http( 'GET', $proof_path . $match[1] );
		frontman_runtime_same( 200, $proof['status'], 'The resume challenge has a public WordPress proof.' );
		frontman_runtime_assert( [ 'challenge' => $match[1] ] === json_decode( $proof['body'], true, 512, JSON_THROW_ON_ERROR ), 'Public proof returns only the challenge.' );
		if ( isset( $previous_challenge ) ) {
			frontman_runtime_same( 404, frontman_runtime_http( 'GET', $proof_path . $previous_challenge )['status'], 'A new setup in the same admin session supersedes the earlier proof.' );
		}
		$previous_challenge = $match[1];
	}
	frontman_runtime_same( 403, $welcome_request( $admin_cookie, $approve + [ '_wpnonce' => $notice_resume['_wpnonce'] ] )['status'], 'A valid resume nonce cannot approve a pending setup.' );

	// This suite runs WordPress without a Frontman HTTP server. Exercise the inspected page states
	// with the live session/proof, then submit the rendered form to WordPress's admin-post route.
	$verifier = get_transient( 'frontman_setup_' . hash( 'sha256', site_url() . '|' . $welcome_admin->ID . '|' . $admin_token ) );
	frontman_runtime_assert( is_string( $verifier ), 'The resume POST established the administrator session.' );
	$old_cookie = $_COOKIE[ LOGGED_IN_COOKIE ] ?? null;
	$_COOKIE[ LOGGED_IN_COOKIE ] = wp_generate_auth_cookie( $welcome_admin->ID, time() + HOUR_IN_SECONDS, 'logged_in', $admin_token );
	try {
		$returned_url = 'https://' . Frontman_UI::host() . '/wordpress/connect/returned';
		update_option( 'frontman_mcp_enabled', false );
		$attempt = frontman_runtime_http( 'POST', '/index.php/frontman/mcp/connect-if-enabled', $admin_cookie, Frontman_Auth::create_nonce(), '{}', '', '', AUTH_COOKIE );
		frontman_runtime_same( 409, $attempt['status'], 'Editor sign-in respects an administrator who disabled MCP.' );
		$error = json_decode( $attempt['body'], true, 512, JSON_THROW_ON_ERROR );
		frontman_runtime_same( 'frontman_mcp_disabled', $error['code'], 'The editor can distinguish an opt-out from a failed grant.' );
		frontman_runtime_same( false, $error['credential_created'], 'An opt-out must not create a password.' );
		frontman_runtime_same( false, $mcp_enabled(), 'Automatic linking must not restore MCP access.' );
		frontman_runtime_same( null, Frontman_Assistant_Setup::confirmed_return_url( null ), 'A failed inspect cannot return to Frontman.' );
		$render = static function ( string $status, array $metadata ) use ( $opaque_request, $verifier, $welcome_html ): DOMXPath {
			ob_start();
			Frontman_Assistant_Setup::render_inspected_request( $opaque_request, $verifier, [ 'status' => $status, 'email' => 'owner@example.test' ] + $metadata );
			return $welcome_html( ob_get_clean() );
		};
		foreach ( [
			[ [], 'Connect this site' ],
			[ [ 'continuation' => null ], 'Connect this site' ],
			[ [ 'continuation' => 'https://other.example/return' ], 'Connect this site' ],
			[ [ 'continuation' => 'checkout' ], 'Connect site and continue to checkout' ],
			[ [ 'continuation' => 'assistant' ], 'Connect site and continue' ],
		] as [ $metadata, $label ] ) {
			$metadata['return_url'] = 'https://other.example/return';
			$metadata['request'] = $opaque_request;
			frontman_runtime_same( null, Frontman_Assistant_Setup::confirmed_return_url( [ 'status' => 'pending' ] + $metadata ), 'A pending inspect cannot return to Frontman.' );
			frontman_runtime_same( 'Connect this site' === $label ? null : $returned_url, Frontman_Assistant_Setup::confirmed_return_url( [ 'status' => 'approved' ] + $metadata ), 'Only a confirmed approval with a continuation may return, to the exact Frontman endpoint with no parameters.' );
			$html = $render( 'pending', $metadata );
			frontman_runtime_same( $label, $html->evaluate( 'string(//form/button[1])' ), 'Consent names only the inspected continuation.' );
			frontman_runtime_same( admin_url( 'admin-post.php' ), $html->evaluate( 'string(//form[@method="post" and not(@target)]/@action)' ), 'Consent submits to WordPress in the existing tab.' );
			frontman_runtime_assert( false !== strpos( $html->evaluate( 'string(/)' ), 'administrator permissions across the WordPress REST API' ), 'All continuations disclose the same site grant.' );
			frontman_runtime_assert( ! $html->evaluate( 'boolean(//input[@name="continuation" or @name="return_url"])' ), 'Continuation is not a browser-supplied form field.' );
			$approve_nonce = $html->evaluate( 'string(//form/input[@name="_wpnonce"]/@value)' );

			$html = $render( 'approved', $metadata );
			frontman_runtime_assert( false !== strpos( $html->evaluate( 'string(/)' ), 'Frontman saved the connection to ' . site_url() ), 'Viewing an approved request renders a local confirmation.' );
			frontman_runtime_assert( ! $html->evaluate( 'boolean(//script | //meta[@http-equiv="refresh"])' ), 'Viewing an approved request never navigates or closes the tab.' );
			if ( 'Connect this site' === $label ) {
				frontman_runtime_assert( false !== strpos( $html->evaluate( 'string(/)' ), 'Return to your Frontman setup tab' ) && ! $html->evaluate( 'boolean(//form)' ), 'Released setup still ends at its WordPress checkpoint.' );
			} else {
				frontman_runtime_assert( $html->evaluate( 'boolean(//form[input[@name="check_status"]]/button[normalize-space(.)="Continue to Frontman"])' ), 'Revisiting a saved one-tab request requires an explicit status check to leave.' );
			}
		}
		$check_nonce = $html->evaluate( 'string(//form/input[@name="_wpnonce"]/@value)' );
		frontman_runtime_same( 403, $welcome_request( $admin_cookie, $approve + [ '_wpnonce' => $check_nonce ] )['status'], 'A status-check nonce must not authorize creating a password.' );
		$cancel = $welcome_request( $admin_cookie, $approve + [ '_wpnonce' => $approve_nonce, 'cancel' => '1', 'continuation' => 'checkout', 'return_url' => 'https://other.example/return' ] );
		frontman_runtime_same( 303, $cancel['status'], 'Cancel redirects locally.' );
		frontman_runtime_assert( in_array( 'Location: ' . admin_url( 'plugins.php' ), $cancel['headers'], true ), 'Cancel ignores browser-supplied continuation and return URLs.' );
		wp_cache_flush_runtime(); // admin-post consumed the proof in a separate PHP process.
		$html = $render( 'pending', [ 'continuation' => 'checkout' ] );
		frontman_runtime_assert( $html->evaluate( 'boolean(//form[input[@name="check_status"]]/button[normalize-space(.)="Check connection status"])' ), 'A pending save without a live proof offers only a status check, not another grant.' );
	} finally {
		if ( null === $old_cookie ) {
			unset( $_COOKIE[ LOGGED_IN_COOKIE ] );
		} else {
			$_COOKIE[ LOGGED_IN_COOKIE ] = $old_cookie;
		}
	}
	$home = get_option( 'home' );
	try {
		update_option( 'home', site_url( '/public-site' ) );
		$page = frontman_runtime_http( 'GET', $approval_path, $admin_cookie, null, null, '', '', AUTH_COOKIE );
		frontman_runtime_assert( false !== strpos( $page['body'], 'different WordPress Address and Site Address' ) && false === strpos( $page['body'], 'name="action" value="frontman_resume_assistant"' ), 'A split installation explains why assistant setup is unavailable instead of starting it.' );
		frontman_runtime_same( 409, $welcome_request( $admin_cookie, $page_resume )['status'], 'An old form cannot start setup after the public site URL changes.' );
	} finally {
		update_option( 'home', $home );
	}
	// WordPress installations can customize the public REST namespace via this core hook.
	$rest_prefix = static function (): string { return 'custom-api'; };
	$permalink_before = get_option( 'permalink_structure' );
	try {
		update_option( 'permalink_structure', '/%postname%/' );
		add_filter( 'rest_url_prefix', $rest_prefix );
		ob_start();
		Frontman_Assistant_Setup::resume_form();
		$form = ob_get_clean();
		frontman_runtime_assert( false !== strpos( $form, 'different REST address' ) && false === strpos( $form, '<form' ), 'A nonstandard REST prefix blocks setup before consent or password creation.' );
	} finally {
		remove_filter( 'rest_url_prefix', $rest_prefix );
		update_option( 'permalink_structure', $permalink_before );
	}
	foreach ( [ $welcome_admin->ID => $passwords, $welcome_subscriber->ID => $subscriber_passwords ] as $user_id => $before ) {
		wp_cache_delete( $user_id, 'user_meta' );
		frontman_runtime_assert( $before === WP_Application_Passwords::get_user_application_passwords( $user_id ), 'Setup navigation and rejected approvals must not create credentials.' );
	}

	update_option( 'frontman_mcp_enabled', false );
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
