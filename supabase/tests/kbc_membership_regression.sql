\set ON_ERROR_STOP on
-- Run only against a disposable PostgreSQL database, with -v migration=FULL_PATH.
-- The minimal tables below model the original production authorization rules.
do $$ begin
  if current_database() <> 'kbc_rls_fixture' then
    raise exception 'Refusing to run outside kbc_rls_fixture';
  end if;
end $$;
begin;
create role anon nologin;
create role authenticated nologin;
create role service_role nologin bypassrls;
create schema auth;
create schema kbc_private;
grant usage on schema auth, public to anon, authenticated, service_role;
grant usage on schema kbc_private to authenticated, service_role;
create function auth.uid() returns uuid language sql stable
as $$ select (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid $$;

create table kbc_user_profiles (id uuid primary key, is_allowed boolean default false, is_admin boolean default false);
create table kbc_conversations (id uuid primary key, user_id uuid not null, title text);
create table kbc_support_escalations (id uuid primary key, user_id uuid not null, conversation_id uuid, message_id uuid);
create table kbc_messages (
  id uuid primary key, conversation_id uuid not null references kbc_conversations(id),
  user_id uuid not null, role text not null, body text not null,
  resolution_status text not null default 'unanswered', created_at timestamptz default now(),
  support_case_id uuid references kbc_support_escalations(id)
);
create table kbc_knowledge_cache (
  id uuid primary key, content text, is_approved boolean, is_active boolean,
  approved_at timestamptz, expires_at timestamptz
);
create table kbc_agent_runs (user_id uuid);
create table kbc_allowed_users (email text, is_allowed boolean, is_admin boolean);
create table kbc_audit_logs (id uuid);
create table kbc_citations (message_id uuid);
create table kbc_support_messages (case_id uuid, sender_user_id uuid, sender_role text, body text);
create table kbc_support_notifications (id uuid);
create table kbc_usage_events (user_id uuid);
grant select, insert, update, delete on all tables in schema public to anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION kbc_private.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
  select exists (
    select 1
    from public.kbc_user_profiles
    where id = auth.uid()
      and is_admin = true
  );
$function$;
CREATE OR REPLACE FUNCTION kbc_private.is_allowed()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public', 'auth'
AS $function$
  select exists (
    select 1
    from public.kbc_user_profiles
    where id = auth.uid()
      and is_allowed = true
  );
$function$;

do $$ declare t text; begin
  foreach t in array array[
    'kbc_agent_runs','kbc_allowed_users','kbc_audit_logs','kbc_citations',
    'kbc_conversations','kbc_knowledge_cache','kbc_messages',
    'kbc_support_escalations','kbc_support_messages',
    'kbc_support_notifications','kbc_usage_events','kbc_user_profiles'
  ] loop execute format('alter table public.%I enable row level security', t); end loop;
end $$;
create policy "kbc admins read agent runs" on public."kbc_agent_runs" for select to public
  using ((( SELECT kbc_private.is_admin() AS is_admin) OR (user_id = ( SELECT auth.uid() AS uid))));
create policy "kbc admins manage allowed users" on public."kbc_allowed_users" for all to public
  using (( SELECT kbc_private.is_admin() AS is_admin))
  with check (( SELECT kbc_private.is_admin() AS is_admin));
create policy "kbc admins read audit logs" on public."kbc_audit_logs" for select to public
  using (( SELECT kbc_private.is_admin() AS is_admin));
create policy "kbc service inserts citations through admin context" on public."kbc_citations" for insert to public
  with check (( SELECT kbc_private.is_admin() AS is_admin));
create policy "kbc users read own citations" on public."kbc_citations" for select to public
  using ((EXISTS ( SELECT 1
   FROM kbc_messages m
  WHERE ((m.id = kbc_citations.message_id) AND ((m.user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT kbc_private.is_admin() AS is_admin))))));
create policy "kbc users manage own conversations" on public."kbc_conversations" for all to public
  using (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT kbc_private.is_admin() AS is_admin)))
  with check (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT kbc_private.is_admin() AS is_admin)));
create policy "kbc admins manage knowledge" on public."kbc_knowledge_cache" for all to public
  using (kbc_private.is_admin())
  with check (kbc_private.is_admin());
create policy "kbc users read approved knowledge" on public."kbc_knowledge_cache" for select to public
  using (((is_approved AND is_active AND ((approved_at IS NULL) OR (approved_at <= now())) AND ((expires_at IS NULL) OR (expires_at > now()))) OR kbc_private.is_admin()));
create policy "kbc users create own messages" on public."kbc_messages" for insert to public
  with check ((((user_id = ( SELECT auth.uid() AS uid)) AND (role = 'user'::text)) OR ( SELECT kbc_private.is_admin() AS is_admin)));
