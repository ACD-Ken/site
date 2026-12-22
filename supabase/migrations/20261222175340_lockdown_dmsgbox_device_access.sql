-- DMsgBox Android device inventory only. Other apps, Auth, and service
-- accounts retain access. No rows, columns or existing policies are removed.
create policy dmsgbox_emergency_device_lockdown
  on public.devices as restrictive for all
  to anon, authenticated using (false) with check (false);
create policy dmsgbox_emergency_device_lockdown
  on public.device_revocations as restrictive for all
  to anon, authenticated using (false) with check (false);

-- Suspend the device-specific RPC paths that could bypass row policies.
revoke execute on function public.get_all_devices(uuid)
  from public, anon, authenticated;
revoke execute on function public.get_device_revocation_status(text)
  from public, anon, authenticated;
revoke execute on function public.get_user_devices()
  from public, anon, authenticated;
revoke execute on function public.register_authenticated_device(text,text,text,text,text,text)
  from public, anon, authenticated;
revoke execute on function public.update_device_last_seen(text)
  from public, anon, authenticated;

grant execute on function public.get_all_devices(uuid),
  public.get_device_revocation_status(text), public.get_user_devices(),
  public.register_authenticated_device(text,text,text,text,text,text),
  public.update_device_last_seen(text) to service_role;
