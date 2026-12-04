# WordPress-first sign-in with assistant setup open

These are the two pages in one Chromium session after embedded sign-in and before site approval:

- `assistant-pending.png`: the original Frontman setup page, reloaded with no connected site.
- `wordpress-first.png`: the WordPress tab still offers **Connect your agent** and **Edit in Frontman**.

The test starts with an installed plugin, a WordPress administrator session, and a signed-in Frontman account, but no embedded-client token or connected site. It completes the plugin's real sign-in popup. The server test also compares the administrator’s Application Password IDs before and after the browser interaction. Those database assertions are not visible in the screenshots.

To capture these again, run the WordPress runtime suite with its PostgreSQL and browser prerequisites available, using a fresh test database suffix:

```sh
export MIX_TEST_DB_SUFFIX="_wp_isolation_$(date +%s)_$$"
export FRONTMAN_WP_EVIDENCE_DIR="$PWD/docs/screenshots/wordpress-first"
FRONTMAN_REQUIRE_WP_SDK=1 make test-wordpress-runtime
```
