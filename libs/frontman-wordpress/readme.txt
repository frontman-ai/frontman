=== Frontman - AI Website Editor ===
Contributors: frontmanai
Tags: ai editor, website editor, elementor, woocommerce, ai
Requires at least: 6.0
Tested up to: 7.1.5
Requires PHP: 7.4
Stable tag: 5.9.0
License: GPL-2.0-or-later
License URI: https://www.gnu.org/licenses/gpl-2.0.html

Update an existing WordPress site with AI beside a live preview. Select a page element, describe the change, and review the result.

== Description ==

**Frontman is an AI editor for an existing WordPress site.** Open **Frontman** from the WordPress admin menu, keep the page visible, and describe the result that you want. Frontman can inspect supported WordPress structures, make the change, and refresh the preview for your review.

Use Frontman for focused site updates without hunting through page builders, theme screens, menus, widgets, and settings.

== One Task, From Request to Review ==

The screenshots show one complete task:

1. Open the page beside Frontman.
2. Select the FAQ title that needs an update.
3. Describe the new title in plain language.
4. Frontman inspects the WordPress content and applies the supported change.
5. Review the refreshed page before you continue.

For headers and footers, Frontman can inspect candidate templates, template parts, menus, widgets, and Elementor content. The structure that controls the rendered page depends on the site.

