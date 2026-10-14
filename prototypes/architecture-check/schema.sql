-- NOW architecture prototype v2: core schema, permission rules (RLS), helpers and API functions.
-- Throwaway evidence for docs/engineering/system-architecture.md. Not production code.
-- Runs on PGlite (PostgreSQL 18 + PostGIS) emulating Supabase's roles and auth.uid().
-- v2 (after review pass 1): friendship and public-ness computed when read (no stored copies); posts at
-- pending places never public (RV1-01); one visibility function shared by RLS and the photo signer
-- (RV1-19); encrypted cursors and date-then-random ordering (RV1-04); one 30-60 minute photo-link
-- window (RV1-08); pins carry no photo or name (RV1-09); risky words checked on edits (RV1-10);
-- Following feed from a fan-out inbox that only lists candidates, never grants access.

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

-- Nothing new is executable by everyone by default (RV1-19); grants below are explicit.
alter default privileges revoke execute on functions from public;

create or replace function auth.uid() returns uuid language sql stable as $$
  select nullif(nullif(current_setting('request.jwt.claims', true), '')::json->>'sub', '')::uuid
$$;
grant execute on function auth.uid() to anon, authenticated;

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
  status text not null default 'live' check (status in ('live','pending','closed','merged','rejected')),
  added_by uuid references app.members(id) on delete set null,
  tsv tsvector generated always as (to_tsvector('simple', coalesce(name,'') || ' ' || coalesce(area,''))) stored
);
create index places_geom_idx on app.places using gist (geom);
create index places_name_trgm on app.places using gin (name gin_trgm_ops);
create index places_tsv_idx on app.places using gin (tsv);

create table app.posts (
  id uuid primary key default gen_random_uuid(),   -- random (v4) IDs only: no time inside (RV1-04)
  client_id uuid not null,
  author_id uuid not null references app.members(id) on delete cascade,
  place_id uuid not null references app.places(id),
  audience text not null check (audience in ('public','friends','list','picked','only_me')),
  list_id uuid references app.audience_lists(id) on delete set null,
  verdict text not null check (verdict in ('worth_it','mid','no')),
  price_bucket smallint check (price_bucket between 1 and 4),
  tags text[] not null default '{}',
  body text,
  pending_body text,                                -- an edit waiting for review (RV1-10)
  status text not null default 'scheduled' check (status in ('scheduled','live','held','removed','deleted')),
  publish_at timestamptz not null default now(),
  published_on date,                                -- Lagos date: the only time-like value shown
  day_rank bigint,                                  -- random order within a day (RV1-04)
  created_at timestamptz not null default now(),
  unique (author_id, client_id)
);
create index posts_author_order_idx on app.posts (author_id, published_on desc, day_rank desc) where status = 'live';
create index posts_place_order_idx on app.posts (place_id, published_on desc, day_rank desc) where status = 'live';
create index posts_due_idx on app.posts (publish_at) where status = 'scheduled';

create table app.post_audience (
  post_id uuid not null references app.posts(id) on delete cascade,
  member_id uuid not null references app.members(id) on delete cascade,
  source_list_id uuid,
  primary key (post_id, member_id)
);
create index post_audience_member_idx on app.post_audience (member_id, post_id);

create table app.post_photos (
  post_id uuid not null references app.posts(id) on delete cascade,
  photo_id uuid not null unique,
  position smallint not null default 1,
  primary key (post_id, photo_id)
);

-- Fan-out inbox for the Following feed: candidates only; every row is re-checked by RLS when read.
create table app.feed_items (
  member_id uuid not null references app.members(id) on delete cascade,
  post_id uuid not null references app.posts(id) on delete cascade,
  author_id uuid not null,
  published_on date not null,
  day_rank bigint not null,
  primary key (member_id, published_on, day_rank, post_id)
);

create table app.place_stats (
  place_id uuid primary key references app.places(id),
  people_count int not null,
  raters int not null,
  worth_weighted numeric not null,
  rater_weight numeric not null,
  price_median smallint,
  public_pin boolean not null,
  score numeric not null
  -- no refresh time stored or shown (RV1-03)
);

create table app.risky_terms (term text primary key);
create table app.moderation_items (id bigserial primary key, kind text not null, post_id uuid, created_at timestamptz not null default now());

create table private.secrets (name text not null, key_id text not null, secret bytea not null, active boolean not null default true, primary key (name, key_id));

