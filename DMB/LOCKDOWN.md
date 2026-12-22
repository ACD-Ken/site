# Emergency lockdown

DMsgBox is intentionally suspended. The Pages builds publish maintenance
notices instead of active DMsgBox and admin-console pages. Privacy policies
remain available.

Supabase's DMsgBox-specific admin, users, messages, notify-admin and
notify-contact functions serve an HTTP 503 maintenance response. Original
deployed source is stored in the git-ignored local
`.dmsgbox-lockdown-backup/` directory, with one independent backup per function.
The device-access migration blocks browser device reads and writes and
suspends the device RPCs while preserving service-role access.

The shared Supabase Auth service and other applications are not paused.
Broader database and Auth changes require separate authorization because
they could interrupt the knowledge-base application.

Do not restore service until all remaining direct database and authentication
paths have been reviewed, fixed and tested. Reopening is a separate,
explicitly authorized operation.
