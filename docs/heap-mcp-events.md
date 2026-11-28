# MCP events in Heap

The server uses the Frontman user ID as the Heap identity. `HEAP_APP_ID` enables best-effort delivery through a dedicated task supervisor.
The client build uses `VITE_HEAP_APP_ID`. Production deployment reads this value from the repository secret `HEAP_APP_ID`.

## Event meanings

| Event | Meaning | Properties |
| --- | --- | --- |
| `mcp_handoff` | A server checkpoint decision or authorization continuation outcome | `stage`, `outcome`, `reason`, `client`, `setup_step`, `blocker`, `checkout_returned`, `onboarding_attempt_id` |
| `mcp_tool_call_completed` | An authenticated tool handler returned success or failure | `client`, `tool_category`, `outcome` |

`setup_step` is `site`, `access`, or `return_to_assistant`. The page and continuation handler use the same decision.
`blocker` is `site_required`, `site_selection_required`, `subscription_required`, `subscription_inactive`, or `none`.
Missing or invalid site selections produce blocked completion events. Automatic status polls produce no events.

Each handoff receives a random `onboarding_attempt_id`. Login, site selection, and checkout return preserve the existing handoff.
Invalid requests have no trusted attempt attribution. Checkout return is context, not proof of payment.
A `redirected` outcome means that Frontman issued the WorkOS continuation redirect, not that the assistant connected.

Initialization-only visibility is deferred. Neither `initialize` nor `server/discover` emits a Heap event.
Tool discovery through `tools/list` produces no tool-call event. `list_sites` calls use category `discovery`.
Other completed tool responses use category `wordpress`. Requests rejected before tool completion use category `unknown`.
Protocol errors and tool responses with `isError` produce outcome `failure`.

## Attribution and activation

Only known ChatGPT and Claude metadata URLs from validated token client IDs select an assistant label.

Other IDs remain `unknown`, including opaque registrations with self-declared assistant names. Hosted handoff events also remain `unknown`.
Downstream events do not claim a link to a handoff attempt. There is no reliable WorkOS join between these stages.

Activation is the first `mcp_tool_call_completed` with `tool_category=wordpress` and `outcome=success` for a user.
Payloads exclude tool names, arguments, results, tokens, credentials, and private site URLs.

## Delivery limits

The dedicated `Task.Supervisor` permits eight concurrent delivery tasks per server.
Each event starts an unlinked supervised task. The request does not await HTTP delivery or write analytics to the database.
Each task makes one `Req.post` request with a two-second connect timeout and a five-second receive timeout.
Redirects and retries are disabled. There is no delivery queue.
Full or unavailable supervisors drop events. HTTP failures also drop events.
Server restarts can lose active events. Delivery failures produce a fixed warning without event contents.

Application paths emit `[:frontman_server, :mcp, :handoff]` and `[:frontman_server, :mcp, :tool_call, :stop]`.
Heap subscribes to these domain events and starts bounded delivery tasks. Application handlers do not call Heap directly.
Telemetry handlers run synchronously, but the Heap subscriber does not await HTTP delivery.
Tests observe domain outcomes with Heap delivery disabled. Domain events do not prove Heap delivery.

## Release check

After deployment, complete assistant authorization and a read-only WordPress operation with a controlled account.
Inspect that user's Heap events, attempt continuity, and absence of polling events. Local telemetry assertions do not prove Heap ingestion.
