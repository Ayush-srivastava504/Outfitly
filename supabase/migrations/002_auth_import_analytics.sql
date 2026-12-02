-- Outfitly — migration 002: whole-app accounts (Google / email / guest), store catalogue, product analytics.
-- Run once in Supabase Dashboard → SQL Editor after schema.sql. Safe to re-run.
-- Matches docs/05_BACKEND_SCHEMA.md.

begin;

-- ───────────────────────── Helpers ─────────────────────────
-- Guests are Supabase anonymous users: their JWT carries is_anonymous = true.
create or replace function public.is_guest() returns boolean
language sql stable set search_path = public as $$
  select coalesce((auth.jwt() ->> 'is_anonymous')::boolean, false);
$$;

-- ───────────────────────── Profiles: one row per account ─────────────────────────
alter table public.profiles alter column username drop not null;
alter table public.profiles alter column display_name drop not null;
alter table public.profiles add column if not exists analytics_consent boolean not null default false;
alter table public.profiles add column if not exists consent_updated_at timestamptz;

-- display_name check allowed 1–40 chars; keep it but let null through (null passes CHECK).

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    nullif(left(coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name', ''), 40), '')
  )
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Backfill accounts created before this migration.
insert into public.profiles (id)
select u.id from auth.users u left join public.profiles p on p.id = u.id where p.id is null
on conflict do nothing;

-- Profiles are only visible to others once they have joined the community (username set).
drop policy if exists "profiles readable" on public.profiles;
create policy "profiles readable" on public.profiles for select to authenticated
  using (id = auth.uid() or (is_public and username is not null));

drop policy if exists "own profile insert" on public.profiles;
create policy "own profile insert" on public.profiles for insert to authenticated
  with check (id = auth.uid() and (username is null or not public.is_guest()));

drop policy if exists "own profile update" on public.profiles;
create policy "own profile update" on public.profiles for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid() and (username is null or not public.is_guest()));

-- ───────────────────────── Community: guests can look, not post ─────────────────────────
drop policy if exists "own posts insert" on public.posts;
create policy "own posts insert" on public.posts for insert to authenticated
  with check (
    owner = auth.uid() and not public.is_guest()
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.username is not null)
    and like_count = 0 and view_count = 0 and not hidden
  );

drop policy if exists "own likes" on public.likes;
create policy "own likes" on public.likes for insert to authenticated
  with check (user_id = auth.uid() and not public.is_guest());

drop policy if exists "own reports" on public.reports;
create policy "own reports" on public.reports for insert to authenticated
  with check (reporter = auth.uid() and not public.is_guest());

drop policy if exists "own blocks" on public.blocks;
create policy "own blocks" on public.blocks for all to authenticated
  using (blocker = auth.uid())
  with check (blocker = auth.uid() and not public.is_guest());

-- Feed: authors must have joined (username set).
drop policy if exists "feed visible posts" on public.posts;
create policy "feed visible posts" on public.posts for select to authenticated using (
  owner = auth.uid()
  or (
    not hidden
    and exists (select 1 from public.profiles p where p.id = owner and p.is_public and p.username is not null)
    and not exists (select 1 from public.blocks b where b.blocker = auth.uid() and b.blocked = owner)
    and not exists (select 1 from public.blocks b where b.blocker = owner and b.blocked = auth.uid())
  )
);

-- ───────────────────────── Store catalogue (public read) ─────────────────────────
create table if not exists public.stores (
  id          text primary key check (id ~ '^[a-z0-9_]{2,24}$'),
  name        text not null check (char_length(name) between 1 and 40),
  domains     text[] not null default '{}',
  url         text,
  color       text check (color ~ '^#[0-9A-Fa-f]{6}$'),
  country     text[] not null default '{IN}',
  parse_rules jsonb,
  sort_order  integer not null default 100,
  enabled     boolean not null default true,
  updated_at  timestamptz not null default now()
);
alter table public.stores enable row level security;
drop policy if exists "stores readable" on public.stores;
create policy "stores readable" on public.stores for select to anon, authenticated using (enabled);
grant select on public.stores to anon, authenticated;

insert into public.stores (id, name, domains, url, color, sort_order) values
  ('myntra',   'Myntra',        '{myntra.com}',                                         'https://www.myntra.com',       '#E8336B', 10),
  ('ajio',     'Ajio',          '{ajio.com}',                                           'https://www.ajio.com',         '#2C4152', 20),
  ('amazon',   'Amazon',        '{amazon.in,amazon.com,amzn.in,amzn.to,amazon.co.uk}',  'https://www.amazon.in',        '#232F3E', 30),
  ('flipkart', 'Flipkart',      '{flipkart.com,fkrt.it,dl.flipkart.com}',               'https://www.flipkart.com',     '#2874F0', 40),
  ('hm',       'H&M',           '{hm.com,www2.hm.com}',                                 'https://www2.hm.com',          '#CC071E', 50),
  ('zara',     'Zara',          '{zara.com}',                                           'https://www.zara.com',         '#111111', 60),
  ('uniqlo',   'Uniqlo',        '{uniqlo.com}',                                         'https://www.uniqlo.com',       '#E60012', 70),
  ('nykaa',    'Nykaa Fashion', '{nykaafashion.com,nykaa.com}',                         'https://www.nykaafashion.com', '#E80071', 80)