---------------------------------------------------------------------------
-- Helpers (owner-mode, fixed search_path). API roles may execute them because RLS policies call
-- them; the private schema itself is never exposed by the API.
---------------------------------------------------------------------------
create or replace function private.is_follower(viewer uuid, author uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.follows f where f.follower_id = viewer and f.followed_id = author)
$$;

-- Friends = both follow each other (FR-SOC-02), derived on read: two primary-key lookups.
create or replace function private.is_friend(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.follows f where f.follower_id = a and f.followed_id = b)
     and exists (select 1 from app.follows f where f.follower_id = b and f.followed_id = a)
$$;

create or replace function private.blocked_between(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.block_pairs bp where bp.a_id = a and bp.b_id = b)
$$;

create or replace function private.in_audience(p uuid, viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.post_audience pa where pa.post_id = p and pa.member_id = viewer)
$$;

create or replace function private.member_public_active(m uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.members x where x.id = m and x.status = 'active' and not x.is_private)
$$;

create or replace function private.member_active(m uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.members x where x.id = m and x.status = 'active')
$$;

-- A place is visible when live; a pending place only to its adder and the adder's friends (FR-PLC-07).
create or replace function private.place_visible(pl uuid, viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.places x where x.id = pl and (
    x.status = 'live'
    or (x.status = 'pending' and viewer is not null and (x.added_by = viewer or private.is_friend(x.added_by, viewer)))))
$$;

create or replace function private.place_live(pl uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.places x where x.id = pl and x.status = 'live')
$$;

