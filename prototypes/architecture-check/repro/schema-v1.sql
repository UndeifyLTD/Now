-- NOW architecture prototype: core schema, permission rules (RLS), triggers and API functions.
-- Throwaway evidence for docs/engineering/system-architecture.md. Not production code.
-- Runs on PGlite (PostgreSQL 18 + PostGIS) to emulate Supabase's roles and auth.uid().

create extension if not exists postgis;
create extension if not exists pg_trgm;
create extension if not exists pgcrypto;

create schema if not exists auth;
create schema if not exists app;      -- tables (not exposed by the API in Supabase)
create schema if not exists private;  -- owner-mode helpers and jobs (not exposed)
create schema if not exists api;      -- the only schema the app may call

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
end $$;

-- Supabase-style auth.uid(): reads the verified JWT claims PostgREST puts in the session.
create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(current_setting('request.jwt.claims', true)::json->>'sub', '')::uuid
$$;

---------------------------------------------------------------------------
-- Tables
---------------------------------------------------------------------------
create table app.members (
  id uuid primary key,
  username text not null unique check (username ~ '^[a-z0-9._]{3,30}$'),
  is_private boolean not null default false,
  status text not null default 'active' check (status in ('active','pending_deletion','banned')),
  is_team boolean not null default false,
  cohort text not null default 'tester',
  created_at timestamptz not null default now()
);

create table app.follows (
  follower_id uuid not null references app.members(id) on delete cascade,
  followed_id uuid not null references app.members(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower_id, followed_id),
  check (follower_id <> followed_id)
);
create index follows_followed_idx on app.follows (followed_id, follower_id);

-- Both orders stored so one index lookup answers "blocked either way?"
create table app.block_pairs (
  a_id uuid not null references app.members(id) on delete cascade,
  b_id uuid not null references app.members(id) on delete cascade,
  blocker_id uuid not null,
  primary key (a_id, b_id)
);

create table app.audience_lists (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references app.members(id) on delete cascade,
  name text not null
);
create table app.audience_list_members (
  list_id uuid not null references app.audience_lists(id) on delete cascade,
  member_id uuid not null references app.members(id) on delete cascade,
  primary key (list_id, member_id)
);
create index alm_member_idx on app.audience_list_members (member_id);

create table app.places (
  id uuid primary key default gen_random_uuid(),
  public_id text not null unique,
  name text not null,
  category text not null,
  area text,
  geom geography(Point, 4326) not null,
  status text not null default 'live',
  tsv tsvector generated always as (to_tsvector('simple', coalesce(name,'') || ' ' || coalesce(area,''))) stored
);
create index places_geom_idx on app.places using gist (geom);
create index places_name_trgm on app.places using gin (name gin_trgm_ops);
create index places_tsv_idx on app.places using gin (tsv);

create sequence app.published_seq;

create table app.posts (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null,
  author_id uuid not null references app.members(id) on delete cascade,
  place_id uuid not null references app.places(id),
  audience text not null check (audience in ('public','friends','list','picked','only_me')),
  list_id uuid references app.audience_lists(id) on delete set null,
  verdict text not null check (verdict in ('worth_it','mid','no')),
  price_bucket smallint check (price_bucket between 1 and 4),
  tags text[] not null default '{}',
  body text,
  status text not null default 'scheduled' check (status in ('scheduled','live','held','removed','deleted')),
  publish_at timestamptz not null default now(),
  published_seq bigint,
  is_public_effective boolean not null default false,
  created_at timestamptz not null default now(),
  unique (author_id, client_id)
);
create index posts_author_seq_idx on app.posts (author_id, published_seq desc) where status = 'live';
create index posts_place_seq_idx on app.posts (place_id, published_seq desc) where status = 'live';
create index posts_public_place_idx on app.posts (place_id) where is_public_effective;
create index posts_due_idx on app.posts (publish_at) where status = 'scheduled';

-- Snapshot of who may see a list or picked post (AD-14).
create table app.post_audience (
  post_id uuid not null references app.posts(id) on delete cascade,
  member_id uuid not null references app.members(id) on delete cascade,
  source_list_id uuid,
  primary key (post_id, member_id)
);
create index post_audience_member_idx on app.post_audience (member_id);

