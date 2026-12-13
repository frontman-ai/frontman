---
title: 'Best WordPress MCP Servers and Plugins in 2026'
seoTitle: 'Best WordPress MCP Servers and Plugins 2026'
pubDate: 2026-07-31T05:00:00Z
updatedDate: 2026-11-28T00:00:00Z
description: 'Compare WordPress MCP plugins by setup and permissions. See which server read our unpublished draft and what changed in a WooCommerce product edit.'
image: '/blog/best-wordpress-mcp-servers-and-plugins-2026-cover.png'
tags: ['wordpress', 'mcp', 'comparison', 'ai']
comparisonItems:
  - name: 'Royal MCP'
    url: 'https://wordpress.org/plugins/royal-mcp/'
    description: 'Focused WordPress MCP plugin with OAuth, API-key authentication, rate limiting, audit logs, and integrations.'
  - name: 'WordPress MCP Adapter'
    url: 'https://github.com/WordPress/mcp-adapter'
    description: 'Official WordPress package that exposes Abilities as MCP tools, resources, and prompts.'
  - name: 'Easy MCP AI'
    url: 'https://wordpress.org/plugins/easy-mcp-ai/'
    description: 'Free WordPress MCP plugin with broad content, SEO, analytics, and plugin tool coverage.'
  - name: 'StifLi Flex MCP'
    url: 'https://wordpress.org/plugins/stifli-flex-mcp/'
    description: 'Broad WordPress MCP server with tool profiles, OAuth, change tracking, and rollback.'
  - name: 'AI Engine'
    url: 'https://wordpress.org/plugins/ai-engine/'
    description: 'Established WordPress AI framework combining MCP with chatbots, content, forms, and model connectors.'
  - name: 'miniOrange Secure MCP Server'
    url: 'https://wordpress.org/plugins/miniorange-secure-mcp-server/'
    description: 'Governance-oriented MCP plugin with role policies, approval workflows, data rules, and audit logs.'
  - name: 'InstaWP MCP Server'
    url: 'https://github.com/InstaWP/mcp-wp'
    description: 'Node.js MCP server using the WordPress REST API, application passwords, and multi-site configuration.'
faq:
  - question: 'What is the best WordPress MCP server in 2026?'
    answer: 'For a ready-made plugin, start with Royal MCP. In our WordPress 7.1.5 test, it read an unpublished post without custom code. In Royal MCP 2.0.2 an API key acts as its bound WordPress account, so check that account’s permissions. Developers exposing custom Abilities should start with the official WordPress MCP Adapter.'
  - question: 'Is there an official WordPress MCP server?'
    answer: 'Yes. The WordPress MCP Adapter is the official WordPress package for exposing WordPress Abilities as MCP tools, resources, and prompts. It supports HTTP and STDIO transports, but it is developer infrastructure rather than a complete site-owner editing product.'
  - question: 'Can Claude or ChatGPT connect to WordPress through MCP?'
    answer: 'Yes. Several WordPress MCP plugins document remote connections for Claude, ChatGPT, Cursor, and other compatible clients. Support and setup differ by client, transport, authentication method, and hosting environment, so verify the current guide for both the plugin and client before deployment.'
  - question: 'Is a WordPress MCP server safe to use on production?'
    answer: 'An MCP server creates a privileged application surface and should not be treated as safe merely because it supports OAuth or application passwords. Start on staging, use a dedicated low-privilege WordPress user, expose the smallest possible tool set, require confirmation for writes, keep backups, log calls, and test revocation before production use.'
  - question: 'Is Frontman a WordPress MCP server?'
    answer: 'Yes. Frontman offers hosted MCP access connecting ChatGPT to user-connected WordPress sites, alongside a separate embedded editor with a live preview. Hosted MCP requires an active subscription or eligible subscription trial. A trial with cancellation requested or recorded does not grant access. Free editor uses do not grant MCP access. Setup requires a Frontman account and WordPress administrator access to connect the site. Available tools depend on active plugins and permissions.'
author: 'Itay Adler'
articleSection: 'Comparison or Buyer Guide'
imageAlt: 'Best WordPress MCP Servers and Plugins in 2026 article cover.'
---

