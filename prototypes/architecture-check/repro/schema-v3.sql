-- NOW architecture prototype v3: core schema, permission rules (RLS), helpers and API functions.
-- Throwaway evidence for docs/engineering/system-architecture.md. Not production code.
-- Runs on PGlite (PostgreSQL 18 + PostGIS) emulating Supabase's roles and auth.uid().
-- v2 (review pass 1): friendship and public-ness computed when read; posts at pending places never
--   public; one visibility rule for RLS and the photo signer; encrypted cursors and date-then-random
--   ordering; one 30-60 minute photo-link window; pins carry nothing attributable; risky words on edits;
--   Following feed from a fan-out inbox that only lists candidates.
-- v3 (review pass 2): any ended follow cleans list and snapshot rows (RV2-01); one publish path, each post
--   isolated so one failure can't stop the rest, snapshot built from current friends (RV2-02, RV2-08);
--   closed places stay visible (RV2-05); follow says "not_found" for blocks (RV2-06); API roles can run
--   only wrappers that use auth.uid(), never helpers that take any member ID (RV2-07); approved edits can be
--   released (RV2-09); a bulk flag instead of switching triggers off (RV2-13); authenticated cursors
--   (RV2-16); pins re-check for a public post when read (RV2-18).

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

-- Nothing new is executable by everyone by default (AD-03); grants at the end are explicit.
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
  id uuid primary key default gen_random_uuid(),   -- random (v4) IDs only: no time inside
  client_id uuid not null,
  author_id uuid not null references app.members(id) on delete cascade,
  place_id uuid not null references app.places(id),
  audience text not null check (audience in ('public','friends','list','picked','only_me')),
  list_id uuid references app.audience_lists(id) on delete set null,
  verdict text not null check (verdict in ('worth_it','mid','no')),
  price_bucket smallint check (price_bucket between 1 and 4),
  tags text[] not null default '{}',
  body text,
  pending_body text,                                -- an edit waiting for review
  status text not null default 'scheduled' check (status in ('scheduled','live','held','removed','deleted')),
  hold_reason text,
  publish_at timestamptz not null default now(),
  published_on date,                                -- Lagos date: the only time-like value shown
  day_rank bigint,                                  -- random order within a day
  created_at timestamptz not null default now(),
  unique (author_id, client_id),
  constraint live_has_order check (status <> 'live' or (published_on is not null and day_rank is not null))
);
create index posts_author_order_idx on app.posts (author_id, published_on desc, day_rank desc) where status = 'live';
create index posts_place_order_idx on app.posts (place_id, published_on desc, day_rank desc) where status = 'live';
create index posts_place_public_idx on app.posts (place_id, published_on desc, day_rank desc) where status = 'live' and audience = 'public';
create index posts_due_idx on app.posts (publish_at) where status = 'scheduled';
create index posts_author_place_idx on app.posts (author_id, place_id) where status = 'live';

-- Who may see a list or picked post. Picks are written when posting; list snapshots when publishing.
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
);

create table app.risky_terms (term text primary key);
create table app.moderation_items (id bigserial primary key, kind text not null, post_id uuid, note text, created_at timestamptz not null default now());

create table private.secrets (name text not null, key_id text not null, secret bytea not null, active boolean not null default true, primary key (name, key_id));

---------------------------------------------------------------------------
-- Owner-only helpers: they take any member ID, so API roles never get to run them (RV2-07).
---------------------------------------------------------------------------
-- Bulk mode (imports, restores): honoured only outside member and guest sessions, and only for this
-- transaction or session; never by switching triggers off for everyone (RV2-13).
create or replace function private.bulk_mode() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(current_setting('now.bulk', true), '') = 'on'
     and coalesce(nullif(current_setting('role', true), ''), 'none') not in ('anon', 'authenticated')
$$;

create or replace function private.is_follower(viewer uuid, author uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.follows f where f.follower_id = viewer and f.followed_id = author)
$$;

-- Friends = both follow each other (FR-SOC-02), derived on read.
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

