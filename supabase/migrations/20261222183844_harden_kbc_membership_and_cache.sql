-- Match the existing KBC Edge Function membership rule without changing
-- native Auth, service-role grants, or another application's tables.
set local lock_timeout = '5s';

do $$
declare
  target text;
begin
  foreach target in array array[
    'kbc_agent_runs', 'kbc_allowed_users', 'kbc_audit_logs', 'kbc_citations',
    'kbc_conversations', 'kbc_knowledge_cache', 'kbc_messages',
    'kbc_support_escalations', 'kbc_support_messages',
    'kbc_support_notifications', 'kbc_usage_events', 'kbc_user_profiles'
  ] loop
    execute format(
      'create policy kbc_deny_anonymous on public.%I as restrictive for all to anon using (false) with check (false)', target
    );
    execute format(
      'create policy kbc_require_member on public.%I as restrictive for all to authenticated using (((select auth.uid()) is not null) and ((select kbc_private.is_allowed()) or (select kbc_private.is_admin()))) with check (((select auth.uid()) is not null) and ((select kbc_private.is_allowed()) or (select kbc_private.is_admin())))', target
    );
  end loop;
end;
$$;

-- Browser users may mark their messages solved/not solved, but cannot
-- rewrite assistant output, roles, ownership, timestamps or case links.
-- The service-role writer keeps its existing table privileges.
revoke update on table public.kbc_messages from public, anon, authenticated;
revoke update (id, conversation_id, user_id, role, body, resolution_status, created_at, support_case_id)
  on table public.kbc_messages from public, anon, authenticated;
grant update (resolution_status) on table public.kbc_messages to authenticated;

-- A direct user-message insert must also refer to that user's conversation
-- and, when supplied, that user's support case. Preserve the admin branch.
create policy kbc_require_message_parent_ownership
  on public.kbc_messages as restrictive for insert to authenticated
  with check (
    (select kbc_private.is_admin())
    or (
      user_id = (select auth.uid())
      and role = 'user'
      and exists (
        select 1 from public.kbc_conversations c
        where c.id = kbc_messages.conversation_id
          and c.user_id = (select auth.uid())
      )
      and (
        support_case_id is null
        or exists (
          select 1 from public.kbc_support_escalations e
          where e.id = kbc_messages.support_case_id
            and e.user_id = (select auth.uid())
        )
      )
    )
  );
