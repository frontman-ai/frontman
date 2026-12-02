# FrontmanServer

To start your Phoenix server:

* Run `mix setup` to install and setup dependencies
* Start Phoenix endpoint with `mix phx.server` or inside IEx with `iex -S mix phx.server`

Now you can visit [`frontman.local:4000`](https://frontman.local:4000) from your browser.

## Hosted MCP access

Enable Magic Auth, Google OAuth, GitHub OAuth, and new signups in the WorkOS
environment used by the server. Email uses WorkOS-issued codes. Google and
GitHub use the registered `/auth/callback`; neither requires entering an email
on Frontman's login form.

To check first-time signup on staging, start a new assistant connection for
each method. Use an address that has no WorkOS or Frontman account (for social
login, use an existing Google or GitHub account that has never used the app).
Submit the email code or authorize the provider. The browser should return to
**Connect your WordPress site** for the pending request, not ask for a separate
Frontman registration. Local tests do not verify provider consent or inbox delivery.

Hosted MCP tool listing and calls require a current subscription with status
`active` or an eligible `trialing` subscription. Canceled trials and free agent turns do not grant MCP access.
Scheduled cancellation does not remove access while the status remains active.

## Local Stripe webhooks

Stripe cannot call `localhost` directly. Use the Stripe CLI listener to create a temporary tunnel and forward events to Phoenix.

Install repo tools from the monorepo root:

```bash
make install
```

Log in to Stripe once:

```bash
mise exec -- stripe login
```

Start webhook forwarding:

```bash
make stripe-webhooks
```

The listener forwards to Phoenix at `https://localhost:4000/api/stripe/webhook`, passes `--skip-verify` for the local HTTPS certificate, captures the CLI signing secret, masks it in logs, and writes it to `envs/.dev.stripe-webhook.env` as `STRIPE_WEBHOOK_SECRET`. `config/runtime.exs` loads that into `Application.fetch_env!(:frontman_server, :stripe)[:webhook_secret]` at Phoenix boot. Use a test-mode API key like `sk_test_...` for `STRIPE_SECRET_KEY`.

Forwarded events:

```text
checkout.session.completed
customer.subscription.created
customer.subscription.updated
customer.subscription.deleted
customer.subscription.paused
customer.subscription.resumed
```

`make dev` starts this listener in mprocs as `stripe-webhooks`; the server waits for the generated `STRIPE_WEBHOOK_SECRET` before booting. Keep Stripe CLI login completed, or provide a test `STRIPE_SECRET_KEY` so the script can pass it to Stripe CLI as `STRIPE_API_KEY`.

Ready to run in production? Please [check our deployment guides](https://hexdocs.pm/phoenix/deployment.html).

## Official skills

Data migrations install official skills. The `design_polish` migration preserves an existing row with the same name.
Future skill additions or content changes need a new migration with the data inline; do not read mutable files from migrations.
Rollback deletes only the migration's fixed UUID, leaving pre-existing same-name rows with different IDs untouched.
Deployments do not run seed scripts or overwrite catalog content on every release.

## Architecture docs

* Boundary contract policy: [`BOUNDARY_CONTRACT_POLICY.md`](./BOUNDARY_CONTRACT_POLICY.md)

## Interactive tool waits

`Interactive` MCP tools have no execution deadline. The parked executor retains conversation history in memory and remains cancellable through the existing runtime.
`Synchronous` tools keep finite deadlines. Transport, provider, and control-plane timeouts remain unchanged.

Each dispatched call stores its execution mode. Supported shutdown preserves dispatched interactive calls and records interruption results for other unresolved declarations.
This includes declared serial tools that did not run. Recovery still requires a connected browser for browser tools.
Historical `AgentPaused` records remain terminal.

Execution admission, retries, cancellation, and reconnect decisions retain their existing APIs.
Cancellation without a live worker and concurrent continuation admission remain unresolved.
Reconnect still redispatches unresolved synchronous calls. Abrupt process loss can therefore repeat external writes.
The client still supports one pending question form.

## Private execution tests

Async `ExecutionCase` and `ChannelCase` tests start a private Swarm runtime per test.
The SQL owner remains alive until the test supervisor stops the runtime.
Channel tests start channels after the runtime, so the supervisor stops channels first.
The runtime initializer grants SQL access and sets the caller chain for existing test expectations.
The production runtime remains the default. Only trusted server code can select another runtime.

`GlobalStateTest` stays serial because its tests change application configuration or restart the application.
`PromptCacheTest` stays serial and uses the shared runtime.
An abrupt process exit during an active SQL query can invalidate that connection.

## Restart test isolation

`make test` and `make test-coverage` exclude the `application_restart` tag.
These ordinary suites do not stop the application.
CI runs the real restart scenario separately:

```bash
mise exec -- make -C apps/frontman_server test-application-restart
```

The target requires PostgreSQL at the test address in `config/test.exs`.
It uses existing Mix commands to create and migrate a generated `_restart_` test database.
It clears inherited partition identifiers and replaces inherited database suffixes.
The `mix test` invocation starts a fresh BEAM and runs only the restart tag with seed zero.
An EXIT trap drops only the generated database.
A test failure retains its exit status even if cleanup fails.
Cleanup failure also fails an otherwise successful run.
Execution uses the existing ExUnit and CI job timeouts.

PaperTiger reserves an available test port.
After startup, the test helper points the Stripe client at that instance.
The initial Stripe URL uses loopback port zero to prevent requests before initialization.
The application restart does not stop PaperTiger, so its URL remains valid.

## Learn more

* Official website: https://www.phoenixframework.org/
* Guides: https://hexdocs.pm/phoenix/overview.html
* Docs: https://hexdocs.pm/phoenix
* Forum: https://elixirforum.com/c/phoenix-forum
* Source: https://github.com/phoenixframework/phoenix
