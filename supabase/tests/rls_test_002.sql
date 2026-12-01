-- Tests for migration 002 (accounts, guests, stores, analytics). Rolled back; nothing persists.
-- Usage: psql "<conn>" -v ON_ERROR_STOP=1 -f supabase/tests/rls_test_002.sql
\set QUIET on
begin;

insert into auth.users (id, instance_id, aud, role, email, is_anonymous, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000e5', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'erin@test.invalid', false, '{"full_name":"Erin Test"}'),
  ('00000000-0000-0000-0000-0000000000f6', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', null, true, '{}');

create or replace function pg_temp.as_user(uid text, anon boolean default false) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated', 'is_anonymous', anon)::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
create or replace function pg_temp.check(ok boolean, label text) returns void language plpgsql as $$
begin
  if not ok then raise exception 'FAIL: %', label; end if;
  raise notice 'PASS: %', label;
end $$;

select pg_temp.check(exists (select 1 from profiles where id = '00000000-0000-0000-0000-0000000000e5' and display_name = 'Erin Test'), 'sign-up trigger creates profile with Google name');
select pg_temp.check(exists (select 1 from profiles where id = '00000000-0000-0000-0000-0000000000f6' and username is null), 'guest gets a profile without username');

-- Anyone (even signed out) can read the store list.
set local role anon;
select pg_temp.check((select count(*) from stores) >= 8, 'anon can read stores');
do $$ begin
  begin
    insert into stores (id, name) values ('evil', 'Evil');
    raise exception 'FAIL: anon inserted a store';
  exception when insufficient_privilege then null; end;
end $$;
select pg_temp.check(true, 'anon cannot write stores');
reset role;

-- Guest: cannot take a username or post; can store consent.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f6', true);
do $$ begin
  begin
    update profiles set username = 'guesty' where id = auth.uid();
    raise exception 'FAIL: guest set a username';
  exception when insufficient_privilege then null; end;
  begin
    insert into posts (owner, kind, local_ref, title, image_paths) values (auth.uid(), 'item', 'g1', 'x', array['a']);
    raise exception 'FAIL: guest posted';
  exception when insufficient_privilege then null; end;
end $$;
select pg_temp.check(true, 'guest cannot join community or post');

-- Analytics: rejected without consent, accepted with it, never readable.
do $$ begin
  begin
    insert into analytics_events (user_id, session_id, name, ts) values (auth.uid(), gen_random_uuid(), 'app_open', now());
    raise exception 'FAIL: event accepted without consent';
  exception when insufficient_privilege then null; end;
end $$;
select pg_temp.check(true, 'events rejected without consent');
update profiles set analytics_consent = true where id = auth.uid();
insert into analytics_events (user_id, session_id, name, props, ts) values (auth.uid(), gen_random_uuid(), 'wheel_spin', '{"method":"flick"}', now());
select pg_temp.check(true, 'events accepted with consent');
do $$ begin
  begin
    insert into analytics_events (user_id, session_id, name, ts) values (auth.uid(), gen_random_uuid(), 'steal_passwords', now());
    raise exception 'FAIL: unknown event accepted';
  exception when invalid_parameter_value then null; end;
  begin
    insert into analytics_events (user_id, session_id, name, ts) values ('00000000-0000-0000-0000-0000000000e5', gen_random_uuid(), 'app_open', now());
    raise exception 'FAIL: wrote events for another user';
  exception when insufficient_privilege then null; end;
end $$;
select pg_temp.check(true, 'unknown events and impersonation rejected');
do $$ declare n int; begin
  begin
    select count(*) into n from analytics_events;
    raise exception 'FAIL: app role read analytics';
  exception when insufficient_privilege then null; end;
end $$;
select pg_temp.check(true, 'app roles cannot read analytics');
reset role;

-- Full account can join the community.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5');
update profiles set username = 'erin' where id = auth.uid();
insert into posts (owner, kind, local_ref, title, image_paths) values (auth.uid(), 'item', 'e1', 'Linen shirt', array['00000000-0000-0000-0000-0000000000e5/a.jpg']);
select pg_temp.check((select count(*) from posts where owner = auth.uid()) = 1, 'full account can post after choosing a username');
reset role;

-- Deleting the account removes analytics too.
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f6', true);
select delete_my_account();
reset role;
select pg_temp.check(not exists (select 1 from analytics_events where user_id = '00000000-0000-0000-0000-0000000000f6'), 'account deletion removes analytics events');

rollback;
\echo ALL 002 TESTS PASSED (transaction rolled back)
