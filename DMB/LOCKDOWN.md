# Emergency lockdown

DMsgBox is intentionally suspended. The Pages builds publish maintenance
notices instead of active DMsgBox and admin-console pages. Privacy policies
remain available.

Supabase's DMsgBox-specific admin, auth, users, messages, notify-admin,
notify-contact and resend-email functions serve an HTTP 503 maintenance
response. The auth function is DMsgBox's custom legacy login endpoint, not
native Supabase Auth. Original deployed source is stored in the git-ignored
local `.dmsgbox-lockdown-backup/` directory, with one independent backup
per function.

The device, message, contact and remaining-table migrations block browser
reads and writes across all 12 DMsgBox tables and suspend the six
privileged device and waitlist RPCs. The DMsgBox-Send waitlist mail
trigger is disabled. Existing data, prior policies and trusted maintenance
access have been retained.

Native Supabase Auth is not paused. The knowledge-base frontend uses native
OAuth and kbc-* functions. All eight deployed KBC functions reference only
kbc_* tables; their versions and permissions are unchanged. Live checks
confirmed the twelve DMsgBox tables were inaccessible to anonymous clients,
all seven endpoints returned HTTP 503, and native Auth returned HTTP 200.

The shared Auth account store and unrelated project services remain
available. No DMsgBox data access is granted to browser sessions, even if
they can authenticate to the shared project.

Do not restore service until all remaining direct database and authentication
paths have been reviewed, fixed and tested. Reopening is a separate,
explicitly authorized operation.
