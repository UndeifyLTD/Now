-- DB-45 ranking reads: weighted likes and scores counted hourly (F-17; the author's own like, an
-- inactive liker and a like made while the post wasn't public count nothing), Near you ranked by
-- likes and recency with a cursor that carries the score (FR-FEED-02), and the "Tonight / This
-- weekend" strip of the 10 best recent public posts (FR-MAP-08), for members and guests through
-- the edge function.
BEGIN;
SELECT plan(19);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';

-- 01 the reader. 02 and 03 authors. 04 and 05 likers. 06 a banned liker. 07 blocked by the
-- reader. 08 muted by the reader. 09 a private account.
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000450' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000450' || lpad(n::text, 2, '0')
FROM generate_series(1, 9) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000451' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000450' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 9) AS n;
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username, status, is_private)
SELECT ('00000000-0000-4000-8000-0000000450' || lpad(n::text, 2, '0'))::uuid, 'db45_' || n,
       CASE WHEN n = 6 THEN 'banned' ELSE 'active' END, n = 9
FROM generate_series(1, 9) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db45_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000450' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.as_member(p_n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.headers', '', true),
         set_config('request.jwt.claims', json_build_object(
           'sub', pg_temp.m(p_n), 'session_id', ('00000000-0000-4000-8000-0000000451' || lpad(p_n::text, 2, '0'))::uuid, 'role', 'authenticated'
         )::text, true);
$$;
CREATE TEMP TABLE db45_key AS SELECT secret FROM private.edge_keys() ORDER BY tag DESC LIMIT 1;
CREATE FUNCTION pg_temp.post(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000004c' || lpad(p_n::text, 4, '0'))::uuid;
$$;
INSERT INTO app.mutes (member_id, muted_id) VALUES (pg_temp.m(1), pg_temp.m(8));
INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
  (pg_temp.m(1), pg_temp.m(7), pg_temp.m(1)), (pg_temp.m(7), pg_temp.m(1), pg_temp.m(1));

INSERT INTO app.places (id, name, category_id, geom, source, status) VALUES
  ('00000000-0000-4000-8000-00000004d001', 'Ranked spot', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.400, 6.440), 4326), 'team', 'live');
-- Likers 01, 04 and 05 are established (over 14 days old, 3 places rated), so their likes count
-- in full (signal_weight, DB-63).
UPDATE app.members SET created_at = now() - interval '30 days' WHERE id IN (pg_temp.m(1), pg_temp.m(4), pg_temp.m(5));
INSERT INTO app.places (id, name, category_id, geom, source, status)
SELECT ('00000000-0000-4000-8000-00000004d10' || n)::uuid, 'Rated spot ' || n, 'restaurant',
       extensions.ST_SetSRID(extensions.ST_MakePoint(3.500, 6.540), 4326), 'team', 'live'
FROM generate_series(1, 3) AS n;
INSERT INTO app.ratings (member_id, place_id, verdict, source, source_id, status, active_from)
SELECT pg_temp.m(liker), ('00000000-0000-4000-8000-00000004d10' || n)::uuid, 'worth_it', 'post', gen_random_uuid(), 'active', now()
FROM (VALUES (1), (4), (5)) AS likers (liker), generate_series(1, 3) AS n;

-- 1: today. 2: three days old. 3: ten days old. 4: friends only. 5 to 8: today, by the blocked,
-- the muted, the reader and the private account. 101-120: 03's posts today, so a page fills.
SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (id, client_id, author_id, place_id, text, audience, status, publish_at, published_on, day_rank)
VALUES
  (pg_temp.post(1), gen_random_uuid(), pg_temp.m(2), '00000000-0000-4000-8000-00000004d001', 'today', 'public', 'live', now() - interval '2 hours', current_date, 1),
  (pg_temp.post(2), gen_random_uuid(), pg_temp.m(2), '00000000-0000-4000-8000-00000004d001', 'liked', 'public', 'live', now() - interval '3 days', current_date - 3, 2),
  (pg_temp.post(3), gen_random_uuid(), pg_temp.m(2), '00000000-0000-4000-8000-00000004d001', 'older', 'public', 'live', now() - interval '10 days', current_date - 10, 3),
  (pg_temp.post(4), gen_random_uuid(), pg_temp.m(2), '00000000-0000-4000-8000-00000004d001', 'friends', 'friends', 'live', now() - interval '2 hours', current_date, 4),
  (pg_temp.post(5), gen_random_uuid(), pg_temp.m(7), '00000000-0000-4000-8000-00000004d001', 'blocked', 'public', 'live', now() - interval '2 hours', current_date, 5),
  (pg_temp.post(6), gen_random_uuid(), pg_temp.m(8), '00000000-0000-4000-8000-00000004d001', 'muted', 'public', 'live', now() - interval '2 hours', current_date, 6),
  (pg_temp.post(7), gen_random_uuid(), pg_temp.m(1), '00000000-0000-4000-8000-00000004d001', 'own', 'public', 'live', now() - interval '2 hours', current_date, 7),
  (pg_temp.post(8), gen_random_uuid(), pg_temp.m(9), '00000000-0000-4000-8000-00000004d001', 'private', 'public', 'live', now() - interval '2 hours', current_date, 8);
INSERT INTO app.posts (id, client_id, author_id, place_id, text, audience, status, publish_at, published_on, day_rank)
SELECT pg_temp.post(100 + n), gen_random_uuid(), pg_temp.m(3), '00000000-0000-4000-8000-00000004d001', 'filler ' || n, 'public', 'live',
       now() - interval '2 hours', current_date, 100 + n