-- The public projection: public post, live, by a public active account, at a live place (P5, RV1-01).
create or replace function private.post_is_public(aud text, st text, author uuid, pl uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select aud = 'public' and st = 'live' and private.member_public_active(author) and private.place_live(pl)
$$;

-- THE visibility rule (architecture section 7.1): one function, used by RLS and by the photo signer.
create or replace function private.can_view(viewer uuid, pid uuid, author uuid, aud text, st text, pl uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select case
    when viewer is not null and viewer = author then st <> 'deleted'
    when st <> 'live' then false
    when viewer is null then private.post_is_public(aud, st, author, pl)
    when not private.member_active(author) then false
    when private.blocked_between(viewer, author) then false
    when not private.place_visible(pl, viewer) then false
    when aud = 'public' then private.member_public_active(author) or private.is_follower(viewer, author)
    when aud = 'friends' then private.is_friend(viewer, author)
    when aud in ('list','picked') then private.in_audience(pid, viewer) and private.is_friend(viewer, author)
    else false
  end
$$;

-- Same rule by post ID, for callers that hold only an ID (signer, notifications).
create or replace function private.can_view_post(pid uuid, viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select private.can_view(viewer, p.id, p.author_id, p.audience, p.status, p.place_id)
                   from app.posts p where p.id = pid), false)
$$;

---------------------------------------------------------------------------
-- Permission rules
---------------------------------------------------------------------------
alter table app.posts enable row level security;
alter table app.post_audience enable row level security;
alter table app.post_photos enable row level security;
alter table app.feed_items enable row level security;
alter table app.members enable row level security;
alter table app.follows enable row level security;
alter table app.block_pairs enable row level security;
alter table app.audience_lists enable row level security;
alter table app.audience_list_members enable row level security;
alter table app.places enable row level security;
alter table app.place_stats enable row level security;
alter table app.risky_terms enable row level security;
alter table app.moderation_items enable row level security;

create policy posts_read on app.posts for select to anon, authenticated using (
  private.can_view((select auth.uid()), id, author_id, audience, status, place_id));
create policy photos_read on app.post_photos for select to anon, authenticated using (
  exists (select 1 from app.posts p where p.id = post_id));   -- through posts RLS
create policy feed_own on app.feed_items for select to authenticated using (member_id = (select auth.uid()));
create policy pa_own on app.post_audience for select to authenticated using (member_id = (select auth.uid()));
create policy members_read on app.members for select to anon, authenticated using (status = 'active' or id = (select auth.uid()));
create policy places_read on app.places for select to anon, authenticated using (private.place_visible(id, (select auth.uid())));
create policy stats_read on app.place_stats for select to anon, authenticated using (true);
create policy lists_own on app.audience_lists for select to authenticated using (owner_id = (select auth.uid()));
create policy alm_own on app.audience_list_members for select to authenticated using (
  exists (select 1 from app.audience_lists l where l.id = list_id and l.owner_id = (select auth.uid())));
-- Own relationships only; without these, caller-rights functions joining follows return nothing.
create policy follows_own on app.follows for select to authenticated using (
  follower_id = (select auth.uid()) or followed_id = (select auth.uid()));
create policy follows_insert_own on app.follows for insert to authenticated with check (follower_id = (select auth.uid()));
create policy follows_delete_own on app.follows for delete to authenticated using (follower_id = (select auth.uid()));
-- Only the blocker sees a block row; the blocked member never learns it (FR-SOC-06).
create policy blocks_own on app.block_pairs for select to authenticated using (blocker_id = (select auth.uid()) and a_id = (select auth.uid()));

grant usage on schema app, private, api, auth to anon, authenticated;
grant select on all tables in schema app to anon, authenticated;
grant insert, delete on app.follows to authenticated;

---------------------------------------------------------------------------
-- Triggers
---------------------------------------------------------------------------
-- A friendship ended (a follow is deleted while the reverse exists): drop list membership and every
-- list or pick snapshot between the two (FR-AUD-04). No locks here, so bulk deletes stay safe.
create or replace function private.follows_deleted() returns trigger language plpgsql security definer set search_path = '' as $$
declare a uuid := old.follower_id; b uuid := old.followed_id;
begin
  if exists (select 1 from app.follows f where f.follower_id = b and f.followed_id = a) then
    delete from app.audience_list_members alm using app.audience_lists l
      where alm.list_id = l.id and ((l.owner_id = a and alm.member_id = b) or (l.owner_id = b and alm.member_id = a));
    delete from app.post_audience pa using app.posts p
      where pa.post_id = p.id and ((p.author_id = a and pa.member_id = b) or (p.author_id = b and pa.member_id = a));
  end if;
  -- The unfollower's inbox drops that author's posts.
  delete from app.feed_items fi where fi.member_id = a and fi.author_id = b;
  return null;
end $$;
create trigger follows_deleted after delete on app.follows for each row execute function private.follows_deleted();

-- A new follow backfills the newest 20 posts of that author into the follower's inbox.
create or replace function private.follows_inserted() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into app.feed_items (member_id, post_id, author_id, published_on, day_rank)
  select new.follower_id, p.id, p.author_id, p.published_on, p.day_rank
  from app.posts p where p.author_id = new.followed_id and p.status = 'live'
  order by p.published_on desc, p.day_rank desc limit 20
  on conflict do nothing;
  return null;
end $$;
create trigger follows_inserted after insert on app.follows for each row execute function private.follows_inserted();

create or replace function private.list_member_removed() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from app.post_audience pa where pa.source_list_id = old.list_id and pa.member_id = old.member_id;
  return null;
end $$;
create trigger list_member_removed after delete on app.audience_list_members for each row execute function private.list_member_removed();

create or replace function private.list_member_check() returns trigger language plpgsql security definer set search_path = '' as $$
declare owner uuid;
begin
  select l.owner_id into owner from app.audience_lists l where l.id = new.list_id;
  if not private.is_friend(owner, new.member_id) then raise exception 'only friends can be on a list'; end if;
  return new;
end $$;
create trigger list_member_check before insert on app.audience_list_members for each row execute function private.list_member_check();

create or replace function private.post_audience_check() returns trigger language plpgsql security definer set search_path = '' as $$
declare author uuid;
begin
  select p.author_id into author from app.posts p where p.id = new.post_id;
  if not private.is_friend(author, new.member_id) then raise exception 'audience must be friends'; end if;
  return new;
end $$;
create trigger post_audience_check before insert on app.post_audience for each row execute function private.post_audience_check();

-- Risky words on every text write (FR-POST-06, RV1-10): a new post is held; an edit to a live post
-- is parked in pending_body while the old text stays up.
create or replace function private.risky(t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select t is not null and exists (
    select 1 from app.risky_terms r
    where regexp_replace(lower(t), '[^a-z0-9 ]', '', 'g') ~ ('\m' || r.term || '\M'))
$$;

create or replace function private.posts_text_check() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if private.risky(new.body) then
      new.status := 'held';
      insert into app.moderation_items (kind, post_id) values ('risky_words', new.id);
    end if;
  elsif new.body is distinct from old.body and private.risky(new.body) then
    if old.status = 'live' then
      new.pending_body := new.body; new.body := old.body;
      insert into app.moderation_items (kind, post_id) values ('risky_edit', new.id);
    else
      new.status := 'held';
      insert into app.moderation_items (kind, post_id) values ('risky_words', new.id);
    end if;
  end if;
  return new;
end $$;
create trigger posts_text_check before insert or update of body on app.posts for each row execute function private.posts_text_check();

---------------------------------------------------------------------------
-- Owner-mode operations (jobs, moderation)
---------------------------------------------------------------------------
create or replace function private.block(blocker uuid, target uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into app.block_pairs values (blocker, target, blocker), (target, blocker, blocker) on conflict do nothing;
  delete from app.follows where (follower_id = blocker and followed_id = target) or (follower_id = target and followed_id = blocker);
end $$;

-- Publish due posts: Lagos date plus a random within-day rank (no clock in the order, RV1-04), then
-- fan out inbox rows to followers (the real system does this through a queue for big accounts).
create or replace function private.publish_due_posts() returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  with due as (
    select id from app.posts where status = 'scheduled' and publish_at <= now()
    order by publish_at for update skip locked
  ), done as (
    update app.posts p set status = 'live',
      published_on = (now() at time zone 'Africa/Lagos')::date,
      day_rank = (random() * 9e15)::bigint
    from due where p.id = due.id
    returning p.id, p.author_id, p.published_on, p.day_rank
  ), fan as (
    insert into app.feed_items (member_id, post_id, author_id, published_on, day_rank)
    select f.follower_id, d.id, d.author_id, d.published_on, d.day_rank
    from done d join app.follows f on f.followed_id = d.author_id
    on conflict do nothing
    returning 1
  )
  select count(*) into n from done;
  return n;
end $$;

-- Totals from every audience (FR-PLC-04), live places only; public_pin needs a public post (FR-MAP-03).
create or replace function private.refresh_place_stats() returns int
language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  insert into app.place_stats as s (place_id, people_count, raters, worth_weighted, rater_weight, price_median, public_pin, score)
  select p.place_id,
         count(distinct p.author_id),
         count(distinct p.author_id),
         sum(case when p.verdict = 'worth_it' then w.weight else 0 end),
         sum(w.weight),
         percentile_disc(0.5) within group (order by p.price_bucket) filter (where p.price_bucket is not null),
         bool_or(p.audience = 'public' and not m.is_private),
         ((sum(case when p.verdict = 'worth_it' then w.weight else 0 end) + 1.8) / (sum(w.weight) + 3))
           * ln(1 + count(distinct p.author_id))
  from app.posts p
  join app.members m on m.id = p.author_id and m.status = 'active'
  join app.places pl on pl.id = p.place_id and pl.status = 'live'
  cross join lateral (select case when m.created_at > now() - interval '14 days' then 0.5 else 1.0 end as weight) w
  where p.status = 'live'
  group by p.place_id
  on conflict (place_id) do update set people_count = excluded.people_count, raters = excluded.raters,
    worth_weighted = excluded.worth_weighted, rater_weight = excluded.rater_weight, price_median = excluded.price_median,
    public_pin = excluded.public_pin, score = excluded.score;
  get diagnostics n = row_count;
  -- Places with no counted posts any more (all deleted, author gone private or banned, place not live).
  update app.place_stats s set public_pin = false, people_count = 0, raters = 0, worth_weighted = 0, rater_weight = 0
    where not exists (select 1 from app.posts p join app.members m on m.id = p.author_id and m.status = 'active'
                      join app.places pl on pl.id = p.place_id and pl.status = 'live'
                      where p.place_id = s.place_id and p.status = 'live');
  return n;
end $$;

---------------------------------------------------------------------------
-- Signed photo links, tickets, receipts, cursors
---------------------------------------------------------------------------
create or replace function private.b64url(b bytea) returns text language sql immutable as $$
  select translate(rtrim(encode(b, 'base64'), '='), E'+/\n', '-_')
$$;
create or replace function private.b64url_decode(t text) returns bytea language sql immutable as $$
  select decode(translate(t, '-_', '+/') || repeat('=', (4 - length(t) % 4) % 4), 'base64')
$$;

-- One rule for every photo (RV1-08): valid to the end of the next 30-minute window (30-60 minutes),
-- identical for every viewer in a window so caches work. Signs only after the visibility rule passes.
create or replace function private.photo_url(pid uuid, photo uuid, size text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare k record; e bigint;
begin
  if size not in ('s','l') then raise exception 'bad size'; end if;
  if not exists (select 1 from app.post_photos pp where pp.post_id = pid and pp.photo_id = photo) then
    raise exception 'photo not in post';
  end if;
  if not private.can_view_post(pid, auth.uid()) then raise exception 'not visible'; end if;
  select key_id, secret into k from private.secrets where name = 'photo_link' and active order by key_id desc limit 1;
  e := (floor(extract(epoch from now()) / 1800) * 1800 + 3600)::bigint;
  return 'https://img.example/v1/' || photo || '/' || size || '?e=' || e || '&k=' || k.key_id || '&s='
    || private.b64url(public.hmac(convert_to(photo::text || '/' || size || '/' || e || '/' || k.key_id, 'UTF8'), k.secret, 'sha256'));
end $$;

create or replace function private.upload_ticket(photo uuid, owner uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare k record; payload text;
begin
  select key_id, secret into k from private.secrets where name = 'upload_ticket' and active order by key_id desc limit 1;
  payload := photo || '|' || owner || '|' || (extract(epoch from now())::bigint + 600) || '|3145728|' || k.key_id;
  return private.b64url(convert_to(payload, 'UTF8')) || '.' || private.b64url(public.hmac(convert_to(payload, 'UTF8'), k.secret, 'sha256'));
end $$;

create or replace function private.verify_receipt(receipt text, caller uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare k record; parts text[]; payload text; fields text[]; sig text;
begin
  parts := string_to_array(receipt, '.');
  if array_length(parts, 1) <> 2 then raise exception 'bad receipt'; end if;
  payload := convert_from(private.b64url_decode(parts[1]), 'UTF8');
  fields := string_to_array(payload, '|');
  select key_id, secret into k from private.secrets where name = 'upload_receipt' and key_id = fields[6];
  if k is null then raise exception 'unknown key'; end if;
  sig := private.b64url(public.hmac(convert_to(payload, 'UTF8'), k.secret, 'sha256'));
  if sig <> parts[2] then raise exception 'bad signature'; end if;
  if fields[2]::uuid <> caller then raise exception 'not your photo'; end if;
  if fields[5]::bigint < extract(epoch from now()) then raise exception 'receipt expired'; end if;
  return fields[1]::uuid;
end $$;

-- Opaque cursors (RV1-04): AES-encrypted (date, rank) with a random pad; nothing readable by the client.
create or replace function private.cursor_encode(d date, r bigint) returns text
language plpgsql stable security definer set search_path = '' as $$
declare k bytea;
begin
  select secret into k from private.secrets where name = 'cursor' and active order by key_id desc limit 1;
  return private.b64url(public.encrypt(convert_to(d::text || '|' || r::text || '|' || gen_random_uuid(), 'UTF8'), k, 'aes'));
end $$;
create or replace function private.cursor_decode(c text, out d date, out r bigint)
language plpgsql stable security definer set search_path = '' as $$
declare k bytea; parts text[];
begin
  select secret into k from private.secrets where name = 'cursor' and active order by key_id desc limit 1;
  parts := string_to_array(convert_from(public.decrypt(private.b64url_decode(c), k, 'aes'), 'UTF8'), '|');
  d := parts[1]::date; r := parts[2]::bigint;
end $$;

---------------------------------------------------------------------------
-- API functions (caller's permissions, so RLS applies)
---------------------------------------------------------------------------
-- Following feed: walk the member's inbox newest first; RLS on posts re-checks every candidate.
create or replace function api.get_following_feed(cursor text default null, lim int default 20)
returns table (post_id uuid, author_id uuid, place_id uuid, verdict text, published_on date, next_cursor text)
language plpgsql stable security invoker set search_path = public as $$
declare cd date; cr bigint; n int := least(greatest(lim, 1), 50);
begin
  if cursor is not null then select d, r into cd, cr from private.cursor_decode(cursor); end if;
  return query
  with page as (
    select p.id, p.author_id, p.place_id, p.verdict, fi.published_on, fi.day_rank
    from app.feed_items fi
    join app.posts p on p.id = fi.post_id
    where fi.member_id = auth.uid()
      and (cd is null or (fi.published_on, fi.day_rank) < (cd, cr))
    order by fi.published_on desc, fi.day_rank desc
    limit n
  )
  select page.id, page.author_id, page.place_id, page.verdict, page.published_on,
         case when row_number() over w = count(*) over () and count(*) over () = n
              then private.cursor_encode(page.published_on, page.day_rank) end
  from page window w as (order by page.published_on desc, page.day_rank desc)
  order by page.published_on desc, page.day_rank desc;
end $$;

create or replace function api.get_place_posts(pl uuid, lim int default 20)
returns table (post_id uuid, author_id uuid, verdict text, published_on date)
language sql stable security invoker set search_path = public as $$
  select p.id, p.author_id, p.verdict, p.published_on
  from app.posts p
  where p.place_id = pl and p.status = 'live'
  order by p.published_on desc, p.day_rank desc
  limit least(lim, 50)
$$;

create or replace function api.people_you_follow_went(pl uuid)
returns table (author_id uuid, is_friend boolean)
language sql stable security invoker set search_path = public as $$
  select distinct p.author_id, private.is_friend(auth.uid(), p.author_id)
  from app.posts p
  join app.follows f on f.followed_id = p.author_id and f.follower_id = auth.uid()
  where p.place_id = pl and p.status = 'live'
  order by 2 desc
  limit 20
$$;

-- Pins: shared by every viewer, so they carry no photo, no username, nothing attributable (RV1-09).
create or replace function api.get_pins_tile(z int, x int, y int, lim int default 150)
returns table (public_id text, lng double precision, lat double precision, category text, worth_pct int, people int, price smallint)
language sql stable security invoker set search_path = public as $$
  with b as (select ST_Transform(ST_TileEnvelope(z, x, y), 4326) as env)
  select pl.public_id, ST_X(pl.geom::geometry), ST_Y(pl.geom::geometry), pl.category,
         case when s.raters >= 3 then round(100 * s.worth_weighted / nullif(s.rater_weight, 0))::int end,
         case when s.people_count >= 3 then s.people_count end,
         case when s.raters >= 3 then s.price_median end
  from app.place_stats s
  join app.places pl on pl.id = s.place_id and pl.status = 'live'
  cross join b
  where s.public_pin and pl.geom::geometry && b.env
  order by s.score desc
  limit least(lim, 300)
$$;

-- Preview card photo: chosen per viewer at tap time under RLS (blocks, privacy, pending places apply).
create or replace function api.get_place_preview(pl uuid)
returns table (best_post_id uuid, best_photo_url text)
language sql stable security invoker set search_path = public as $$
  select p.id, private.photo_url(p.id, ph.photo_id, 's')
  from app.posts p
  join app.post_photos ph on ph.post_id = p.id and ph.position = 1
  where p.place_id = pl and p.status = 'live'
  order by (p.audience = 'public') desc, p.published_on desc, p.day_rank desc
  limit 1
$$;

create or replace function api.search_with_filters(areas text[], categories text[], max_price smallint, keywords text, lim int default 20)
returns table (public_id text, name text, area text, category text, rank real)
language sql stable security invoker set search_path = public as $$
  select pl.public_id, pl.name, pl.area, pl.category,
         (case when keywords is null then 0 else ts_rank(pl.tsv, websearch_to_tsquery('simple', keywords)) end
          + coalesce(s.score, 0)::real / 10)::real
  from app.places pl
  join app.place_stats s on s.place_id = pl.id and s.public_pin
  where pl.status = 'live'
    and (areas is null or pl.area = any(areas))
    and (categories is null or pl.category = any(categories))
    and (max_price is null or s.price_median <= max_price)
    and (keywords is null or pl.tsv @@ websearch_to_tsquery('simple', keywords) or pl.name % keywords)
  order by 5 desc
  limit least(lim, 50)
$$;

-- Follow with one pair lock per call (serialises a pair's follow-back so "now friends" fires once).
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

-- Grants: API roles may run the API, and the helpers their RLS policies and API functions call...
grant execute on all functions in schema api to anon, authenticated;
grant execute on all functions in schema private to anon, authenticated;
-- ...but never the job, moderation and signing-key operations.
revoke execute on function private.block(uuid, uuid), private.publish_due_posts(), private.refresh_place_stats(),
  private.upload_ticket(uuid, uuid) from anon, authenticated;