**Which MCP plugin should I install on WordPress?** For a site owner who wants an assistant to read posts or edit drafts, start with [Royal MCP](https://wordpress.org/plugins/royal-mcp/). It runs inside WordPress, so you don't need to operate a separate server. Connect with a dedicated user who can do only the work you need. In version 2.0.2, an API key acts as its bound WordPress account; our administrator's key could read an unpublished draft.

A **WordPress MCP server** gives an AI assistant tools it can call on your site. A **WordPress MCP plugin** is one way to provide that server: you install the plugin in WordPress, then connect your assistant to its endpoint. The distinction matters if you're building tools yourself or don't want the server to run on the site:

- **Running a WooCommerce store?** For product descriptions and SEO fields, start with Easy MCP AI. Its product editor can also change prices and stock. The [WooCommerce comparison below](#which-mcp-server-should-you-use-for-woocommerce) shows what the same credential can do and how to check it on a draft product.
- **Building tools for your own plugin?** Use the official [WordPress MCP Adapter](https://wordpress.org/plugins/mcp-adapter/) to expose your plugin's WordPress Abilities. The adapter doesn't supply the business logic for those tools. If you found [Automattic's older WordPress MCP repository](https://github.com/Automattic/wordpress-mcp), don't start a new integration there: it is archived and points developers to the Adapter.
- **Managing several sites from your machine?** [InstaWP MCP Server](https://github.com/InstaWP/mcp-wp) runs as a separate Node.js process. It connects to each site's REST API with a WordPress Application Password.
- **Want a hosted endpoint instead?** We host the MCP server for Frontman. You still need our plugin on the site and an active subscription or eligible trial. The [Frontman connection guide](/docs/wordpress/connect-agent/) walks through authorization and a first read before you edit anything.
- **Already hosting on InstaWP?** Built-in [InstaMCP](https://instawp.com/wordpress-mcp-server/) gives an assistant a hosted endpoint for that site without a separate Node.js process.

**Disclosure and evidence status:** We build [Frontman for WordPress](/), which offers hosted MCP and a separate live-preview editor. [Itay Adler](/authors/itay-adler/), this article's author, is a former Frontman co-founder with a full-stack engineering and WordPress product background. This article is not an affiliate roundup. We did not run a hands-on benchmark of every plugin. Competitor capabilities below are documented claims checked against official WordPress documentation, WordPress.org plugin pages, and public repositories on July 31, 2026. Tool counts, client support, versions, pricing, and authentication flows can change.

**Frontman capability update, November 11, 2026:** Frontman now offers hosted MCP for connecting ChatGPT to user-connected WordPress sites. This update covers Frontman only; the competitor source review and rankings remain as of July 31, 2026.

**Frontman access correction, November 15, 2026:** Hosted MCP also accepts eligible subscription trials. A trial with cancellation requested or recorded does not grant access. Free editor uses remain separate. This corrects the earlier paid-only statement, not the competitor rankings.

## What do I install, and where do I connect?

There is **no universal WordPress MCP server URL**. With Royal MCP, activate the plugin, enable the server, and copy the MCP URL from **Royal MCP → Connections → Connection settings** into your client. With the official Adapter, use the default server on *your site* (`/wp-json/mcp/mcp-adapter-default-server` with pretty permalinks). With Frontman, install the WordPress plugin and authorize the site first, then point your assistant at *Frontman's* `https://api.frontman.sh/mcp` endpoint. The URL identifies the server; it doesn't authorize access.

Here is what happened when we tried to read the same unpublished post on November 28, 2026. We used a disposable WordPress 7.1.5 site (PHP 8.5.12, SQLite, WooCommerce 11.3.1) and sent MCP requests directly over loopback HTTP. We did not use a signed-in assistant. Use HTTPS for remote connections.

| Connection | What the client discovered | Could it read the draft? What happened after revocation? |
| --- | --- | --- |
| Royal MCP 2.0.2, administrator-bound bearer key | `tools/list` returned 174 tools on this installation, including `wp_get_post`. | `wp_get_post` with `{"id":4}` returned the title “Evidence draft 314”, status `draft`, and stored text “Apricot sample.” After disabling that key, repeating the same read returned HTTP 401. |
| WordPress MCP Adapter 0.7.2, WordPress Application Password | Three tools: discover Abilities, inspect an Ability, execute an Ability. Discovery listed site, user, environment and WooCommerce Abilities, but none to read an ordinary draft post. | No draft read with this catalog. For this job, register a suitably permissioned Ability or install a plugin that provides one. After revoking the Application Password, repeating `tools/list` returned HTTP 401. |
| Frontman hosted MCP | **Not connected in this test.** The hosted service could not reach our loopback site. | On an authorized HTTPS staging site, first call `list_sites`, then read the intended site and draft. [The procedure below](#reproduce-a-staging-connection-with-frontman) includes a fresh read after revoking the WordPress credential. These are instructions, not observed results. |

To repeat the local checks, create a draft with a distinctive sentence and record its ID. Use `initialize` (we requested protocol `2025-06-18`), retain the returned `Mcp-Session-Id`, then send `tools/list`. With Royal, call `wp_get_post` with your ID. With the Adapter, call `mcp-adapter-discover-abilities` and check for an Ability that can perform that read. A successful connection or a long list of tools is not proof that your client can do the job.

## Best WordPress MCP servers and plugins at a glance

| Option                                                                                      | Best for                                                                     | Hosting model                                              | Authentication                                                                          | Main tradeoff                                                                          |
| ------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------- | ---------------------------------------------------------- | --------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------- |
| [Royal MCP](https://wordpress.org/plugins/royal-mcp/) | Focused, ready-to-use WordPress MCP access | Runs inside WordPress | OAuth or API key bound to a WordPress account | A key bound to an administrator is highly privileged |
| [WordPress MCP Adapter](https://github.com/WordPress/mcp-adapter)                           | Developers building custom Abilities and MCP servers                         | WordPress plugin or Composer package; HTTP and local STDIO | WordPress user permissions; application passwords or custom auth for remote HTTP        | Infrastructure, not a finished editing experience                                      |
| [Easy MCP AI](https://wordpress.org/plugins/easy-mcp-ai/)                                   | Content, SEO, analytics, and multi-plugin workflows                          | Runs inside WordPress                                      | OAuth or bearer token with per-token permissions                                        | Very large tool surface increases review and configuration work                        |
| [StifLi Flex MCP](https://wordpress.org/plugins/stifli-flex-mcp/)                           | Broad site operations with documented undo and tool profiles                 | Runs inside WordPress                                      | OAuth 2.1 or application-password fallback                                              | Wide feature surface; verify each advertised integration before relying on it          |
| [AI Engine](https://wordpress.org/plugins/ai-engine/)                                       | Sites already using a broad AI framework                                     | Runs inside WordPress                                      | OAuth with administrator-only access by default, or bearer token                        | Bearer token overrides the default administrator check; several tool groups are Pro    |
| [miniOrange Secure MCP Server](https://wordpress.org/plugins/miniorange-secure-mcp-server/) | Governance, role policies, approvals, and data controls                      | Runs inside WordPress                                      | Self-hosted OAuth 2.1 or API key                                                        | Very new plugin with limited public adoption evidence                                  |
| [InstaWP MCP Server](https://github.com/InstaWP/mcp-wp)                                     | Node.js workflows and managing several WordPress sites from one local server | Separate Node.js process using WordPress REST API          | WordPress application passwords                                                         | You operate another process and its credentials; not a normal WordPress plugin         |

**Looking for complementary agent tools?** [HOL Plugins](https://hol.org/plugins) catalogs MCP servers, skills, and apps for clients such as Claude Code, Codex, and Cursor, with install guidance and publisher and security signals. It is a broader AI-agent catalog, not a WordPress-specific plugin directory. Check each tool's WordPress compatibility and permissions before installing; catalog trust scores are not a safety guarantee.

There is no universal winner. Your decision turns on five things: the WordPress actions you need, how the server authenticates clients, whether writes require review, where the server runs, and how you recover from a bad tool call.

<aside id="wordpress-mcp-workflow-choice" class="my-8 border-l-2 border-violet-500 pl-5">
  <p>Need an external client to call WordPress tools? Continue with the MCP comparison below, or see <a href="/chatgpt/">Frontman for ChatGPT</a>.</p>
  <p>Frontman also has a separate embedded editor for supported visual edits. Writes can affect published content immediately; live preview is not a universal approval gate, and there is no universal undo. Start on staging and keep backups.</p>
  <p><a href="/blog/best-wordpress-ai-plugins-2026/#frontman-workflow-demo" data-ga-event="wordpress_article_cta_clicked" data-ga-category="engagement" data-ga-label="wordpress_mcp_visual_demo" data-ga-placement="quick_answer" data-ga-destination="wordpress_demo" data-ga-task-family="update">Watch the Frontman embedded editor workflow</a></p>
</aside>

If you cannot explain who approves a write and how you recover it, the server is not ready for production.

## Which MCP server should you use for WooCommerce?

For a store editor who needs to fix a product description and its Yoast or Rank Math fields, **Easy MCP AI is the free plugin I'd shortlist first**. For a store manager who only needs last week's sales, I'd use the same plugin differently: grant access to the sales report and leave product and order writes disabled. Someone who needs to issue refunds has a different requirement again.

| Store task | What the published tools support | Where I'd draw the line |
| --- | --- | --- |
| Rewrite catalog copy and SEO fields | [Easy MCP AI](https://wordpress.org/plugins/easy-mcp-ai/) documents WooCommerce product updates and Yoast and Rank Math edits in its free plugin. | Its `wp_wc_update_product` tool takes a description, but also accepts `regular_price` and `stock_quantity`. Granting the tool is not a description-only permission. |
| Read sales or reconcile a refund | Easy MCP AI includes sales reports. Its `wp_wc_list_order_refunds` tool reads refunds already issued for a given order and requires the `manage_woocommerce` capability. | A client that can list refunds hasn't demonstrated it can issue one. For sales totals, don't grant access to individual orders or refund details unless the report requires them. |
| Add store management to an existing AI Engine installation | [AI Engine](https://wordpress.org/plugins/ai-engine/) includes an MCP server for free, but lists its WooCommerce management tools under **Pro**. | If you only need catalog edits, compare the paid tool group with Easy MCP AI's free product tools before buying. Don't infer WooCommerce access from a successful connection to the free server. |

**What we checked:** On November 28, 2026, we compared the WordPress.org listings for Easy MCP AI 2.5.2 and AI Engine 3.9.7. In the [Easy MCP AI 2.5.2 release](https://downloads.wordpress.org/plugin/easy-mcp-ai.2.5.2.zip), `includes/tools/woocommerce/class-update-product.php` declares the editable fields and the `edit_products` capability; `class-list-order-refunds.php` in the same directory declares the refund read. This was a source review, not a live transaction test or a new ranking of all seven plugins.

**Observed WooCommerce edit:** On the same disposable site, we gave Easy MCP AI a token scoped to `wp_wc_get_product` and `wp_wc_update_product`. The first `tools/list` showed neither product tool; the update returned `Unknown tool`. After enabling the WooCommerce tool group and those two tools in the plugin, both appeared. We sent `wp_wc_update_product` with exactly `{"id":11,"description":"Cotton tote with two handles."}`. We then reloaded product 11 through WooCommerce in a separate process rather than trusting the MCP reply:

| Stored field | Before | After |
| --- | --- | --- |
| Description | Cotton tote. | Cotton tote with two handles. |
| Regular price | 29.99 | 29.99 |
| Stock quantity | 7 | 7 |
| Status | draft | draft |

Price and stock stayed unchanged **because we omitted them**, not because the tool forbids editing them. We didn't test an order, issue a refund, or verify a payment reversal. AI Engine's Pro coverage above is documentation-reviewed, not hands-on.

**A staging check for catalog editors:** Pick one unpublished simple product and record its ID, description, regular price, stock quantity, and status in WooCommerce. Use a staging backup. Ask the assistant to change one sentence in the description. Before approving the call, check that it sends only the product ID and the new description. An empty `images` list, for example, means “remove the images” in Easy MCP AI, not “leave them alone.” Reopen the product in WooCommerce: the sentence should change, and the price, stock, images, and draft status should not. If your staff must be *unable* to change prices, reviewing a prompt isn't enough; choose an integration that enforces that restriction before granting write access.

For Frontman's hosted route, the [WooCommerce product walkthrough](/docs/wordpress/woocommerce-products/) gives the corresponding read, update, and verification calls. Neither a successful draft edit nor a plugin's undo button establishes that a payment, refund, or notification can be reversed.

## How we evaluated these WordPress MCP options

We reviewed each product's official WordPress.org listing, public repository, documentation, and changelog on July 31, 2026. We did not install every option or run standardized security, reliability, latency, or task-completion tests.

Authorization and permission narrowing carried the most weight because an over-privileged credential can turn one bad tool call into a site-wide incident.

| Criterion                              | Weight | Why it matters                                                            |
| -------------------------------------- | -----: | ------------------------------------------------------------------------- |
| Authorization and permission narrowing |    25% | Limits damage from compromised credentials or incorrect tool calls       |
| Write safeguards                       |    20% | Reduces accidental production changes                                    |
| Recovery                               |    15% | Determines whether failed changes can be inspected and reversed          |
| Task coverage                          |    15% | Confirms support for the WordPress surfaces your workflow needs           |
| Deployment burden                      |    10% | Affects setup, maintenance, and credential handling                       |
| Evidence quality                       |    15% | Separates public code and changelogs from unsupported promotional claims |

The July rankings reflect documented fit, not numerical security or reliability scores. The November checks report observed results for Royal MCP, the WordPress MCP Adapter and Easy MCP AI only. StifLi, AI Engine, miniOrange and InstaWP were documentation-reviewed, not run on this site.

## Setup, price, and requirements

These are source-checked entry requirements, not estimates of total operating cost. Model usage, hosting, implementation, support, and commercial add-ons can add cost.

| Option                       | Published entry cost                                                                      | Minimum documented environment            | Setup shape                                                                     |
| ---------------------------- | ----------------------------------------------------------------------------------------- | ----------------------------------------- | ------------------------------------------------------------------------------- |
| Royal MCP                    | Free GPL plugin; no Pro version documented                                                | WordPress 5.8+, PHP 7.4+                  | Install plugin, choose OAuth or copy an API key, then configure client          |
| WordPress MCP Adapter        | Free GPL package                                                                          | WordPress 6.9+, PHP 7.4+                  | Install release plugin or Composer package; configure HTTP or WP-CLI STDIO      |
| Easy MCP AI                  | Free WordPress.org plugin; no paid tier documented                                        | WordPress 6.0+, PHP 7.4+                  | Install plugin, use OAuth consent or create scoped bearer token                 |
| StifLi Flex MCP              | Free WordPress.org plugin; commercial status not assessed                                 | WordPress 5.9+, PHP 7.4+                  | Install plugin, choose modules and tool profile, then connect through OAuth     |
| AI Engine                    | Free plugin with Pro tool groups                                                          | WordPress 6.0+, PHP 8.1+                  | Install broad AI framework, enable MCP, choose tools and authentication         |
| miniOrange Secure MCP Server | Free WordPress.org plugin; no paid tier documented                                         | WordPress 6.9+, PHP 7.4+                  | Install plugin, define identities and policies, then authorize client           |
| InstaWP MCP Server           | Public Node.js repository; infrastructure cost is yours                                   | Node.js 18+ and WordPress REST API access | Run separate process, configure one or more site URLs and application passwords |

### Reproduce a staging connection with Frontman

**Documented procedure, not a hands-on result:** The steps below use Frontman's [installation guide](/docs/integrations/wordpress/#installation), [connection guide](/docs/wordpress/connect-agent/), and [post-reading reference](/docs/wordpress/posts-and-pages/#inspect-before-you-create). We did not execute this staging procedure for this article. The expected results are acceptance criteria, not observed outputs or evidence for the competitor rankings.

This example covers hosted MCP, not the embedded editor. Installation and authorization change the staging configuration. Only the assistant requests below are read-only. A read-only prompt does not restrict the credential: Frontman requires administrator access and can expose write tools.

#### Prepare and connect

1. Use an HTTPS staging installation with a backup and non-sensitive sample content. Keep production credentials and customer data out of this exercise.
2. Check the prerequisites: WordPress 6.0+, PHP 7.4+, and an administrator who can create Application Passwords. Hosted MCP requires an active Frontman subscription or eligible subscription trial. A trial with cancellation requested or recorded does not grant access. Free editor uses do not grant MCP access.
3. In wp-admin, open **Plugins → Add New Plugin**. Search for **Frontman - AI Website Editor** ([official plugin listing](https://wordpress.org/plugins/frontman-agentic-ai-editor/)). Select **Install Now**, then **Activate Plugin**. Expected: Frontman appears in the admin menu.
4. Open **Frontman** and [connect your site](/docs/wordpress/connect-agent/#1-connect-your-wordpress-site). Check that the [connection setup page](https://api.frontman.sh/wordpress/connect) lists it under the expected account.
5. Connect your assistant using the [ChatGPT guide](/docs/wordpress/chatgpt/) or a compatible client's custom remote MCP connection. Use `https://api.frontman.sh/mcp`, Streamable HTTP, and browser-based OAuth with the same Frontman account. No separate model API key is needed for hosted MCP. Never paste a WordPress password into an MCP bearer-token field.

#### Verify discovery and one content read

In wp-admin, choose an existing, non-sensitive draft page. Record its ID, title, status, and a distinctive sentence without saving changes. If no suitable draft exists, prepare a sample manually before this read-only phase.

Send these requests separately, replacing the example URL and `PAGE_ID` with your staging values:

> List my connected WordPress sites using list_sites. Do not change anything.

**Expected:** the intended connection appears with an ID and hostname label. This is a saved connection, not proof that its WordPress credential still works.

> Read site information for https://staging.example using the returned connection ID as site_id. Do not change anything.

**Expected:** site information identifies the intended installation. If hostname labels repeat, inspect the candidate sites before proceeding. Stop if the installation is wrong or ambiguous.

> On that staging site, use wp_read_post to read PAGE_ID, passing the selected site_id. Return its title, status, and stored content. Do not call any write tools.

**Expected:** the ID, title, draft status, and distinctive sentence match wp-admin. Stored content can include block markup rather than rendered HTML. Inspect the client's tool-call details where available, rather than accepting only the assistant's summary. Reopen the draft without saving and check that those values remain unchanged.

If discovery is empty, check that both connections use the same Frontman account. If a read fails, stop and use the [connection troubleshooting guide](/docs/wordpress/troubleshooting/). Do not weaken security controls or try a write to diagnose read access.

#### End the exercise

Follow the [revocation procedure](/docs/wordpress/permissions/#revoke-the-wordpress-credential) to revoke **Frontman MCP** in the authorizing WordPress user's **Profile → Application Passwords**. Then request a fresh read of the same page. Expected: the old credential can no longer authenticate that site request. `list_sites` can still show the saved connection, so discovery alone is not a revocation check. **Disable MCP** and assistant disconnection do not revoke the WordPress Application Password.

For your own reproducibility record, note the date, WordPress/PHP/plugin versions, assistant version, requested tools, and actual pass/fail results. Exclude passwords, tokens, cookies, and private content. Passing this procedure establishes discovery and a content read for that environment—not write safety, rollback, visual-preview access, or compatibility with every plugin.

## What a WordPress MCP server actually does

The [Model Context Protocol](https://modelcontextprotocol.io/docs/getting-started/intro) gives an AI client a standard way to discover and call tools and read resources. In WordPress, an MCP tool might retrieve a post, create a draft, update product stock, read an SEO field, or invoke a custom plugin action.

WordPress 6.9 added the [Abilities API](https://developer.wordpress.org/apis/abilities-api/), a registry for typed, discoverable units of functionality. An Ability defines input and output schemas and an execution callback, and it can define a permission callback. The official MCP Adapter's default server exposes eligible public Abilities through discovery, information, and execution tools. Developers can create custom servers that expose selected Abilities directly as MCP tools, resources, or prompts.

That distinction matters:

- The **Abilities API** describes what WordPress or a plugin can do.
- An **MCP adapter or server** exposes selected functionality to compatible AI clients.
- The **AI client** decides when to call a tool.
- WordPress authentication, transport permissions, and any Ability permission callback determine whether the call may execute.
- Your operating process decides whether a human reviews the change before it reaches production.

MCP is plumbing. Useful plumbing, but still plumbing. It does not automatically give an agent accurate Elementor context, safe WooCommerce mutations, visual verification, useful approvals, or reliable rollback.

## 1. Royal MCP: recommended starting point for a focused plugin

[Royal MCP](https://wordpress.org/plugins/royal-mcp/) is our recommended starting point because it covers the connector controls we weighted most heavily. Its WordPress.org page documents authentication on every session, OAuth support, API-key access, per-IP rate limiting, activity logging, sensitive-data redaction, and Streamable HTTP transport.

**November 28 correction:** We previously described all API keys as administrator credentials. In [Royal MCP 2.0.2](https://wordpress.org/plugins/royal-mcp/#developers), the key acts as its bound account. Our test key was created by an administrator; do not assume a key issued to another user has the same access. Check the bound account before connecting a client.

Its tool surface covers normal WordPress content and site operations. Conditional integrations add WooCommerce, Elementor, Advanced Custom Fields, and several Royal Plugins products. Current Elementor tools cover page cloning, text and image replacement, compact page outlines, templates, individual widget settings, and adding registered widgets or containers. That is more capable than the earlier clone-only workflow, but it is not equivalent to safely generating an arbitrary complete Elementor page from unconstrained JSON.

Royal makes sense when you want a self-hosted plugin, a remote MCP endpoint, and practical integrations without installing an all-purpose AI suite. Pass if you require mandatory human approval for every high-risk operation or rollback across all mutations. Revisions and activity logs are not universal transactional rollback.

Royal MCP also has the strongest public adoption signal among the focused plugins checked here: its WordPress.org page reported more than 9,000 active installations on July 31, 2026. Install count is not a security audit, but it is more operational evidence than a newly listed plugin with no reviews.

## 2. WordPress MCP Adapter: best official foundation for developers

The [WordPress MCP Adapter](https://github.com/WordPress/mcp-adapter) is the official WordPress package for bridging the Abilities API to MCP. Its default server provides discovery and execution tools for eligible public Abilities. Custom servers can map selected Abilities directly to tools, resources, or prompts. It supports HTTP, STDIO through WP-CLI, custom transports, permission controls, error handlers, and observability handlers.

Use it when you own plugin code and want precise control over the functions exposed to agents. You can register an Ability with typed schemas and a `permission_callback`, then expose it through the default server or a custom server. Local development can use STDIO through WP-CLI. Remote clients can use HTTP, with the official documentation showing a local `@automattic/mcp-wordpress-remote` proxy and WordPress application passwords.

The Adapter is a strong fit for custom development because each capability contract and permission callback can live beside the WordPress code that owns the operation. Purpose-built Abilities can expose narrower schemas and clearer semantics than generic REST-route access.

Choose it when you are building a plugin, exposing a custom business operation, or need control over transports and observability. It is not a no-code site-management product. The useful domain Abilities still need to exist.

## 3. Easy MCP AI: best for SEO, content, and analytics workflows

[Easy MCP AI](https://wordpress.org/plugins/easy-mcp-ai/) documents a large free tool surface spanning WordPress content, WooCommerce, ACF, events, BuddyPress, six SEO plugins, Google Analytics 4, Google Search Console, and optional third-party SEO data providers.

Its practical differentiator is the combination of publishing operations and measurement data. The documented tools appear capable of reading Search Console queries, updating supported SEO metadata, revising a post, and recording change history without a separate server for each system. We did not verify that sequence. Test those operations together because scopes, plugin compatibility, and write behavior can differ between tools.

The plugin documents OAuth with per-scope consent, bearer tokens, per-token permissions, WordPress capability checks, configurable rate limits, IP allowlisting, an audit trail, before/after change history, and a force-draft setting. Those controls fit editorial workflows better than one unrestricted administrator credential.

Easy MCP AI makes the most sense for a team that wants publishing, SEO, analytics, WooCommerce, and plugin integrations in one workflow. Its large catalog is a liability when you need only basic post editing. Every enabled tool adds configuration, governance, and testing work.

## 4. StifLi Flex MCP: best when rollback is a selection requirement

[StifLi Flex MCP](https://wordpress.org/plugins/stifli-flex-mcp/) documents OAuth 2.1, application-password fallback, tool profiles, WordPress capability checks, confirmations in its built-in agent, more than 100 built-in MCP tools, WordPress Abilities discovery, and integrations for WooCommerce, Elementor, SEO, forms, and code-snippet plugins.

Its clearest differentiator is change tracking. StifLi's [plugin changelog](https://wordpress.org/plugins/stifli-flex-mcp/#developers) documents before-and-after snapshots, one-click undo and redo, and session rollback across more than 60 mutating tools. That is stronger recovery evidence than a generic audit log, but it does not establish universal rollback coverage. Plugin-specific side effects, external API calls, emails, order events, and cache mutations may not be reversible.

Tool profiles are also useful. A read-only WordPress profile or WooCommerce read-only profile is safer than exposing complete site management by default. Profiles reduce accidental breadth, but they do not remove prompt-injection risk or bad decisions inside allowed tools.

StifLi belongs on the shortlist when broad WordPress and WooCommerce operations matter and documented rollback is a hard requirement. It is a poor fit when you want the smallest possible tool surface or need independent proof for every advertised integration. Test rollback on staging before treating it as a production control.

## 5. AI Engine: best when you also need a broad AI framework

[AI Engine](https://wordpress.org/plugins/ai-engine/) is much broader than an MCP connector. It includes chatbots, a WordPress admin workspace, content and media generation, forms, embeddings, model-provider connections, function calling, and developer APIs. MCP belongs inside that larger system.

That breadth makes AI Engine a sensible choice when the site already uses it or needs both visitor-facing AI and external agent access. Its [MCP documentation](https://ai.thehiddendocs.com/mcp/) describes OAuth and bearer-token connections, connected-app revocation, MCP logs, and free WordPress and media tools. Plugin, theme, database, Polylang, and WooCommerce tool groups are Pro. External MCP access is administrator-only by default, while a configured bearer token overrides that default check. Workspace separately requires approval before site-changing actions; do not treat that Workspace approval as a gate for external MCP clients.

AI Engine has a substantially larger installed base than the focused MCP plugins, but installation count does not establish security or correctness. Its [July 2026 plugin changelog](https://wordpress.org/plugins/ai-engine/#developers) lists MCP permission and security fixes, showing that consequential authorization defects existed in recent releases. Review the exact changelog entries, test upgrades on staging, and verify required tools with a non-administrator account before production use.

Choose AI Engine when MCP is one requirement among chatbots, content generation, knowledge bases, forms, and model-provider workflows. Installing the full framework for one endpoint adds configuration and attack surface. Before using bearer authentication, verify which WordPress identity and capabilities the token receives, and check which required tools need Pro.

## 6. miniOrange Secure MCP Server: governance-focused, but early

[miniOrange Secure MCP Server](https://wordpress.org/plugins/miniorange-secure-mcp-server/) presents the broadest vendor-documented governance feature set in this comparison. Its listing claims self-hosted OAuth 2.1, role-based non-human identities, per-tool controls, human approval workflows, data-loss-prevention rules, prompt-injection detection, anomaly detection, quotas, audit logs, and WordPress Abilities support. We did not independently validate those controls.

That feature set maps well to enterprise requirements. It also demands skepticism. On July 31, 2026, WordPress.org reported only 40-plus active installations and no reviews. The plugin is new, and the broadest security and governance claims come from its vendor. We found documentation, not independent validation.

miniOrange is worth a controlled proof of concept when policy enforcement, approval, identity, and audit requirements matter more than public maturity. Before that test, ask how policy failures behave, what gets logged, how audit data is retained or exported, and whether future releases will change feature or pricing boundaries.

## 7. InstaWP MCP Server: best separate Node.js option for multiple sites

The [InstaWP MCP Server](https://github.com/InstaWP/mcp-wp) is different from the PHP plugins above. It runs as a Node.js process and calls one or more WordPress sites through the REST API using application passwords. Its repository documents unified content and taxonomy tools, media, users, comments, plugins, smart URL resolution, and configuration for up to ten sites.

This architecture is useful when an agency wants one local MCP process to target several WordPress installations. It also keeps MCP runtime code outside each site. The cost is another process, another dependency chain, and a credential set for every target site.

The repository documents important limitations instead of hiding them. WordPress silently rejects unregistered post-meta keys through the REST API, so Yoast, Rank Math, and AIOSEO writes do not automatically work. The optional SQL tool requires a custom endpoint and administrator capability. Those boundaries make the recommendation easier to trust.

The standalone InstaWP server fits developers who prefer Node.js, need a local Claude Desktop workflow, or manage several sites through one process. It does not fit teams that want a dashboard-installed plugin, OAuth consent, or deep builder behavior without additional WordPress code.

**Hosted options, documentation checked December 13, 2026:** [InstaMCP](https://instawp.com/wordpress-mcp-server/) is built into InstaWP hosting. Enable it from Site Details to connect an assistant to one InstaWP-hosted WordPress site without running the standalone Node.js server. The separate [InstaWP Account MCP](https://docs.instawp.com/account/account-mcp-sites) handles hosting operations across sites in a team. We reviewed the vendor documentation for these hosted options; we did not test them for this comparison.

## Security matters more than tool count

A WordPress MCP server can turn one model decision into a content update, user change, plugin action, order mutation, or settings write. Authentication is necessary. It is not sufficient.

The [MCP security guidance](https://modelcontextprotocol.io/specification/2025-11-25/basic/security_best_practices) recommends least-privilege scopes, per-client consent, exact redirect validation, secure sessions, auditability, HTTPS for production authorization, and protection against token passthrough and server-side request forgery. WordPress adds its own permission layer through users, roles, capabilities, transport permissions, and any permission callback registered for an Ability.

Before connecting Claude, ChatGPT, Cursor, Gemini, or another client to a real site:

1. Create a dedicated WordPress user, preferably with a custom role containing only the required capabilities. Editor, Shop Manager, and Administrator are broad bundles, not least-privilege profiles.
2. Start with read-only tools and drafts. Disable permanent deletion, user and role administration, plugin or theme changes, arbitrary options, code execution, SQL, refunds, order mutations, and credential-bearing diagnostics unless the workflow requires them.
3. Use HTTPS. If the connection uses a WordPress [Application Password](https://developer.wordpress.org/rest-api/using-the-rest-api/authentication/#basic-authentication-with-application-passwords), remember that calls act with the bound user's capabilities.
4. For OAuth, verify PKCE with S256, exact redirect-URI matching, single-use authorization codes, short-lived access tokens, refresh-token rotation or reuse detection, token audience validation, and explicit per-client consent. Dynamic Client Registration is not a security control by itself.
5. Require confirmation for consequential writes where the client and plugin support it.
6. Verify logs record identity, client or token identifier, granted scope, tool, target object, result, and denial reason without leaking secrets or personal data. Check retention, administrator access controls, export, and tamper resistance.
7. Confirm that every MCP request revalidates authorization and that a session ID never acts as authentication.
8. Test token revocation, refresh-token reuse, expired credentials, authorization-code replay, redirect-URI mismatch, underprivileged object access, and firewall behavior. Verify `Cache-Control: no-store` on discovery, authorization, token, and authenticated MCP responses.
9. Keep WordPress revisions, WooCommerce operational safeguards, and independent backups. A plugin's change log is not a backup.
10. Run destructive workflow tests on staging with representative plugins and data.

Avoid any setup that treats "OAuth supported" or "application password used" as the end of the security review. An authenticated agent can still be over-privileged, tricked, wrong, or connected to the wrong site.

Treat posts, comments, form submissions, product descriptions, fetched URLs, plugin metadata, and tool results as untrusted input. Authentication and scopes limit the blast radius of indirect prompt injection; they do not prevent it.

## Elementor, Gutenberg, and WooCommerce need explicit coverage

Generic post CRUD does not equal page-builder support.

Gutenberg content can contain nested blocks, block attributes, reusable patterns, templates, and global styles. Elementor stores structured page data outside a simple rendered post body. WooCommerce adds products, variations, inventory, customers, orders, refunds, taxes, shipping, coupons, and side effects that do not behave like blog posts.

Before adoption, run one representative staging test for every WordPress surface you intend to expose:

1. Retrieve an existing object and confirm that the tool returns native structure, not only rendered HTML.
2. Make a draft-only change to nested Gutenberg blocks, Elementor data, or a WooCommerce object.
3. Reload the object and inspect the saved value instead of trusting the tool response.
4. Review the public page for serialization, layout, metadata, and cache regressions.
5. Attempt the same write with an underprivileged user and confirm that WordPress rejects it.
6. Trigger the documented undo or rollback path, then inspect related emails, webhooks, stock, caches, and external systems.

Royal MCP and StifLi document dedicated Elementor operations. Easy MCP AI documents Gutenberg, templates, global styles, and broad WooCommerce tools. AI Engine documents Gutenberg tools in its free Core WordPress group, while WooCommerce management is listed among its Pro MCP tools. The official Adapter supports whatever carefully designed Abilities you or another plugin registers. None of those facts proves compatibility with your exact stack.

## Frontman: hosted MCP and a separate visual editor

[Frontman for ChatGPT](/chatgpt/) connects ChatGPT through hosted MCP to WordPress sites a user has connected. Hosted MCP requires an active subscription or eligible subscription trial and a connected site. A trial with cancellation requested or recorded does not grant access. Setup requires a Frontman account and WordPress administrator access. Free editor uses do not grant MCP access. ChatGPT provides the model for this route, so no additional model API key is needed. Tool availability depends on active plugins and permissions.

Frontman's separate embedded editor lets administrators request supported changes beside a live preview, without an external MCP client. It sends relevant site content through its hosted agent service and a separately configured model provider. For either workflow, writes can affect published content immediately. Preview is not a universal approval gate, and there is no universal undo. Start on staging and keep backups.

Before authorizing the hosted route, review [MCP permissions and credential revocation](/docs/wordpress/permissions/#wordpress-permissions). Disabling MCP does not revoke the WordPress Application Password.

For the broader category decision, read [AI Agent Plugins for WordPress Compared](/blog/ai-agent-wordpress-plugin-comparison/). For current capabilities and data-flow boundaries, read [Install and Use Frontman for WordPress](/docs/integrations/wordpress/).

To authorize your site and make a first read-only request, use [Connect Your AI Agent to WordPress](/docs/wordpress/connect-agent/).

After setup, start with a [draft post or targeted page edit](/docs/wordpress/posts-and-pages/) or a [bounded WooCommerce product update](/docs/wordpress/woocommerce-products/).
For more than one installation, use the [site-selection procedure](/docs/wordpress/multiple-sites/) before any write.

## Which WordPress MCP server should you choose?

Match your primary constraint to one starting point:

| If you need to...                                                                      | Start with...                                                                               |
| -------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| Install a focused MCP connector with practical WordPress integrations                  | [Royal MCP](https://wordpress.org/plugins/royal-mcp/)                                       |
| Build custom tools from WordPress Abilities                                            | [WordPress MCP Adapter](https://github.com/WordPress/mcp-adapter)                           |
| Combine content changes with SEO, Analytics, and Search Console data                   | [Easy MCP AI](https://wordpress.org/plugins/easy-mcp-ai/)                                   |
| Make documented rollback and tool profiles central to evaluation                       | [StifLi Flex MCP](https://wordpress.org/plugins/stifli-flex-mcp/)                           |
| Add MCP to an existing chatbot and WordPress AI framework                              | [AI Engine](https://wordpress.org/plugins/ai-engine/)                                       |
| Evaluate policy approval and enterprise governance controls                            | [miniOrange Secure MCP Server](https://wordpress.org/plugins/miniorange-secure-mcp-server/) |
| Operate several sites from a separate Node.js MCP process                              | [InstaWP MCP Server](https://github.com/InstaWP/mcp-wp)                                     |
| Edit supported WordPress surfaces beside a live preview without an external MCP client | [Frontman for WordPress](/)                                                       |

Choose one candidate and test it on staging:

1. Connect with a dedicated low-privilege user.
2. Read an existing object.
3. Propose and approve a draft-only change.
4. Write, reload, and visually verify it.
5. Inspect the audit record.
6. Revoke access and test recovery.

Reject the candidate if an underprivileged write succeeds, a revoked token remains usable, logs omit the actor or target, rollback misses required side effects, or saved WordPress data differs from the tool response. Repeat the complete sequence after every major plugin or WordPress upgrade.

Need the workflow to start in ChatGPT? See [Frontman for ChatGPT](/chatgpt/), or follow your selected server's official setup guide. For other clients, verify the server's current client support and setup.

Need WordPress editing beside a live preview without an external MCP client? Install [Frontman - AI Website Editor](https://wordpress.org/plugins/frontman-agentic-ai-editor/) on staging, then review its [current integration boundaries](/docs/integrations/wordpress/) before you connect a production site. Preview does not approve every write, and changes can reach published content immediately.