-- Place visibility: live and closed places for everyone (closed keeps members' history, RV2-05);
-- a pending place only for its adder and the adder's friends (FR-PLC-07). Merged places have no posts left.
create or replace function private.place_visible(pl uuid, viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.places x where x.id = pl and (
    x.status in ('live', 'closed')
    or (x.status = 'pending' and viewer is not null and (x.added_by = viewer or private.is_friend(x.added_by, viewer)))))
$$;

create or replace function private.place_public(pl uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from app.places x where x.id = pl and x.status in ('live', 'closed'))
$$;

-- The public projection: public post, live, by a public active account, at a live or closed place.
create or replace function private.post_is_public(aud text, st text, author uuid, pl uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select aud = 'public' and st = 'live' and private.member_public_active(author) and private.place_public(pl)
$$;

-- THE visibility rule (architecture section 7.1).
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

create or replace function private.can_view_post(pid uuid, viewer uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select private.can_view(viewer, p.id, p.author_id, p.audience, p.status, p.place_id)
                   from app.posts p where p.id = pid), false)
$$;

---------------------------------------------------------------------------
-- Wrappers API roles may run: no member-ID parameter; the viewer is always auth.uid() (RV2-07).
---------------------------------------------------------------------------
-- Used by the posts policy: takes the row's own columns, decides for the caller only.
create or replace function private.rls_can_view(pid uuid, author uuid, aud text, st text, pl uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.can_view(auth.uid(), pid, author, aud, st, pl)
$$;

-- "Am I friends with this member?": the caller's own relationship only.
create or replace function private.rls_friend_of_me(other uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and private.is_friend(auth.uid(), other)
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
  private.rls_can_view(id, author_id, audience, status, place_id));
create policy photos_read on app.post_photos for select to anon, authenticated using (
  exists (select 1 from app.posts p where p.id = post_id));   -- through posts RLS
create policy feed_own on app.feed_items for select to authenticated using (member_id = (select auth.uid()));
create policy pa_own on app.post_audience for select to authenticated using (member_id = (select auth.uid()));
create policy members_read on app.members for select to anon, authenticated using (status = 'active' or id = (select auth.uid()));
-- Inline so live places cost nothing extra per row; must match private.place_visible (tested).
create policy places_read on app.places for select to anon, authenticated using (
  status in ('live', 'closed')
  or (status = 'pending' and added_by is not null and (select auth.uid()) is not null
      and (added_by = (select auth.uid()) or private.rls_friend_of_me(added_by))));
create policy stats_read on app.place_stats for select to anon, authenticated using (true);
create policy lists_own on app.audience_lists for select to authenticated using (owner_id = (select auth.uid()));
create policy alm_own on app.audience_list_members for select to authenticated using (
  exists (select 1 from app.audience_lists l where l.id = list_id and l.owner_id = (select auth.uid())));
create policy follows_own on app.follows for select to authenticated using (
  follower_id = (select auth.uid()) or followed_id = (select auth.uid()));
create policy follows_delete_own on app.follows for delete to authenticated using (follower_id = (select auth.uid()));
create policy blocks_own on app.block_pairs for select to authenticated using (blocker_id = (select auth.uid()) and a_id = (select auth.uid()));

grant usage on schema app, private, api, auth to anon, authenticated;
grant select on all tables in schema app to anon, authenticated;
grant delete on app.follows to authenticated;

---------------------------------------------------------------------------
-- Triggers
---------------------------------------------------------------------------
-- Any ended follow means the two are no longer friends (friendship needs both directions), so list rows
-- and snapshot rows between them go, unconditionally (RV2-01: blocks delete both follows in one statement,
-- so "is the reverse follow still there?" was already false and the clean-up was skipped). Lists hold
-- friends only, so for non-friends this deletes nothing.
create or replace function private.follows_deleted() returns trigger language plpgsql security definer set search_path = '' as $$
declare a uuid := old.follower_id; b uuid := old.followed_id;
begin
  if private.bulk_mode() then return null; end if;
  delete from app.audience_list_members alm using app.audience_lists l
    where alm.list_id = l.id and ((l.owner_id = a and alm.member_id = b) or (l.owner_id = b and alm.member_id = a));
  delete from app.post_audience pa using app.posts p
    where pa.post_id = p.id and ((p.author_id = a and pa.member_id = b) or (p.author_id = b and pa.member_id = a));
  delete from app.feed_items fi where fi.member_id = a and fi.author_id = b;
  return null;
end $$;
create trigger follows_deleted after delete on app.follows for each row execute function private.follows_deleted();

-- A new follow backfills the newest 20 posts of that author into the follower's inbox.
create or replace function private.follows_inserted() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if private.bulk_mode() then return null; end if;
  insert into app.feed_items (member_id, post_id, author_id, published_on, day_rank)
  select new.follower_id, p.id, p.author_id, p.published_on, p.day_rank
  from app.posts p where p.author_id = new.followed_id and p.status = 'live'
  order by p.published_on desc, p.day_rank desc limit 20
  on conflict do nothing;
  return null;
end $$;
create trigger follows_inserted after insert on app.follows for each row execute function private.follows_inserted();

-- Removing someone from a list, or deleting the list, ends their access to posts shared with it (FR-AUD-04).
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

-- Risky words on every text write (FR-POST-06). A new post is held; an edit to a live post is parked in
-- pending_body while the old text stays up. An edit a moderator approved passes (RV2-09).
create or replace function private.risky(t text) returns boolean
language sql stable security definer set search_path = '' as $$
  select t is not null and exists (
    select 1 from app.risky_terms r
    where regexp_replace(lower(t), '[^a-z0-9 ]', '', 'g') ~ ('\m' || r.term || '\M'))
$$;

create or replace function private.posts_text_check() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if coalesce(current_setting('now.reviewed', true), '') = new.id::text then return new; end if;
  if tg_op = 'INSERT' then
    if private.risky(new.body) then
      new.status := 'held'; new.hold_reason := 'risky_words';
      insert into app.moderation_items (kind, post_id) values ('risky_words', new.id);
    end if;
  elsif new.body is distinct from old.body and private.risky(new.body) then
    if old.status = 'live' then
      new.pending_body := new.body; new.body := old.body;
      insert into app.moderation_items (kind, post_id) values ('risky_edit', new.id);
    else
      new.status := 'held'; new.hold_reason := 'risky_words';
      insert into app.moderation_items (kind, post_id) values ('risky_words', new.id);
    end if;
  end if;
  return new;
end $$;
create trigger posts_10_text_check before insert or update of body on app.posts for each row execute function private.posts_text_check();

-- One publish path (RV2-08): a post becomes live only inside private.publish_post (or a bulk session).
create or replace function private.posts_live_guard() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'live' and (tg_op = 'INSERT' or old.status is distinct from 'live')
     and coalesce(current_setting('now.publishing', true), '') <> new.id::text
     and not private.bulk_mode() then
    raise exception 'posts go live only through the publish step';
  end if;
  if new.status = 'live' and (new.published_on is null or new.day_rank is null) then
    new.published_on := coalesce(new.published_on, (now() at time zone 'Africa/Lagos')::date);
    new.day_rank := coalesce(new.day_rank, (random() * 9e15)::bigint);
  end if;
  return new;
end $$;
create trigger posts_20_live_guard before insert or update of status on app.posts for each row execute function private.posts_live_guard();

---------------------------------------------------------------------------
-- Owner-mode operations (jobs, moderation); in production staff reach them through admin_api
---------------------------------------------------------------------------
create or replace function private.block(blocker uuid, target uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  insert into app.block_pairs values (blocker, target, blocker), (target, blocker, blocker) on conflict do nothing;
  delete from app.follows where (follower_id = blocker and followed_id = target) or (follower_id = target and followed_id = blocker);
end $$;

create or replace function private.unblock(blocker uuid, target uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from app.block_pairs where blocker_id = blocker and ((a_id = blocker and b_id = target) or (a_id = target and b_id = blocker));
end $$;

-- THE publish step (RV2-02, RV2-08): date, random rank, list snapshot from current friends, inbox fan-out
-- to every follower (inbox rows are candidates only, RV2-20). Raises if the post can't be published.
create or replace function private.publish_post(pid uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare p app.posts;
begin
  select * into p from app.posts where id = pid for update;
  if p.id is null then raise exception 'no such post'; end if;
  if p.status not in ('scheduled', 'held') then raise exception 'post is %', p.status; end if;
  if p.audience = 'list' then
    if p.list_id is null then raise exception 'list_deleted'; end if;
    insert into app.post_audience (post_id, member_id, source_list_id)
      select p.id, alm.member_id, p.list_id from app.audience_list_members alm
      where alm.list_id = p.list_id and private.is_friend(p.author_id, alm.member_id)
      on conflict do nothing;
  elsif p.audience = 'picked' then
    delete from app.post_audience pa where pa.post_id = p.id and not private.is_friend(p.author_id, pa.member_id);
  end if;
  perform set_config('now.publishing', p.id::text, true);
  update app.posts set status = 'live', hold_reason = null,
    published_on = (now() at time zone 'Africa/Lagos')::date,
    day_rank = (random() * 9e15)::bigint
  where id = p.id;
  perform set_config('now.publishing', '', true);
  insert into app.feed_items (member_id, post_id, author_id, published_on, day_rank)
    select f.follower_id, p2.id, p2.author_id, p2.published_on, p2.day_rank
    from app.posts p2 join app.follows f on f.followed_id = p2.author_id
    where p2.id = p.id
    on conflict do nothing;
end $$;

-- Publish one post, or hold it with the reason; never lets one post stop the others (RV2-02).
create or replace function private.publish_or_hold(pid uuid) returns text
language plpgsql security definer set search_path = '' as $$
begin
  begin
    perform private.publish_post(pid);
    return 'live';
  exception when others then
    update app.posts set status = 'held', hold_reason = sqlerrm where id = pid and status <> 'live';
    insert into app.moderation_items (kind, post_id, note) values ('publish_failed', pid, sqlerrm);
    return 'held: ' || sqlerrm;
  end;
end $$;

create or replace function private.publish_due_posts() returns int
language plpgsql security definer set search_path = '' as $$
declare r record; n int := 0;
begin
  for r in select id from app.posts where status = 'scheduled' and publish_at <= now() order by publish_at limit 500
  loop
    if private.publish_or_hold(r.id) = 'live' then n := n + 1; end if;
  end loop;
  return n;
end $$;

-- A moderator clears a held post: through the same publish step (EC-76).
create or replace function private.clear_hold(pid uuid) returns text
language sql security definer set search_path = '' as $$
  select private.publish_or_hold(pid)
$$;

-- A moderator approves a held edit (RV2-09): the reviewed text goes live, logged.
create or replace function private.approve_edit(pid uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform set_config('now.reviewed', pid::text, true);
  update app.posts set body = pending_body, pending_body = null where id = pid and pending_body is not null;
  perform set_config('now.reviewed', '', true);
  insert into app.moderation_items (kind, post_id, note) values ('edit_approved', pid, 'approved by staff');
end $$;

-- Totals from every audience (FR-PLC-04) at live and closed places; pins only for live places.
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
         bool_or(p.audience = 'public' and not m.is_private and pl.status = 'live'),
         ((sum(case when p.verdict = 'worth_it' then w.weight else 0 end) + 1.8) / (sum(w.weight) + 3))
           * ln(1 + count(distinct p.author_id))
  from app.posts p
  join app.members m on m.id = p.author_id and m.status = 'active'
  join app.places pl on pl.id = p.place_id and pl.status in ('live', 'closed')
  cross join lateral (select case when m.created_at > now() - interval '14 days' then 0.5 else 1.0 end as weight) w
  where p.status = 'live'
  group by p.place_id
  on conflict (place_id) do update set people_count = excluded.people_count, raters = excluded.raters,
    worth_weighted = excluded.worth_weighted, rater_weight = excluded.rater_weight, price_median = excluded.price_median,
    public_pin = excluded.public_pin, score = excluded.score;
  get diagnostics n = row_count;
  update app.place_stats s set public_pin = false, people_count = 0, raters = 0, worth_weighted = 0, rater_weight = 0
    where not exists (select 1 from app.posts p join app.members m on m.id = p.author_id and m.status = 'active'
                      join app.places pl on pl.id = p.place_id and pl.status in ('live', 'closed')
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

-- One rule for every photo: valid to the end of the next 30-minute window (30-60 minutes), identical for
-- every viewer in a window. Signs only after the visibility rule passes for the caller.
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

-- Cursors (RV2-16): OpenPGP symmetric encryption (random session key and an integrity check), so a
-- cursor reveals nothing and any change to it is detected.
create or replace function private.cursor_encode(d date, r bigint) returns text
language plpgsql stable security definer set search_path = '' as $$
declare k bytea;
begin
  select secret into k from private.secrets where name = 'cursor' and active order by key_id desc limit 1;
  return private.b64url(public.pgp_sym_encrypt(d::text || '|' || r::text, encode(k, 'hex'), 'cipher-algo=aes256'));
end $$;
create or replace function private.cursor_decode(c text, out d date, out r bigint)
language plpgsql stable security definer set search_path = '' as $$
declare k bytea; parts text[];
begin
  select secret into k from private.secrets where name = 'cursor' and active order by key_id desc limit 1;
  parts := string_to_array(public.pgp_sym_decrypt(private.b64url_decode(c), encode(k, 'hex')), '|');
  d := parts[1]::date; r := parts[2]::bigint;
end $$;

---------------------------------------------------------------------------
-- API functions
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
  select f.followed_id, private.rls_friend_of_me(f.followed_id)
  from app.follows f
  where f.follower_id = auth.uid()
    and exists (select 1 from app.posts p
                where p.author_id = f.followed_id and p.place_id = pl and p.status = 'live')
  order by 2 desc
  limit 20
$$;

-- Pins: the same for every viewer, so they carry nothing attributable; owner-mode with an explicit
-- public-projection check when read, so a member going private drops their pin at once (RV2-18).
create or replace function api.get_pins_tile(z int, x int, y int, lim int default 150)
returns table (public_id text, lng double precision, lat double precision, category text, worth_pct int, people int, price smallint)
language sql stable security definer set search_path = public as $$
  with b as (select ST_Transform(ST_TileEnvelope(z, x, y), 4326) as env)
  select pl.public_id, ST_X(pl.geom::geometry), ST_Y(pl.geom::geometry), pl.category,
         case when s.raters >= 3 then round(100 * s.worth_weighted / nullif(s.rater_weight, 0))::int end,
         case when s.people_count >= 3 then s.people_count end,
         case when s.raters >= 3 then s.price_median end
  from app.place_stats s
  join app.places pl on pl.id = s.place_id and pl.status = 'live'
  cross join b
  where s.public_pin and pl.geom::geometry && b.env
    and exists (select 1 from app.posts p
                where p.place_id = pl.id and p.status = 'live' and p.audience = 'public'
                  and private.member_public_active(p.author_id))
  order by s.score desc
  limit least(greatest(lim, 1), 300)
$$;

-- Preview photo: chosen per viewer at tap time under RLS; walks the index newest-first, stops early.
create or replace function api.get_place_preview(pl uuid)
returns table (best_post_id uuid, best_photo_url text)
language sql stable security invoker set search_path = public as $$
  with best as (
    (select p.id from app.posts p where p.place_id = pl and p.status = 'live' and p.audience = 'public'
      order by p.published_on desc, p.day_rank desc limit 1)
    union all
    (select p.id from app.posts p where p.place_id = pl and p.status = 'live'
      order by p.published_on desc, p.day_rank desc limit 1)
    limit 1
  )
  select b.id, private.photo_url(b.id, ph.photo_id, 's')
  from best b join app.post_photos ph on ph.post_id = b.id and ph.position = 1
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

-- Follow: owner-mode, identity only from auth.uid(), one pair lock per call. A block, an unknown member
-- and an inactive member all give the same answer, so a blocked member can't tell (RV2-06).
create or replace function api.follow(target uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'sign in first'; end if;
  perform pg_advisory_xact_lock(hashtextextended(least(me::text, target::text) || greatest(me::text, target::text), 0));
  if target is null or target = me or not private.member_active(target) or private.blocked_between(me, target) then
    return 'not_found';
  end if;
  insert into app.follows (follower_id, followed_id) values (me, target) on conflict do nothing;
  if private.is_friend(me, target) then return 'now_friends'; end if;
  return 'following';
end $$;

-- Grants (AD-03): API roles run the API and the wrappers that decide for auth.uid() only. Helpers that
-- take any member ID, jobs and moderation operations stay owner-only.
grant execute on all functions in schema api to anon, authenticated;
grant execute on function private.rls_can_view(uuid, uuid, text, text, uuid), private.rls_friend_of_me(uuid),
  private.photo_url(uuid, uuid, text), private.cursor_encode(date, bigint), private.cursor_decode(text),
  private.b64url(bytea), private.b64url_decode(text)
  to anon, authenticated;