create table app.place_stats (
  place_id uuid primary key references app.places(id),
  people_count int not null,
  raters int not null,
  worth_weighted numeric not null,
  rater_weight numeric not null,
  price_median smallint,
  public_pin boolean not null,
  score numeric not null,
  refreshed_at timestamptz not null default now()
);

create table private.secrets (name text not null, key_id text not null, secret bytea not null, active boolean not null default true, primary key (name, key_id));

---------------------------------------------------------------------------
-- Helper functions used by permission rules (owner-mode, fixed search_path)
---------------------------------------------------------------------------
-- Friends = both follow each other (FR-SOC-02), derived on read: two primary-key lookups.
create or replace function private.is_friend(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.follows f where f.follower_id = a and f.followed_id = b)
     and exists (select 1 from app.follows f where f.follower_id = b and f.followed_id = a)
$$;

create or replace function private.is_follower(viewer uuid, author uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.follows f where f.follower_id = viewer and f.followed_id = author)
$$;

create or replace function private.blocked_between(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.block_pairs bp where bp.a_id = a and bp.b_id = b)
$$;

create or replace function private.in_audience(p uuid, viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.post_audience pa where pa.post_id = p and pa.member_id = viewer)
$$;

create or replace function private.member_active(m uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.members x where x.id = m and x.status = 'active')
$$;

---------------------------------------------------------------------------
-- Permission rules
---------------------------------------------------------------------------
alter table app.posts enable row level security;
alter table app.post_audience enable row level security;
alter table app.members enable row level security;
alter table app.follows enable row level security;
alter table app.block_pairs enable row level security;
alter table app.audience_lists enable row level security;
alter table app.audience_list_members enable row level security;
alter table app.places enable row level security;
alter table app.place_stats enable row level security;

-- The visibility rule (architecture section 7.1).
create policy posts_member_read on app.posts for select to authenticated using (
  author_id = (select auth.uid())
  or (
    status = 'live'
    and private.member_active(author_id)
    and not private.blocked_between((select auth.uid()), author_id)
    and (
      is_public_effective
      or (audience = 'public' and private.is_follower((select auth.uid()), author_id))
      or (audience = 'friends' and private.is_friend((select auth.uid()), author_id))
      or (audience in ('list','picked')
          and private.in_audience(id, (select auth.uid()))
          and private.is_friend((select auth.uid()), author_id))
    )
  )
);
create policy posts_guest_read on app.posts for select to anon using (is_public_effective);

create policy pa_own on app.post_audience for select to authenticated using (member_id = (select auth.uid()));
create policy members_read on app.members for select to anon, authenticated using (status = 'active' or id = (select auth.uid()));
create policy places_read on app.places for select to anon, authenticated using (status = 'live');
create policy stats_read on app.place_stats for select to anon, authenticated using (true);
create policy lists_own on app.audience_lists for select to authenticated using (owner_id = (select auth.uid()));
create policy alm_own on app.audience_list_members for select to authenticated using (
  exists (select 1 from app.audience_lists l where l.id = list_id and l.owner_id = (select auth.uid())));
-- Own relationships only. Without these, caller-rights functions that join follows (feed,
-- "people you follow went") silently return nothing: found by test-rules.mjs, 2026-10-14.
create policy follows_own on app.follows for select to authenticated using (
  follower_id = (select auth.uid()) or followed_id = (select auth.uid()));
-- Only the blocker sees a block row; the blocked member must never learn it (FR-SOC-06).
create policy blocks_own on app.block_pairs for select to authenticated using (blocker_id = (select auth.uid()) and a_id = (select auth.uid()));

grant usage on schema app, private, api, auth to anon, authenticated;
grant select on all tables in schema app to anon, authenticated;
grant execute on all functions in schema private to anon, authenticated;

---------------------------------------------------------------------------
-- Triggers keeping derived data in step
---------------------------------------------------------------------------
-- is_public_effective = public post, live, by a public and active account.
create or replace function private.posts_effective() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.is_public_effective := new.audience = 'public' and new.status = 'live'
    and exists (select 1 from app.members m where m.id = new.author_id and not m.is_private and m.status = 'active');
  return new;
