// Query timings at about "Lagos launch" scale on the prototype. PGlite is PostgreSQL compiled to
// WebAssembly and single-threaded, so absolute numbers are pessimistic; compare them relatively.
import crypto from 'node:crypto';
import { openDb, loadPlaces, q, asMember, asGuest } from './lib.mjs';

const MEMBERS = Number(process.env.MEMBERS || 5000);
const POSTS = Number(process.env.POSTS || 60000);
const FOLLOWS_EACH = Number(process.env.FOLLOWS_EACH || 40);
const EXTRA_PLACES = Number(process.env.EXTRA_PLACES || 15000);

const db = await openDb();
const hex = (b) => `'\\x${b.toString('hex')}'::bytea`;
await db.exec(`insert into private.secrets (name, key_id, secret) values
  ('photo_link', 'k1', ${hex(crypto.randomBytes(32))}), ('cursor', 'c1', ${hex(crypto.randomBytes(32))});`);
const t = async (label, fn, runs = 5) => {
  await fn();
  const times = [];
  for (let i = 0; i < runs; i++) { const s = performance.now(); await fn(); times.push(performance.now() - s); }
  times.sort((a, b) => a - b);
  return { label, median_ms: +times[Math.floor(runs / 2)].toFixed(1), max_ms: +times[runs - 1].toFixed(1) };
};
const out = [];
const T0 = performance.now();

const real = loadPlaces(5000);
for (let i = 0; i < real.length; i += 400) {
  await db.exec(`insert into app.places (public_id, name, category, area, geom) values ${real.slice(i, i + 400).map((p, j) =>
    `(${q('r' + (i + j))}, ${q(p.name)}, ${q(p.category)}, ${q(p.area)}, ST_SetSRID(ST_MakePoint(${p.lon}, ${p.lat}), 4326)::geography)`).join(',')};`);
}
await db.exec(`insert into app.places (public_id, name, category, area, geom)
  select 's' || g, 'Spot ' || g || ' ' || (array['Grill','Lounge','Cafe','Suya','Beach Bar','Bistro','Kitchen','Rooftop'])[1 + (g % 8)],
         (array['eat','drinks','cafes','go_out','outdoors'])[1 + (g % 5)],
         (array['Yaba','Surulere','Ikeja','Ikoyi','Ajah','Victoria Island','Lekki Phase 1','Oniru'])[1 + (g % 8)],
         ST_SetSRID(ST_MakePoint(3.10 + random() * 0.60, 6.40 + random() * 0.30), 4326)::geography
  from generate_series(1, ${EXTRA_PLACES}) g;`);

await db.exec(`select set_config('now.bulk', 'on', false);`);
await db.exec(`insert into app.members (id, username, is_private, created_at)
  select gen_random_uuid(), 'user' || g, random() < 0.12, now() - (random() * interval '120 days') from generate_series(1, ${MEMBERS}) g;`);
await db.exec(`create temp table mids as select row_number() over () as n, id from app.members;`);
// Posts first, so the follow trigger's inbox backfill has work to do, as in real life.
await db.exec(`create temp table pids as select row_number() over () as n, id from app.places;`);
const nPlaces = (await db.query('select count(*)::int c from pids')).rows[0].c;
await db.exec(`insert into app.posts (client_id, author_id, place_id, audience, verdict, price_bucket, status, published_on, day_rank, created_at)
  select gen_random_uuid(), m.id, p.id, x.aud, x.verdict, x.price, 'live', (x.created at time zone 'Africa/Lagos')::date,
         (random() * 9e15)::bigint, x.created
  from (
    select 1 + floor(power(random(), 1.5) * ${MEMBERS})::int mi, 1 + floor(power(random(), 3.0) * ${nPlaces})::int pi,
      (array['public','public','public','public','friends','friends','picked','only_me'])[1 + floor(random() * 8)::int] aud,
      (array['worth_it','worth_it','mid','no'])[1 + floor(random() * 4)::int] verdict,
      case when random() < 0.6 then 1 + floor(random() * 4)::int end price,
      now() - (random() * interval '90 days') created
    from generate_series(1, ${POSTS})
  ) x join mids m on m.n = x.mi join pids p on p.n = x.pi;
  insert into app.post_photos (post_id, photo_id, position) select id, gen_random_uuid(), 1 from app.posts;`);
const tf = performance.now();
// Bulk load in "bulk mode" (honoured only outside member sessions): per-row trigger work is skipped and
// inboxes are built set-based afterwards (newest 200 each).
await db.exec(`insert into app.follows (follower_id, followed_id)
  select a.id, b.id from (
    select 1 + floor(random() * ${MEMBERS})::int fi, 1 + floor(power(random(), 2.0) * ${MEMBERS})::int ti
    from generate_series(1, ${MEMBERS * FOLLOWS_EACH})
  ) x join mids a on a.n = x.fi join mids b on b.n = x.ti
  where a.id <> b.id on conflict do nothing;`);
await db.exec(`insert into app.follows (follower_id, followed_id)
  select f.followed_id, f.follower_id from app.follows f where random() < 0.35 on conflict do nothing;`);
await db.exec(`insert into app.feed_items (member_id, post_id, author_id, published_on, day_rank)
  select member_id, post_id, author_id, published_on, day_rank from (
    select f.follower_id member_id, p.id post_id, p.author_id, p.published_on, p.day_rank,
           row_number() over (partition by f.follower_id order by p.published_on desc, p.day_rank desc) rn
    from app.follows f join app.posts p on p.author_id = f.followed_id and p.status = 'live') x
  where rn <= 200;`);