FROM generate_series(1, 20) AS n;
SELECT set_config('now.bulk_mode', '', true);
-- Public likes: three on 2; two on each of 4 to 8, enough to top every list if they leaked. On 1,
-- the author's own and a banned member's; on 3, one made while it wasn't public.
INSERT INTO app.likes (post_id, member_id, counts_in_public) VALUES
  (pg_temp.post(2), pg_temp.m(1), true), (pg_temp.post(2), pg_temp.m(4), true), (pg_temp.post(2), pg_temp.m(5), true),
  (pg_temp.post(1), pg_temp.m(2), true), (pg_temp.post(1), pg_temp.m(6), true),
  (pg_temp.post(3), pg_temp.m(4), false);
INSERT INTO app.likes (post_id, member_id, counts_in_public)
SELECT pg_temp.post(n), pg_temp.m(liker), true FROM generate_series(4, 8) AS n, (VALUES (4), (5)) AS likers(liker);

SELECT ok(
  has_function_privilege('anon', 'api.get_weekend_strip(double precision, double precision)', 'EXECUTE')
    AND NOT has_table_privilege('authenticated', 'app.post_rank', 'SELECT')
    AND NOT has_function_privilege('authenticated', 'private.refresh_post_ranks()', 'EXECUTE'),
  'the strip is open to guests through the edge function; the counts are not readable'
);

SELECT is(private.refresh_post_ranks(), 26, 'the hourly count covers every recent public post');
SELECT is(private.refresh_post_ranks(), 0, 'a second run rewrites nothing that hasn''t changed');
SELECT is((SELECT like_weight FROM app.post_rank WHERE post_id = pg_temp.post(2)), 3::numeric, 'three likes count three');
SELECT is((SELECT like_weight FROM app.post_rank WHERE post_id = pg_temp.post(1)), 0::numeric,
  'the author''s own like and a banned member''s like count nothing');
SELECT is((SELECT like_weight FROM app.post_rank WHERE post_id = pg_temp.post(3)), 0::numeric,
  'a like made while the post was not public never counts');
SELECT ok(NOT EXISTS (SELECT 1 FROM app.post_rank WHERE post_id IN (pg_temp.post(4), pg_temp.post(8))),
  'a friends-only post and a private account''s post are never ranked');

-- Near you.
SELECT pg_temp.as_member(1);
CREATE TEMP TABLE db45_page1 AS SELECT api.get_near_feed(6.44, 3.40, NULL) AS page;
SELECT is((SELECT page -> 'posts' -> 0 ->> 'id' FROM db45_page1), pg_temp.post(2)::text,
  'likes lift a three-day-old post above today''s');
SELECT is((SELECT jsonb_array_length(page -> 'posts') FROM db45_page1), 20, '20 a page');
CREATE TEMP TABLE db45_page2 AS
  SELECT api.get_near_feed(6.44, 3.40, (SELECT page ->> 'next' FROM db45_page1)) AS page;
SELECT is((SELECT jsonb_array_length(page -> 'posts') FROM db45_page2), 3, 'the cursor carries the score to the rest');
SELECT is(
  (SELECT count(DISTINCT post ->> 'id') FROM (
     SELECT jsonb_array_elements(page -> 'posts') AS post FROM db45_page1
     UNION ALL SELECT jsonb_array_elements(page -> 'posts') FROM db45_page2) AS both_pages),
  23::bigint, 'every public post nearby once; never friends-only, blocked, muted, own or private-account posts'
);
SELECT is(
  (SELECT post ->> 'id' FROM (SELECT jsonb_array_elements(page -> 'posts') AS post FROM db45_page2) AS last_page
   ORDER BY post ->> 'published_on' LIMIT 1),
  pg_temp.post(3)::text, 'the oldest post with no likes comes last'
);

-- The strip.
CREATE TEMP TABLE db45_strip AS SELECT value AS post FROM jsonb_array_elements(api.get_weekend_strip(6.44, 3.40) -> 'posts');
SELECT is((SELECT count(*) FROM db45_strip), 10::bigint, 'the strip shows the best 10');
SELECT ok(
  EXISTS (SELECT 1 FROM db45_strip WHERE post ->> 'id' = pg_temp.post(2)::text)
    AND NOT EXISTS (SELECT 1 FROM db45_strip WHERE post ->> 'id' = pg_temp.post(3)::text),
  'from the last 7 days only'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM db45_strip WHERE post ->> 'id' IN (
    pg_temp.post(4)::text, pg_temp.post(5)::text, pg_temp.post(6)::text, pg_temp.post(7)::text, pg_temp.post(8)::text)),
  'never a friends-only post, a blocked, muted or private author, or the reader''s own, however liked'
);
SELECT throws_ok($$SELECT api.get_weekend_strip(6.44, 181)$$, 'PT400', NULL, 'a location off the map is refused');

SELECT set_config('request.jwt.claims', '{"role": "anon"}', true), set_config('request.headers', '', true);
SELECT throws_ok($$SELECT api.get_weekend_strip(6.44, 3.40)$$, 'PT404', NULL, 'a guest straight from the public key is refused');
SELECT set_config('request.headers', jsonb_build_object('x-now-edge-key', (SELECT secret FROM db45_key))::text, true);
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(api.get_weekend_strip(6.44, 3.40) -> 'posts') AS post
          WHERE post ->> 'id' = pg_temp.post(5)::text),
  'a guest through the edge function gets the strip (no blocks or mutes for a guest)'
);

SELECT is((SELECT schedule FROM cron.job WHERE jobname = 'refresh_post_ranks'), '15 * * * *', 'the likes are counted hourly');

SELECT * FROM finish();
ROLLBACK;