end $$;
create trigger posts_effective before insert or update of audience, status, author_id on app.posts
  for each row execute function private.posts_effective();

create or replace function private.member_changed() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.is_private is distinct from old.is_private or new.status is distinct from old.status then
    update app.posts p set is_public_effective =
      (p.audience = 'public' and p.status = 'live' and not new.is_private and new.status = 'active')
    where p.author_id = new.id;
  end if;
  return new;
end $$;
create trigger member_changed after update on app.members for each row execute function private.member_changed();

-- When a follow ends and the reverse follow exists, a friendship just ended: remove both from each
-- other's lists and delete every list or pick snapshot between them (FR-AUD-04). No locks here, so bulk
-- deletes (account deletion, blocks) can't exhaust the lock table; pair locks live in api.follow/unfollow.
create or replace function private.follows_changed() returns trigger language plpgsql security definer set search_path = '' as $$
declare a uuid := old.follower_id; b uuid := old.followed_id;
begin
  if exists (select 1 from app.follows f where f.follower_id = b and f.followed_id = a) then
    delete from app.audience_list_members alm using app.audience_lists l
      where alm.list_id = l.id and ((l.owner_id = a and alm.member_id = b) or (l.owner_id = b and alm.member_id = a));
    delete from app.post_audience pa using app.posts p
      where pa.post_id = p.id and ((p.author_id = a and pa.member_id = b) or (p.author_id = b and pa.member_id = a));
  end if;
  return null;
end $$;
create trigger follows_changed after delete on app.follows for each row execute function private.follows_changed();

-- Removing someone from a list revokes every post shared with that list (FR-AUD-04).
create or replace function private.list_member_removed() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from app.post_audience pa where pa.source_list_id = old.list_id and pa.member_id = old.member_id;
  return null;
end $$;
create trigger list_member_removed after delete on app.audience_list_members for each row execute function private.list_member_removed();

-- Only friends may be added to a list (FR-AUD-03).
create or replace function private.list_member_check() returns trigger language plpgsql security definer set search_path = '' as $$
declare owner uuid;
begin
  select l.owner_id into owner from app.audience_lists l where l.id = new.list_id;
  if not private.is_friend(owner, new.member_id) then
    raise exception 'only friends can be on a list';
  end if;
  return new;
end $$;
create trigger list_member_check before insert on app.audience_list_members for each row execute function private.list_member_check();

-- Snapshot list audience at post time; picks must be friends.
create or replace function private.post_audience_check() returns trigger language plpgsql security definer set search_path = '' as $$
declare author uuid;
begin
  select p.author_id into author from app.posts p where p.id = new.post_id;
  if not private.is_friend(author, new.member_id) then
    raise exception 'audience must be friends';
  end if;
  return new;
end $$;
create trigger post_audience_check before insert on app.post_audience for each row execute function private.post_audience_check();