const followSecs = ((performance.now() - tf) / 1000).toFixed(1);
await db.exec(`insert into app.post_audience (post_id, member_id)
  select p.id, f.friend_id from app.posts p
  cross join lateral (select f1.followed_id as friend_id from app.follows f1
    where f1.follower_id = p.author_id
      and exists (select 1 from app.follows f2 where f2.follower_id = f1.followed_id and f2.followed_id = p.author_id) limit 3) f
  where p.audience = 'picked' on conflict do nothing;`);
await db.exec(`select set_config('now.bulk', '', false);`);
await db.exec('analyze;');
const setupSecs = ((performance.now() - T0) / 1000).toFixed(1);

const counts = (await db.query(`select (select count(*) from app.members)::int members, (select count(*) from app.follows)::int follows,
  (select count(*) from app.posts)::int posts, (select count(*) from app.places)::int places,
  (select count(*) from app.feed_items)::int inbox_rows, (select count(*) from app.post_audience)::int snapshot_rows`)).rows[0];

out.push(await t('refresh_place_stats (all places)', () => db.query('select private.refresh_place_stats()'), 3));
const heavy = (await db.query(`select follower_id id, count(*)::int n from app.follows group by 1 order by 2 desc limit 1`)).rows[0];
const typical = (await db.query(`select follower_id id from app.follows group by 1 order by count(*) limit 1 offset ${Math.floor(MEMBERS / 2)}`)).rows[0];
const busy = (await db.query(`select place_id id, count(*)::int n from app.posts group by 1 order by 2 desc limit 1`)).rows[0];
const tile = (z) => { const n = 2 ** z, lon = 3.47, lat = 6.44, r = (lat * Math.PI) / 180;
  return [z, Math.floor(((lon + 180) / 360) * n), Math.floor(((1 - Math.log(Math.tan(r) + 1 / Math.cos(r)) / Math.PI) / 2) * n)]; };

out.push(await asGuest(db, () => t('guest: get_pins_tile z13 (Lekki)', () => db.query(`select * from api.get_pins_tile(${tile(13).join(',')})`))));
out.push(await asGuest(db, () => t('guest: get_pins_tile z11 (most of Lagos)', () => db.query(`select * from api.get_pins_tile(${tile(11).join(',')})`))));
out.push(await asMember(db, heavy.id, () => t(`heavy member (follows ${heavy.n}): Following feed page 1 (inbox)`, () => db.query('select * from api.get_following_feed()'))));
out.push(await asMember(db, heavy.id, () => t('heavy member: Following feed page 2 (encrypted cursor)', async () => {
  const p1 = await db.query('select next_cursor from api.get_following_feed() where next_cursor is not null');
  await db.query(`select * from api.get_following_feed(${q(p1.rows[0].next_cursor)})`);
})));
out.push(await asMember(db, typical.id, () => t('typical member: Following feed page 1 (inbox)', () => db.query('select * from api.get_following_feed()'))));
out.push(await asMember(db, heavy.id, () => t('heavy member: old pull-style feed query, for comparison', () => db.query(`select p.id from app.follows f
  join app.posts p on p.author_id = f.followed_id and p.status = 'live'
  where f.follower_id = auth.uid() order by p.published_on desc, p.day_rank desc limit 20`), 3)));
out.push(await asMember(db, typical.id, () => t(`busiest place (${busy.n} posts): place posts page`, () => db.query(`select * from api.get_place_posts(${q(busy.id)})`))));
out.push(await asGuest(db, () => t('guest: busiest place preview (photo signed after RLS)', () => db.query(`select * from api.get_place_preview(${q(busy.id)})`))));
out.push(await asMember(db, typical.id, () => t('member: busiest place preview', () => db.query(`select * from api.get_place_preview(${q(busy.id)})`))));
out.push(await asMember(db, heavy.id, () => t('heavy member: people you follow went (busiest place)', () => db.query(`select * from api.people_you_follow_went(${q(busy.id)})`))));
out.push(await asMember(db, typical.id, () => t('search: area + category + keyword', () =>
  db.query(`select * from api.search_with_filters(array['Lekki Phase 1'], array['eat','drinks'], 3::smallint, 'grill')`))));
out.push(await asMember(db, typical.id, () => t('search: keyword only, with a typo ("suya spto")', () =>
  db.query(`select * from api.search_with_filters(null, null, null, 'suya spto')`))));

await db.exec(`update app.posts set status = 'scheduled', publish_at = now() - interval '1 minute', published_on = null, day_rank = null
  where id in (select id from app.posts order by random() limit 500);`);
const before = (await db.query('select count(*)::int c from app.feed_items')).rows[0].c;
{ const s0 = performance.now(); await db.query('select private.publish_due_posts()');
  out.push({ label: 'publish_due_posts: 500 due posts incl. inbox fan-out (single run)', ms: +(performance.now() - s0).toFixed(1) }); }
const fanned = (await db.query('select count(*)::int c from app.feed_items')).rows[0].c - before;
out.push({ label: 'inbox rows written by those 500 posts', value: fanned });
const fol = (await db.query(`select round(avg(c), 1) avg, max(c) max from (select count(*) c from app.follows group by followed_id) x`)).rows[0];
out.push({ label: 'followers per member (avg, max)', value: fol });

console.log(JSON.stringify({ scale: counts, setupSeconds: setupSecs, followInsertSeconds: followSecs, timings: out }, null, 1));