create policy "kbc users read own messages" on public."kbc_messages" for select to public
  using (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT kbc_private.is_admin() AS is_admin)));
create policy "kbc users update own message resolution" on public."kbc_messages" for update to public
  using (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT kbc_private.is_admin() AS is_admin)))
  with check (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT kbc_private.is_admin() AS is_admin)));
create policy "kbc admins update support cases" on public."kbc_support_escalations" for update to public
  using (( SELECT kbc_private.is_admin() AS is_admin))
  with check (( SELECT kbc_private.is_admin() AS is_admin));
create policy "kbc users create own support cases" on public."kbc_support_escalations" for insert to public
  with check ((user_id = ( SELECT auth.uid() AS uid)));
create policy "kbc users read own support cases" on public."kbc_support_escalations" for select to public
  using (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT kbc_private.is_admin() AS is_admin)));
create policy "kbc users and admins create support messages" on public."kbc_support_messages" for insert to public
  with check ((((sender_user_id = ( SELECT auth.uid() AS uid)) AND (sender_role = 'admin'::text) AND ( SELECT kbc_private.is_admin() AS is_admin)) OR ((sender_user_id = ( SELECT auth.uid() AS uid)) AND (sender_role = 'user'::text) AND (EXISTS ( SELECT 1
   FROM kbc_support_escalations e
  WHERE ((e.id = kbc_support_messages.case_id) AND (e.user_id = ( SELECT auth.uid() AS uid))))))));
create policy "kbc users read own support messages" on public."kbc_support_messages" for select to public
  using ((( SELECT kbc_private.is_admin() AS is_admin) OR (EXISTS ( SELECT 1
   FROM kbc_support_escalations e
  WHERE ((e.id = kbc_support_messages.case_id) AND (e.user_id = ( SELECT auth.uid() AS uid)))))));
create policy "kbc admins read notifications" on public."kbc_support_notifications" for select to public
  using (( SELECT kbc_private.is_admin() AS is_admin));
create policy "kbc users read own usage" on public."kbc_usage_events" for select to public
  using (((user_id = ( SELECT auth.uid() AS uid)) OR ( SELECT kbc_private.is_admin() AS is_admin)));
create policy "kbc admins delete profiles" on public."kbc_user_profiles" for delete to public
  using (( SELECT kbc_private.is_admin() AS is_admin));
create policy "kbc admins insert profiles" on public."kbc_user_profiles" for insert to public
  with check (( SELECT kbc_private.is_admin() AS is_admin));
create policy "kbc admins update profiles" on public."kbc_user_profiles" for update to public
  using (( SELECT kbc_private.is_admin() AS is_admin))
  with check (( SELECT kbc_private.is_admin() AS is_admin));
create policy "kbc users read own profile" on public."kbc_user_profiles" for select to public
  using (((id = ( SELECT auth.uid() AS uid)) OR ( SELECT kbc_private.is_admin() AS is_admin)));

insert into kbc_user_profiles values
 ('00000000-0000-0000-0000-000000000001',true,false),
 ('00000000-0000-0000-0000-000000000002',true,false),
 ('00000000-0000-0000-0000-000000000003',false,false),
 ('00000000-0000-0000-0000-000000000004',false,true);
insert into kbc_conversations values
 ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','Owner one'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000002','Owner two'),
 ('10000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003','Blocked owner');
insert into kbc_support_escalations (id,user_id,conversation_id) values
 ('20000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001'),
 ('20000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000002');
insert into kbc_messages (id,conversation_id,user_id,role,body) values
 ('30000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','assistant','Answer'),
 ('30000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000002','user','Other'),
 ('30000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000003','user','Blocked');
insert into kbc_knowledge_cache values
 ('40000000-0000-0000-0000-000000000001','Approved',true,true,now()-interval '1 day',now()+interval '1 day'),
 ('40000000-0000-0000-0000-000000000002','Draft',false,true,null,null),
 ('40000000-0000-0000-0000-000000000003','Expired',true,true,now()-interval '2 days',now()-interval '1 day'),
 ('40000000-0000-0000-0000-000000000004','Future',true,true,now()+interval '1 day',null);

\i :migration

-- Anonymous requests cannot read even approved knowledge.
set local role anon;
set local request.jwt.claims = '{}';
do $$ begin
  if exists(select 1 from kbc_knowledge_cache) or exists(select 1 from kbc_messages) then
    raise exception 'Anonymous read unexpectedly permitted';
  end if;
end $$;
reset role;