---------------------------------------------------------------------------
-- Blocking (owner-mode, one transaction)
---------------------------------------------------------------------------
create or replace function private.block(blocker uuid, target uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into app.block_pairs values (blocker, target, blocker), (target, blocker, blocker) on conflict do nothing;
  delete from app.follows where (follower_id = blocker and followed_id = target) or (follower_id = target and followed_id = blocker);
end $$;

---------------------------------------------------------------------------
-- Jobs
---------------------------------------------------------------------------
create or replace function private.publish_due_posts() returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  with due as (
    select id from app.posts where status = 'scheduled' and publish_at <= now()
    order by publish_at for update skip locked
  )
  update app.posts p set status = 'live', published_seq = nextval('app.published_seq')
  from due where p.id = due.id;
  get diagnostics n = row_count;
  return n;
end $$;

-- Place totals from every audience (FR-PLC-04), held and inactive authors excluded (FR-POST-16).
create or replace function private.refresh_place_stats() returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  insert into app.place_stats as s (place_id, people_count, raters, worth_weighted, rater_weight, price_median, public_pin, score, refreshed_at)
  select p.place_id,
         count(distinct p.author_id),
         count(distinct p.author_id),
         sum(case when p.verdict = 'worth_it' then w.weight else 0 end),
         sum(w.weight),
         percentile_disc(0.5) within group (order by p.price_bucket) filter (where p.price_bucket is not null),
         bool_or(p.is_public_effective),
         ((sum(case when p.verdict = 'worth_it' then w.weight else 0 end) + 1.8) / (sum(w.weight) + 3))
           * ln(1 + count(distinct p.author_id)),
         now()
  from app.posts p
  join app.members m on m.id = p.author_id and m.status = 'active'
  cross join lateral (select case when m.created_at > now() - interval '14 days' then 0.5 else 1.0 end as weight) w
  where p.status = 'live'
  group by p.place_id
  on conflict (place_id) do update set people_count = excluded.people_count, raters = excluded.raters,
    worth_weighted = excluded.worth_weighted, rater_weight = excluded.rater_weight, price_median = excluded.price_median,
    public_pin = excluded.public_pin, score = excluded.score, refreshed_at = excluded.refreshed_at;
  get diagnostics n = row_count;
  return n;
end $$;

---------------------------------------------------------------------------
-- Signed photo links and upload tickets (AD-04, AD-05)
---------------------------------------------------------------------------
create or replace function private.b64url(b bytea) returns text language sql immutable as $$
  select translate(rtrim(encode(b, 'base64'), '='), E'+/\n', '-_')
$$;

-- Expiry bucketed so all viewers in a window share one link (cache friendly).
create or replace function private.photo_url(photo uuid, size text, is_public boolean) returns text
language plpgsql stable security definer set search_path = '' as $$
declare k record; e bigint; win bigint;
begin
  select key_id, secret into k from private.secrets where name = 'photo_link' and active order by key_id desc limit 1;
  win := case when is_public then 86400 else 1800 end;
  e := (floor(extract(epoch from now()) / win) * win + 2 * win)::bigint;
  return 'https://img.example/v1/' || photo || '/' || size || '?e=' || e || '&k=' || k.key_id || '&s='
    || private.b64url(public.hmac(convert_to(photo::text || '/' || size || '/' || e || '/' || k.key_id, 'UTF8'), k.secret, 'sha256'));
end $$;

-- Upload ticket: payload.signature, payload = photo|owner|expiry|maxbytes
create or replace function private.upload_ticket(photo uuid, owner uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare k record; payload text;
begin
  select key_id, secret into k from private.secrets where name = 'upload_ticket' and active order by key_id desc limit 1;
  payload := photo || '|' || owner || '|' || (extract(epoch from now())::bigint + 600) || '|3145728|' || k.key_id;
  return private.b64url(convert_to(payload, 'UTF8')) || '.' || private.b64url(public.hmac(convert_to(payload, 'UTF8'), k.secret, 'sha256'));
end $$;

-- Receipt from the Worker: photo|owner|width|height|expiry|keyid . signature (different key)
create or replace function private.verify_receipt(receipt text, caller uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare k record; parts text[]; payload text; fields text[]; sig text;
begin
  parts := string_to_array(receipt, '.');
  if array_length(parts, 1) <> 2 then raise exception 'bad receipt'; end if;
  payload := convert_from(decode(translate(parts[1], '-_', '+/') || repeat('=', (4 - length(parts[1]) % 4) % 4), 'base64'), 'UTF8');
  fields := string_to_array(payload, '|');
  select key_id, secret into k from private.secrets where name = 'upload_receipt' and key_id = fields[6];
  if k is null then raise exception 'unknown key'; end if;
  sig := private.b64url(public.hmac(convert_to(payload, 'UTF8'), k.secret, 'sha256'));
  if sig <> parts[2] then raise exception 'bad signature'; end if;
  if fields[2]::uuid <> caller then raise exception 'not your photo'; end if;
  if fields[5]::bigint < extract(epoch from now()) then raise exception 'receipt expired'; end if;
  return fields[1]::uuid;
end $$;

---------------------------------------------------------------------------
-- API functions (caller's permissions, so RLS applies)
---------------------------------------------------------------------------
create or replace function api.get_following_feed(after_seq bigint default null, lim int default 20)
returns table (post_id uuid, author_id uuid, place_id uuid, verdict text, published_on date, seq bigint)
language sql stable security invoker set search_path = public as $$
  select p.id, p.author_id, p.place_id, p.verdict, (p.created_at at time zone 'Africa/Lagos')::date, p.published_seq
  from app.follows f
  join app.posts p on p.author_id = f.followed_id and p.status = 'live'
  where f.follower_id = (select auth.uid())
    and (after_seq is null or p.published_seq < after_seq)
  order by p.published_seq desc
  limit least(lim, 50)
$$;

create or replace function api.get_place_posts(pl uuid, after_seq bigint default null, lim int default 20)
returns table (post_id uuid, author_id uuid, verdict text, published_on date, seq bigint)
language sql stable security invoker set search_path = public as $$
  select p.id, p.author_id, p.verdict, (p.created_at at time zone 'Africa/Lagos')::date, p.published_seq
  from app.posts p
  where p.place_id = pl and p.status = 'live' and (after_seq is null or p.published_seq < after_seq)
  order by p.published_seq desc
  limit least(lim, 50)
$$;

-- "People you follow went": only posts the viewer may see (FR-PLC-05).
create or replace function api.people_you_follow_went(pl uuid)
returns table (author_id uuid, is_friend boolean)
language sql stable security invoker set search_path = public as $$
  select distinct p.author_id, private.is_friend((select auth.uid()), p.author_id)
  from app.posts p
  join app.follows f on f.followed_id = p.author_id and f.follower_id = (select auth.uid())
  where p.place_id = pl and p.status = 'live'
  order by 2 desc
  limit 20
$$;

-- Public pins for one map tile (z/x/y in Web Mercator), from the precomputed stats.
create or replace function api.get_pins_tile(z int, x int, y int, lim int default 150)
returns table (public_id text, lng double precision, lat double precision, category text, worth_pct int, people int, price smallint)
language sql stable security invoker set search_path = public as $$
  with b as (select ST_Transform(ST_TileEnvelope(z, x, y), 4326) as env)
  select pl.public_id, ST_X(pl.geom::geometry), ST_Y(pl.geom::geometry), pl.category,
         case when s.raters >= 3 then round(100 * s.worth_weighted / nullif(s.rater_weight, 0))::int end,
         case when s.people_count >= 3 then s.people_count end,
         case when s.raters >= 3 then s.price_median end
  from app.place_stats s
  join app.places pl on pl.id = s.place_id
  cross join b
  where s.public_pin and pl.geom::geometry && b.env
  order by s.score desc
  limit least(lim, 300)
$$;

-- Search with filters chosen by the AI (or the filter screen). Beta: public projection only (NFR-AI-03).
create or replace function api.search_with_filters(areas text[], categories text[], max_price smallint, keywords text, lim int default 20)
returns table (public_id text, name text, area text, category text, rank real)
language sql stable security invoker set search_path = public as $$
  select pl.public_id, pl.name, pl.area, pl.category,
         (case when keywords is null then 0 else ts_rank(pl.tsv, websearch_to_tsquery('simple', keywords)) end
          + coalesce(s.score, 0)::real / 10)::real
  from app.places pl
  join app.place_stats s on s.place_id = pl.id and s.public_pin
  where (areas is null or pl.area = any(areas))
    and (categories is null or pl.category = any(categories))
    and (max_price is null or s.price_median <= max_price)
    and (keywords is null or pl.tsv @@ websearch_to_tsquery('simple', keywords)
         or pl.name % keywords)
  order by 5 desc
  limit least(lim, 50)
$$;

create or replace function api.follow(target uuid) returns text
language plpgsql security invoker set search_path = '' as $$
declare me uuid := auth.uid();
begin
  perform pg_advisory_xact_lock(hashtextextended(least(me::text, target::text) || greatest(me::text, target::text), 0));
  if private.blocked_between(me, target) then return 'not_allowed'; end if;
  insert into app.follows (follower_id, followed_id) values (me, target) on conflict do nothing;
  if private.is_friend(me, target) then return 'now_friends'; end if;
  return 'following';
end $$;

grant execute on all functions in schema api to anon, authenticated;
grant insert, delete on app.follows to authenticated;
create policy follows_insert_own on app.follows for insert to authenticated with check (follower_id = (select auth.uid()));
