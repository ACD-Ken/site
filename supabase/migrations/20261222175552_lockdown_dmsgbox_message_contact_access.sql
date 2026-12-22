-- The DMsgBox Android message table and DMsgBox contact form only.
-- KBC uses separate kbc_messages and kbc_support_* tables. No shared Auth,
-- account/profile, session or subscriber permissions are modified.
create policy dmsgbox_emergency_message_lockdown
  on public.messages as restrictive for all to anon, authenticated
  using (false) with check (false);
create policy dmsgbox_emergency_contact_lockdown
  on public.contact_submissions as restrictive for all to anon, authenticated
  using (false) with check (false);