on conflict (id) do nothing;

-- ───────────────────────── Product analytics ─────────────────────────
create table if not exists public.allowed_events (
  name        text primary key,
  description text
);
alter table public.allowed_events enable row level security; -- no policies: app roles can't read it

insert into public.allowed_events (name, description) values
  ('app_open', 'App launched'),
  ('screen_view', 'Screen opened {screen}'),
  ('sign_in', 'Signed in {method: google|email|guest}'),
  ('onboarding_step', 'Onboarding step {step}'),
  ('item_added', 'Item saved {source}'),
  ('import_started', 'Store import started {store}'),
  ('import_succeeded', 'Store import ok {store}'),
  ('import_failed', 'Store import failed {store, reason}'),
  ('wheel_spin', 'Wheel landed {method: tap|flick|again|pick}'),
  ('wheel_result_action', 'Result action {action}'),
  ('reel_swap', 'Slot reel changed {slot}'),
  ('outfit_saved', 'Outfit saved'),
  ('wear_logged', 'Wear logged'),
  ('backup_exported', 'Backup exported'),
  ('community_post', 'Shared to community'),
  ('error', 'Handled error {code}')
on conflict (name) do nothing;

create table if not exists public.analytics_events (
  id          bigint generated always as identity primary key,
  user_id     uuid not null references auth.users (id) on delete cascade,
  session_id  uuid not null,
  name        text not null,
  props       jsonb not null default '{}'::jsonb,
  app_version text check (char_length(app_version) <= 20),
  platform    text check (char_length(platform) <= 20),
  ts          timestamptz not null,
  received_at timestamptz not null default now()
);
create index if not exists analytics_name_idx on public.analytics_events (name, received_at);
create index if not exists analytics_user_idx on public.analytics_events (user_id, received_at);

create or replace function public.check_event() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from allowed_events where name = new.name) then
    raise exception 'unknown event %', new.name using errcode = '22023';
  end if;
  if pg_column_size(new.props) > 1024 or jsonb_typeof(new.props) <> 'object' then
    raise exception 'props too large' using errcode = '22023';
  end if;
  if (select count(*) from analytics_events where user_id = new.user_id and received_at > now() - interval '1 day') >= 500 then
    raise exception 'daily event limit' using errcode = '54000';
  end if;
  new.received_at := now();
  return new;
end $$;
drop trigger if exists analytics_check on public.analytics_events;
create trigger analytics_check before insert on public.analytics_events
  for each row execute function public.check_event();

alter table public.analytics_events enable row level security;
drop policy if exists "insert own events with consent" on public.analytics_events;
create policy "insert own events with consent" on public.analytics_events for insert to authenticated
  with check (
    user_id = auth.uid()
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.analytics_consent)
  );
-- No SELECT/UPDATE/DELETE policies: the app can write its own events but never read anyone's.
revoke all on public.analytics_events from anon;
grant insert on public.analytics_events to authenticated;
grant usage on sequence public.analytics_events_id_seq to authenticated;

-- Owner dashboard views (read them in the SQL editor / dashboard as postgres; not exposed to the app).
create or replace view public.v_dau with (security_invoker = true) as
  select date_trunc('day', received_at)::date as day, count(distinct user_id) as users
  from public.analytics_events group by 1 order by 1 desc;
create or replace view public.v_import_success_by_store with (security_invoker = true) as
  select props ->> 'store' as store,
         count(*) filter (where name = 'import_succeeded') as ok,
         count(*) filter (where name = 'import_failed') as failed,
         round(100.0 * count(*) filter (where name = 'import_succeeded') / nullif(count(*) filter (where name in ('import_succeeded','import_failed')), 0), 1) as success_pct
  from public.analytics_events where name in ('import_succeeded', 'import_failed') group by 1 order by ok desc;
create or replace view public.v_wheel_usage with (security_invoker = true) as
  select date_trunc('week', received_at)::date as week,
         count(*) filter (where name = 'wheel_spin') as spins,
         count(*) filter (where name = 'wheel_result_action' and props ->> 'action' = 'wear') as wore,
         count(distinct user_id) filter (where name = 'wheel_spin') as spinners
  from public.analytics_events group by 1 order by 1 desc;
revoke all on public.v_dau, public.v_import_success_by_store, public.v_wheel_usage from anon, authenticated;

-- Retention: events older than 180 days. Schedule daily with pg_cron if enabled:
--   select cron.schedule('outfitly-events-retention', '17 3 * * *', $$delete from public.analytics_events where received_at < now() - interval '180 days'$$);

-- ───────────────────────── Account deletion: also covers guests ─────────────────────────
-- (unchanged function; analytics_events cascade from auth.users.)

commit;
