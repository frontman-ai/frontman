---
"@frontman-ai/client": patch
---

Require a Heap environment ID when building or serving the browser client instead of sending events to a hardcoded environment. Report signed-in MCP handoff decisions to the configured server-side Heap environment.

Use `stage` and `status` for handoff decisions, with `onboarding_attempt_id` and `checkout_returned` as context. Heap uses `user_id` as the identity. Handoff events have no client attribution. The tool-call event contract is unchanged.
