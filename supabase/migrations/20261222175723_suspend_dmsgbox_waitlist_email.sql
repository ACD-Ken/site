-- Suspend only the DMsgBox-named waitlist mail trigger.
-- Keep the subscriber table, data, policies and shared email service unchanged.
alter table public.subscribers disable trigger "DMsgBox-Send";
