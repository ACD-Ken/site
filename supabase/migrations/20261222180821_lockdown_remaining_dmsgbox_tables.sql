-- DMsgBox-only browser access closure. The following public tables have
-- DMsgBox consumers: DMB/signup.html, dashboard.html, download.html, index.html,
-- admin.html and the custom DMsgBox auth/users/admin Edge Functions.
-- Verified all eight deployed KBC Edge Functions: they use exclusively
-- kbc_* tables. The KBC browser client uses native Supabase OAuth and kbc-*
-- endpoints; no KBC RLS policy or foreign key references these DMsgBox tables.
-- Native auth.users/auth.sessions, the shared signup trigger, service-role
-- grants, KBC tables, existing policies and all records are left unchanged.
-- All eight tables already have RLS enabled.
create policy dmsgbox_emergency_admin_roster_lockdown
  on public.admin_console_users as restrictive for all to anon, authenticated
  using (false) with check (false);
create policy dmsgbox_emergency_audit_lockdown
  on public.audit_logs as restrictive for all to anon, authenticated
  using (false) with check (false);
create policy dmsgbox_emergency_blog_grant_lockdown
  on public.blog_admins as restrictive for all to anon, authenticated
  using (false) with check (false);
create policy dmsgbox_emergency_blog_lockdown
  on public.blog_posts as restrictive for all to anon, authenticated
  using (false) with check (false);
create policy dmsgbox_emergency_web_profile_lockdown
  on public.profiles as restrictive for all to anon, authenticated
  using (false) with check (false);
create policy dmsgbox_emergency_legacy_session_lockdown
  on public.sessions as restrictive for all to anon, authenticated
  using (false) with check (false);
create policy dmsgbox_emergency_waitlist_lockdown
  on public.subscribers as restrictive for all to anon, authenticated
  using (false) with check (false);
create policy dmsgbox_emergency_legacy_profile_lockdown
  on public.user_profiles as restrictive for all to anon, authenticated
  using (false) with check (false);

-- Stop the DMsgBox waitlist wrapper, which can read via a private helper.
revoke execute on function public.get_waitlist_status() from public, anon, authenticated;
grant execute on function public.get_waitlist_status() to service_role;