[Learn how to identify and edit a WordPress header or footer](https://frontman.sh/blog/how-to-edit-wordpress-header-footer/?utm_source=wordpress.org&utm_medium=plugin-readme&utm_campaign=frontman-wordpress&utm_content=task-proof).

== Before You Install ==

Frontman requires:

* WordPress administrator access
* A Frontman account with GitHub or Google sign-in
* A supported AI provider connected with OAuth or an API key
* A current backup, with staging recommended for higher-risk changes

Frontman does not include a model credential. Your provider can apply its own usage limits and charges.

Activating Frontman for the first time on an individual site enables its MCP endpoints. They accept requests authenticated with a WordPress administrator's Application Password. Activation does not create a password or link a Frontman account. To turn these endpoints off, go to **Settings → Frontman**, uncheck **Allow MCP connections**, and save. This does not revoke existing Application Passwords.

== Common Tasks ==

Use Frontman to:

* Update page copy, headlines, buttons, and calls to action
* Edit posts, pages, and Gutenberg blocks
* Adjust supported Elementor content with Elementor-aware tools
* Update WooCommerce products and other supported store data
* Change navigation menus, templates, template parts, and supported widgets
* Update Additional CSS and allowlisted site settings
* Read or update supported SEO title and description overrides when a compatible provider is available
* Inspect a page and explain which supported WordPress structure can control it

== How Frontman Works ==

Frontman puts an AI editor beside a live view of your site. Select mode adds context from the visible element to your request.

Frontman then uses WordPress, Elementor, or WooCommerce tools that match the request. The preview refreshes after a supported change, so you can review the page in the same workspace.

Frontman works with WordPress content and structures that its current tools support. Custom themes, custom plugins, hosting controls, and unsupported page builders can require a different workflow.

== Installation Location ==

`wp_get_site_info` omits installation paths by default. For a user-requested location check, `include_installation_paths: true` adds an `installation` object.

`installation.abspath` reports WordPress's configured `ABSPATH`. `installation.resolved_abspath` resolves symbolic links with `realpath`, or returns null if resolution fails. Both paths use forward slashes and a trailing slash. The tool accepts no path input and grants no file-content or directory-listing access.

These paths describe the PHP runtime, not necessarily the host path or public document root. Multisite sites can share a root. Separate containers can report identical paths. These fields do not provide a unique installation identity.

Paths can reveal hosting details or account names. Requested path results can enter the selected AI provider's request context and stored task history.

== Native Post Authors ==

`wp_create_post` and `wp_update_post` accept an optional positive integer `author` account ID. Omission uses the current user on creation and preserves the existing author on update. These tools assign one native WordPress author, not guest authors or coauthors. They do not create accounts or change roles.

The acting user needs the post type's create capability or permission to edit the existing post. A new published or private status requires the mapped publish capability. An explicit other account requires the mapped `edit_others_posts` capability, even when that author stays unchanged. Target accounts do not need a particular role. Frontman also requires author support and, on multisite, current-site membership. These are Frontman safeguards, not additional WordPress directory policy requirements.

For a user-requested author task, `wp_find_users` searches either login or display name on the current site. It requires both `manage_options` and `list_users`. Each page contains at most 20 candidates in account-ID order, with total and pagination metadata. Results contain only account ID, login, and display name. They do not prove assignment eligibility.

Search uses a literal substring of at most 100 Unicode characters after whitespace trimming. Empty input and input that starts or ends with `*` are rejected before any lookup. This restriction includes whitespace-wrapped boundary asterisks and asterisk-only input. Interior `*`, `%`, `_`, and quotes are literal. Case sensitivity depends on the database collation.

Consider the remaining pages before selecting an account. If multiple accounts can match the requested identity, ask which account the user means. Never guess an ID or select the first ambiguous result. Read back successful assignment with `wp_read_post`.

== Optional SEO Tools ==

`wp_read_seo` reads stored SEO overrides from Yoast SEO Free or SureRank. `wp_update_seo` supports Yoast SEO Free only. Frontman does not install either plugin.

Both tools also support one `focus_keyphrase`, stored through Yoast Free as `focuskw`. A focus-only update preserves title and description. Omission preserves the keyphrase; an empty string clears it. Reads and mutation snapshots include it. This is an analysis input, not a rendered keywords tag. Secondary keywords, synonyms, related keyphrases, and Premium support are not included.

SureRank support is read-only. The reader returns stored `page_title`, `page_description`, and `focus_keyword` values through SureRank's raw metadata accessor. Missing values return empty strings, not inherited templates or generated text. Reads do not initialize or update metadata. SureRank 1.10.2 defines the integration-test contract. Runtime eligibility requires the active, loaded plugin and its raw metadata reader. Canonical URLs and social overrides are outside this tool's field set.

Both providers require WordPress 6.9 or later. Yoast reads require its initialized metadata reader. Yoast updates also require its setters, deleter, and registered metadata sanitizers. The integration-test matrix includes Yoast 28.6 on WordPress 7.0.2 with PHP 8.4, Yoast 28.4 on WordPress 7.0.2 with PHP 7.4 and 8.4, and Yoast 19.9 on WordPress 6.9.9 with PHP 8.2. These pins define test coverage, not production eligibility. Future Yoast versions must pass the same runtime contract. Premium and active Rank Math, All in One SEO, or The SEO Framework disable these tools. Frontman cannot detect every custom SEO owner.

`wp_get_site_info.seo_unavailable_reason` retains its existing meaning: the reason that SEO updates are unavailable. The additive `seo_capabilities` object reports `provider`, `read`, `write`, `supported_fields`, and separate read/write reasons. For SureRank, reads are available but writes are not. Each post still requires post and metadata edit permissions. Simultaneously active Yoast and SureRank disable both SEO tools because ownership is ambiguous.

Supported objects are posts, pages, and editable non-attachment custom post types with an admin interface, including authorized drafts and private content. Revisions, autosaves, attachments, and internal WordPress object types are not supported.

The post ID must be a positive integer. An update must include a title, description, or focus_keyphrase. Omitted fields stay unchanged. Empty strings clear overrides and restore Yoast templates or defaults, not necessarily empty rendered tags.

Yoast Free also supports `wp_read_term_seo`/`wp_update_term_seo` for public taxonomy terms and `wp_read_post_type_archive_seo`/`wp_update_post_type_archive_seo` for public CPT archives. SureRank does not support these archive tools.

The term reader requires `taxonomy` and exactly one of `term_id` or `slug`. Updates require `taxonomy` and the resolved positive integer `term_id`. Archive tools require `post_type` from `wp_get_site_info`. CPT archives are generated routes, not backing pages.

Archive updates accept only `title` and `description`, with at least one supplied. Omitted fields stay unchanged. Empty term values clear overrides. Empty CPT archive values restore Yoast defaults, including nonempty title templates. Results include the target URL and observed values, not computed tags.

Archive reads and updates require administrator access. Terms also require term-edit permission. CPT archives require Yoast settings permission. `seo_capabilities.targets` reports separate term and CPT archive availability. Archive updates use native Yoast sanitizers and refresh indexables. After a failure, read the target again before retrying. External caches still require separate refresh.

`indexable_refreshed` reports persisted indexable readback. It is false when Yoast disables indexable persistence, such as on staging. Stored settings can still save. Verify rendered tags separately.

Results confirm stored overrides, not rendered HTML or search-engine indexing. Yoast expands variables on later requests. External full-page caches and CDNs have separate refresh behavior.

Explicit social overrides stay unchanged and can differ from the SEO title or description. Persistence errors report observed state or mark readback as uncertain. A successful result for one page does not establish success for other pages.

== Code Snippets Inspection ==

On single-site installations with Code Snippets 4.0 or later active, `wp_search_code_snippets` searches stored snippet titles and code for a literal string and returns up to 20 matches without source. `wp_read_code_snippet` reads one match by ID, including stored source, activation state, and scope. Multisite and earlier plugin versions are not yet supported. Both tools are read-only and require Code Snippets management permission.

An unavailable error does not mean the snippet has never failed: save-time errors are not necessarily persisted. Stored source and activation state do not establish that a shortcode is registered or that the current page executes the snippet. No snippet is activated, validated, or run by these tools.

== Public Text Files ==

`wp_read_public_file` and `wp_write_public_file` support only `robots.txt`, `llms.txt`, and `llms-full.txt` at the site root. They do not expose theme, plugin, or arbitrary files. Each file supports at most 128 KiB of UTF-8 text.

Reads show local content, a revision, and a separate public HTTP observation. Public output can come from WordPress, a host, or a CDN. Frontman cannot prove which system controls that output.

Writes require administrator access, the `edit_files` capability, and host permission for file changes. Supported sites use a single-site, domain-root installation with matching home/site origins and a writable local filesystem. Multisite, subdirectory installations, symlinked roots, unsafe targets, and non-direct filesystem transports are not supported. Frontman does not change host security policies or request FTP credentials.

Before each write, Frontman reads the current state and asks for approval of the proposed diff. A stale revision blocks the write. Revision checks are best-effort conflict detection, not a lock against external file writers.

CAUTION: Before creating a physical `robots.txt`, review the loss of generated output. The physical file replaces generated rules and sitemap updates. Restoring generated output requires manual removal of the physical file in this version. An unavailable public observation blocks file creation. A successful public response that differs from an existing physical file blocks updates.

Frontman stores one previous snapshot per filename in WordPress options, outside the public root. Reads expose that snapshot. To restore previous physical content, read the current revision and approve a write through the same tool. Files and snapshots remain after plugin deactivation.

Write results distinguish `saved` from `verified`. A saved file is not necessarily the file that visitors receive. Public timeouts, unexpected status codes, size limits, or content differences mean verification failed. Frontman reports the reason without automatic retries or rollback. An existing physical file can be updated when public observation is unavailable, with an explicit warning. These tools do not guarantee crawler behavior.

During a user-requested task, local content, public observations, and previous snapshots can enter AI request context and stored task history. Do not put secrets in these public files.

== Safety, Limits, and Data ==

Only WordPress administrators with the `manage_options` capability can access Frontman. The plugin uses WordPress nonces, sanitizes inputs, and restricts option changes to an allowlist.

Frontman for WordPress is production-ready. Compatibility depends on your theme, page builder, plugin stack, and hosting setup.

Keep a current backup and review each change. Use staging for higher-risk changes.

When you submit a request, relevant site content can pass through Frontman AI to your configured model provider. The Third-Party Services section summarizes this data flow.

During an active, user-requested chat task, SEO tool results can include overrides from authorized drafts and private content. Frontman sends these results to the selected AI provider as request context. Frontman also stores the results in task history. This process uses the existing chat request and consent flow.

During a user-requested author task, lookup account IDs, logins, and display names can enter the selected AI provider's request context and stored task history. Names and logins can be personal data even though lookup excludes emails and private metadata. This feature uses the existing chat request and consent flow, not a new service.

== Open Source and Support ==

The Frontman plugin is open source under GPLv2 or later. [Browse the code on GitHub](https://github.com/frontman-ai/frontman?utm_source=wordpress.org&utm_medium=plugin-readme&utm_campaign=frontman-wordpress&utm_content=open-source-section).

For product details, visit [Frontman for WordPress](https://frontman.sh/wordpress/?utm_source=wordpress.org&utm_medium=plugin-readme&utm_campaign=frontman-wordpress&utm_content=product-details). To report a problem, [open a GitHub issue](https://github.com/frontman-ai/frontman/issues?utm_source=wordpress.org&utm_medium=plugin-readme&utm_campaign=frontman-wordpress&utm_content=open-issue).

== Installation ==

1. Download the Frontman plugin release ZIP or upload the `frontman-agentic-ai-editor` folder to `/wp-content/plugins/`
2. Activate the plugin through the **Plugins** menu
3. Open **Frontman** from the WordPress admin menu (you must be logged in as an admin)
4. Sign in to Frontman at `api.frontman.sh` with GitHub or Google when prompted
5. Reopen **Frontman** from the WordPress admin menu if Frontman does not redirect you back automatically
6. Connect an AI provider with OAuth or add an API key
7. Start describing WordPress edits beside the live preview

== Frequently Asked Questions ==

= What do I need before my first task? =

You need administrator access, a Frontman account, and a supported AI provider connected with OAuth or an API key. Frontman does not include model access. You do not need another server.

= What can Frontman change? =

Current tools support posts, pages, Gutenberg blocks, menus, templates, template parts, widgets, allowlisted settings, Additional CSS, Elementor content, and WooCommerce data.

= Does Frontman work with every theme? =

No. Support depends on the structure that controls the rendered page. Custom themes, plugins, hosting controls, and unsupported builders can require another workflow.

= Can I use Frontman in production? =

Yes. Frontman for WordPress is production-ready. Keep a current backup, review each change, and use staging for higher-risk changes.

= What data is sent to Frontman AI? =

The hosted service processes your prompts, relevant site or store content, tool results, and task history. It sends request context to your selected AI provider. See Third-Party Services and the Privacy Policy below.

== Third-Party Services ==

This plugin and the hosted Frontman service connect to these external services:

**Frontman Client and API**
The plugin loads its interface from `app.frontman.sh` and connects to `api.frontman.sh`. Frontman processes prompts, relevant site or store content, tool results, and stored task history to run the agent. SEO tool results can include stored title and description overrides from authorized drafts and private content. Author lookup results can include account IDs, logins, and display names in request context and task history. Stored provider credentials use server-side encryption.

**Continue assistant setup** sends the WordPress site address and a temporary setup challenge to Frontman. WordPress shows the requesting Frontman account before asking for approval. If you approve the connection, WordPress enables MCP access and sends Frontman the tool endpoint URLs, your WordPress username, and a new Application Password over HTTPS. The password grants your account permissions across the WordPress REST API. Disabling MCP does not revoke it. To revoke the password, go to **Users → Profile → Application Passwords**.

If the approval button says **Connect site and continue** or **Connect site and continue to checkout**, WordPress returns to Frontman in the same tab after it confirms the site was saved. **Connect this site** keeps the confirmation in WordPress.

* Services: [Client](https://app.frontman.sh), [API](https://api.frontman.sh)
* Provider: Frontman AI
* Policies: [Terms](https://frontman.sh/terms/), [Privacy](https://frontman.sh/privacy/)

**AI Model Providers**
Frontman sends the context needed for your request to your selected AI provider. That provider processes data under its terms and privacy policy.

**WorkOS, GitHub, and Google Sign-In**
WorkOS AuthKit provides GitHub and Google sign-in. WorkOS and your selected provider process account and authentication data.

* WorkOS: [Service](https://workos.com), [Terms](https://workos.com/terms), [Privacy](https://workos.com/privacy)
* GitHub: [Service](https://github.com), [Terms](https://docs.github.com/en/site-policy/github-terms/github-terms-of-service), [Privacy](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement)
* Google: [Service](https://accounts.google.com), [Terms](https://policies.google.com/terms), [Privacy](https://policies.google.com/privacy)

**Analytics and Diagnostics**
Heap measures product use and onboarding. Sentry records errors and performance diagnostics. These services can process interaction, session, device, browser, identifier, and diagnostic data. Frontman uses Heap based on consent where required.

* Heap: [Service](https://heap.io), [Privacy](https://www.heap.io/privacy)
* Sentry: [Service](https://sentry.io), [Privacy](https://sentry.io/privacy/)

**Optional PHP Error Reports**
PHP error reports are off by default. An administrator can enable or disable them under Settings > Frontman. This setting controls PHP reports only, not diagnostics from the hosted browser client.

When enabled, unexpected Frontman tool exceptions send reports directly to Sentry. Reports include exception types, sanitized stack traces, tool names, and Frontman, WordPress, and PHP versions. Stack traces retain function names, line numbers, and plugin-relative paths or external file names. Reports omit exception messages, source code, arguments, request bodies, cookies, nonces, site URLs, and user context. Sentry receives the server IP address through the network connection.

Expected validation errors and unrelated WordPress errors do not produce PHP reports. Reporting requires the PHP cURL and mbstring extensions. Reporting failures do not replace tool results. Delivery has a two-second HTTP timeout.

Loading the Frontman UI requests hosted client assets. Your site content is not sent to the Frontman API or model providers until you actively use the chat interface and submit a message.

== Screenshots ==

1. Open the FAQ page beside Frontman and identify the title that needs an update.
2. Select the title and describe the requested change in plain language.
3. Frontman inspects the WordPress content while the page remains visible.
4. Review the updated title in the refreshed page preview.

== Changelog ==

= 5.9.0 =
* Sync the Frontman plugin release with Frontman v5.9.0
* See the GitHub release notes for the full cross-product changelog

= 5.8.0 =
* Sync the Frontman plugin release with Frontman v5.8.0
* See the GitHub release notes for the full cross-product changelog

= 5.7.0 =
* Sync the Frontman plugin release with Frontman v5.7.0
* See the GitHub release notes for the full cross-product changelog

= 5.6.0 =
* Sync the Frontman plugin release with Frontman v5.6.0
* See the GitHub release notes for the full cross-product changelog

= 5.5.0 =
* Sync the Frontman plugin release with Frontman v5.5.0
* See the GitHub release notes for the full cross-product changelog

= 5.4.0 =
* Sync the Frontman plugin release with Frontman v5.4.0
* See the GitHub release notes for the full cross-product changelog

= 5.3.0 =
* Sync the Frontman plugin release with Frontman v5.3.0
* See the GitHub release notes for the full cross-product changelog

= 5.2.0 =
* Sync the Frontman plugin release with Frontman v5.2.0
* See the GitHub release notes for the full cross-product changelog

= 5.1.0 =
* Sync the Frontman plugin release with Frontman v5.1.0
* See the GitHub release notes for the full cross-product changelog

= 5.0.0 =
* Sync the Frontman plugin release with Frontman v5.0.0
* See the GitHub release notes for the full cross-product changelog

= 4.0.0 =
* Sync the Frontman plugin release with Frontman v4.0.0
* See the GitHub release notes for the full cross-product changelog

= 3.1.0 =
* Sync the Frontman plugin release with Frontman v3.1.0
* See the GitHub release notes for the full cross-product changelog

= 3.0.0 =
* Sync the Frontman plugin release with Frontman v3.0.0
* See the GitHub release notes for the full cross-product changelog

= 2.0.0 =
* Sync the Frontman plugin release with Frontman v2.0.0
* See the GitHub release notes for the full cross-product changelog

= 1.4.0 =
* Sync the Frontman plugin release with Frontman v1.4.0
* See the GitHub release notes for the full cross-product changelog

= 1.3.0 =
* Keep the WordPress plugin aligned with the Frontman v1.3.0 release train.
* Refresh WordPress.org listing metadata, including the tested WordPress version, to keep the plugin page current for new installers.
* Improve plugin-directory search copy around AI WordPress editing, live preview editing, Elementor editing, and WooCommerce store management.
* Add clearer FAQ entries for AI page editing, Elementor support, WooCommerce tools, and the live preview workflow.
* Improve screenshot captions so users can understand the AI editor, live preview, visual selection, and WooCommerce editing workflow before installing.

= 1.2.0 =
* Improve WordPress.org listing copy for non-developer WordPress teams.
* Position Frontman more clearly as an AI website editor for marketers, content teams, support teams, store operators, and agencies.
* Highlight practical editing workflows for pages, posts, Gutenberg blocks, Elementor pages, WooCommerce data, menus, templates, widgets, settings, and Additional CSS.
* Clarify the live preview workflow so users know they can review site changes beside the AI editor.
* Expand safety and third-party service details so administrators understand access controls, data flow, and recommended staging-site use before using AI editing on important sites.

= 1.1.0 =
* Update WordPress.org listing copy for non-developer WordPress teams
* Position Frontman as an AI website editor for marketers, content teams, support teams, store operators, and agencies
* Highlight live preview editing, visual selection, Elementor support, WooCommerce tools, safety controls, and third-party data handling

= 1.0.0 =
* Launch Frontman for WordPress as a self-contained AI editing plugin
* Add native tools for posts, pages, blocks, Elementor, WooCommerce, menus, templates, widgets, safe options, and Additional CSS
* Run WordPress, Elementor, and WooCommerce tools directly inside the PHP plugin
* Improve safety with admin-only access, nonces, sanitized inputs, allowlisted options, and safer CSS validation
* Strengthen WordPress source-of-truth guidance for Elementor and theme edits
* Fix WordPress admin menu icon alignment

= 0.18.2 =
* Improve Elementor mutation schemas so empty add-element, update-settings, full-page-data, and generated-child payloads are rejected before they reach Elementor

= 0.18.1 =
* Preserve existing WordPress page templates when saving or rolling back Elementor page data, and report any template side effect in Elementor tool responses

= 0.18.0 =
* Add WooCommerce tools for products, orders, customers, shipping, taxes, coupons, reports, settings, system status, and store data when WooCommerce is active

= 0.17.2 =
* Improve Elementor editing tool guidance and recovery errors for non-empty settings diffs and full-tree updates

= 0.17.1 =
* Align plugin metadata and release packaging for the next WordPress.org build

= 0.17.0 =
* Align plugin dependencies with the Frontman v0.17.0 maintenance release
* Keep WordPress package metadata current with the shared client and framework packages

= 0.16.1 =
* Fix image attachment uploads for WordPress media replacement workflows
* Strengthen Elementor rollback safety for precise widget and HTML-fragment edits

= 0.16.0 =
* Add Elementor selected-element context so Frontman can inspect and edit Elementor-backed selections more directly
* Add a WordPress media upload workflow that resolves user-provided images into Media Library attachments for posts and Elementor elements
* Preserve previous Elementor data as private rollback snapshots when updating, removing, or replacing Elementor content
* Fix WordPress page duplication so Elementor page metadata and post-backed navigation item metadata are preserved
* Run WordPress Elementor edits serially and route target metadata deterministically between settings edits and HTML-fragment edits

= 0.15.0 =
* Fix WordPress Playground relay requests so scoped tool calls and source-location POSTs keep the leading `/scope:...` path prefix
* Improve transient error handling in the shared Frontman UI with categorized errors, automatic retry, retry countdowns, and a manual retry button
* Keep WordPress editing sessions more reliable when network or relay requests fail temporarily

= 0.14.0 =
* Bump package versions for a maintenance release across the Frontman workspace

= 0.13.0 =
* Bump package versions for a maintenance release across the Frontman workspace

= 0.12.0 =
* Add production-ready WordPress support with PHP-native filesystem tools and plugin ZIP release packaging
* Add safer mutation history snapshots for WordPress editing tools
* Add richer WordPress editing tools for menus, blocks, templates, and cache workflows
* Require confirmation before destructive delete tools run
* Preserve freeform HTML during block mutations and limit widget mutations to supported safe widget types
* Remove the old standalone package and release flow from normal WordPress plugin operation

= 0.3.3 =
* Send the WordPress runtime nonce on plugin tool POST requests from the shared client
* Keep the WordPress plugin metadata aligned for the next release

= 0.3.2 =
* Remove the standalone package and remaining standalone references from the WordPress flow and release tooling
* Show a first-use caution warning reminding users to use backups and review experimental changes carefully

= 0.3.1 =
* Preserve freeform HTML while mutating blocks so block edits do not silently drop non-block content
* Restrict widget mutations to the supported safe widget types instead of generic direct option writes
* Add tests for the new menu, block, widget, template, and cache tools plus delete-confirm flows

= 0.3.0 =
* Add WordPress-native menu, block, widget, template, and cache tools that remove more admin tasks from the browser UI flow
* Require explicit confirmation for destructive WordPress delete tools before they run
* Capture pre-edit snapshots for the new mutating WordPress tools so tool history preserves the previous state

= 0.2.3 =
* Add `wp_create_menu_item` so the agent can add navigation links directly through WordPress tools
* Include pre-edit snapshots in menu item creation and update flows

= 0.2.2 =
* Include the prior asset state in mutating WordPress tool results so edit history captures what changed
* Add PHP mutation snapshot tests for posts, blocks, menus, options, and widgets

= 0.2.1 =
* Remove the extra server dependency from the WordPress plugin and release ZIP
* Run all normal file tools entirely inside the PHP plugin runtime
* Clear PHP file-tracker state on deactivate and uninstall

= 0.2.0 =
* Move the core filesystem tools into the WordPress plugin itself and stop relying on the Bun standalone for normal file operations
* Add PHP tests for the local core tool implementations

= 0.1.14 =
* For Lighthouse bootstrap, prefer using the bundled standalone binary as the Bun CLI before falling back to system Bun or installing Bun

= 0.1.13 =
* Prepare Bun and Lighthouse runtime dependencies only when the `lighthouse` tool is called, with the WordPress plugin performing the bootstrap before proxying the audit

= 0.1.12 =
* Detach bundled standalone startup more cleanly with `setsid`/stdin redirection to avoid tying the process to the originating web request

= 0.1.11 =
* Fix bundled standalone cleanup paths when Frontman classes are loaded during uninstall without bootstrap constants

= 0.1.10 =
* Install Bun on startup when needed and run `bun install` for standalone Lighthouse runtime dependencies

= 0.1.9 =
* Make `search_files` avoid Git fallback outside Git repositories and use plain filesystem search instead

= 0.1.8 =
* Improve plugin lifecycle cleanup during uninstall and deactivation

= 0.1.7 =
* Improve plugin deactivation cleanup

= 0.1.6 =
* Improve WordPress production tooling support

= 0.1.5 =
* Add plugin-side runtime logs for debugging tool execution

= 0.1.3 =
* Let `list_files` work outside Git repositories for typical WordPress hosting setups

= 0.1.2 =
* Improve file tool behavior on restrictive WordPress hosting setups

= 0.1.1 =
* Improve release packaging for the WordPress plugin

= 0.1.0 =
* Initial release
* 19 WordPress tools: posts, blocks, menus, options, templates, widgets
* File tools for theme and site editing
* Admin-only access with cookie-based authentication
* Settings page for API configuration
* Dev mode for local development
