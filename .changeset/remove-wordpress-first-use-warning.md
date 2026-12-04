---
"@frontman-ai/client": patch
"@frontman-ai/frontman-wordpress": patch
---

Remove the “I Understand” screen from the WordPress plugin. On older plugin versions, the client waits for the warning to be dismissed before opening onboarding so keyboard focus stays on the visible button. Connecting a site still requires explicit approval.
