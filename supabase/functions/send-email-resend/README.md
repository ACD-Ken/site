# Shared email Edge Function

This function is a trusted server-to-server email API. The gateway's JWT
verification remains enabled and the handler additionally requires the
project's server-only service-role bearer credential. Anonymous and normal
user credentials cannot send email.

Send an uncompressed JSON POST with a recipient address (or up to ten
addresses), a subject, and text or HTML. The request limit is 64 KiB.
The existing default sender and optional sender override are preserved.
Provider errors are sanitized and requests time out after 15 seconds.

Keep the service-role key on a trusted server. Do not embed it in a browser,
mobile app, or public workflow. A caller that needs its own narrowly scoped
credential should use a separate authenticated server-side integration.
No provider credentials or knowledge-base functions are changed by this fix.

Run the synthetic provider tests with:

```sh
deno test --node-modules-dir=none --no-lock supabase/functions/send-email-resend/handler.test.ts
deno check --node-modules-dir=none --no-lock supabase/functions/send-email-resend/index.ts
```