-- A signed-in but unapproved user cannot access any KBC table.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-000000000003"}';
do $$ declare t text; n bigint; begin
  foreach t in array array[
    'kbc_agent_runs','kbc_allowed_users','kbc_audit_logs','kbc_citations',
    'kbc_conversations','kbc_knowledge_cache','kbc_messages',
    'kbc_support_escalations','kbc_support_messages',
    'kbc_support_notifications','kbc_usage_events','kbc_user_profiles'
  ] loop
    execute format('select count(*) from public.%I',t) into n;
    if n <> 0 then raise exception 'Unapproved user accessed %',t; end if;
  end loop;
  update kbc_messages set resolution_status='solved'
    where id='30000000-0000-0000-0000-000000000003';
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'Unapproved message update succeeded'; end if;
  begin
    insert into kbc_conversations values
      ('10000000-0000-0000-0000-000000000009','00000000-0000-0000-0000-000000000003','Blocked insert');
    raise exception 'Unapproved insert succeeded';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Approved users retain their own conversations and normal resolution updates.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-000000000001"}';
do $$ declare n integer; col text; begin
  if (select count(*) from kbc_conversations) <> 1 or
     (select count(*) from kbc_messages) <> 1 or
     (select count(*) from kbc_knowledge_cache) <> 1 then
    raise exception 'Approved user lost normal access or saw another record';
  end if;
  update kbc_messages set resolution_status='solved' where id='30000000-0000-0000-0000-000000000001';
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'Own resolution update failed'; end if;
  update kbc_messages set resolution_status='solved' where id='30000000-0000-0000-0000-000000000002';
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'Other user message was modified'; end if;
  foreach col in array array['id','conversation_id','user_id','role','body','created_at','support_case_id'] loop
    begin
      execute format('update kbc_messages set %I=%I where id=%L',col,col,'30000000-0000-0000-0000-000000000001');
      raise exception 'Protected column update succeeded: %',col;
    exception when insufficient_privilege then null;
    end;
  end loop;
  insert into kbc_messages(id,conversation_id,user_id,role,body,support_case_id) values
    ('30000000-0000-0000-0000-000000000004','10000000-0000-0000-0000-000000000001',
     '00000000-0000-0000-0000-000000000001','user','Own message','20000000-0000-0000-0000-000000000001');
  insert into kbc_support_messages(case_id,sender_user_id,sender_role,body) values
    ('20000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','user','Own support reply');
  begin
    insert into kbc_messages(id,conversation_id,user_id,role,body) values
      ('30000000-0000-0000-0000-000000000007','10000000-0000-0000-0000-000000000001',
       '00000000-0000-0000-0000-000000000001','assistant','Forged assistant reply');
    raise exception 'Browser-created assistant message succeeded';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into kbc_messages(id,conversation_id,user_id,role,body) values
      ('30000000-0000-0000-0000-000000000005','10000000-0000-0000-0000-000000000002',
       '00000000-0000-0000-0000-000000000001','user','Cross conversation');
    raise exception 'Cross-conversation insert succeeded';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into kbc_messages(id,conversation_id,user_id,role,body,support_case_id) values
      ('30000000-0000-0000-0000-000000000006','10000000-0000-0000-0000-000000000001',
       '00000000-0000-0000-0000-000000000001','user','Cross case','20000000-0000-0000-0000-000000000002');
    raise exception 'Cross-case insert succeeded';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- The existing admin exception (admin even if not separately allowlisted) remains.
set local role authenticated;
set local request.jwt.claims = '{"sub":"00000000-0000-0000-0000-000000000004"}';
do $$ begin
  if (select count(*) from kbc_conversations) <> 3 or
     (select count(*) from kbc_knowledge_cache) <> 4 then
    raise exception 'Admin lost expected access';
  end if;
  insert into kbc_allowed_users values ('fixture@example.test',true,false);
end $$;
reset role;

-- Live chatbot handlers use a trusted service-role client; it must retain
-- onboarding, assistant-message creation/editing and cache management.
set local role service_role;
set local request.jwt.claims = '{}';
do $$ declare n integer; begin
  insert into kbc_user_profiles values ('00000000-0000-0000-0000-000000000005',false,false);
  insert into kbc_messages(id,conversation_id,user_id,role,body) values
    ('30000000-0000-0000-0000-000000000008','10000000-0000-0000-0000-000000000001',
     '00000000-0000-0000-0000-000000000001','assistant','Service response');
  update kbc_messages set body='Updated response',support_case_id='20000000-0000-0000-0000-000000000001'
    where id='30000000-0000-0000-0000-000000000008';
  get diagnostics n = row_count;
  if n <> 1 or (select count(*) from kbc_knowledge_cache) <> 4 then
    raise exception 'Trusted chatbot workflow was blocked';
  end if;
end $$;
reset role;
\echo 'PASS: anonymous, denied, member, admin, and service-role authorization checks'
rollback;
