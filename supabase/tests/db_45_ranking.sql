-- DB-45 ranking reads: weighted likes counted hourly (F-17; the author's own like and an inactive
-- liker count nothing), Near you ranked by likes and recency with a cursor that carries the score
-- (FR-FEED-02), and the "Tonight / This weekend" strip of the 10 best recent public posts
-- (FR-MAP-08), for members and guests through the edge function.
BEGIN;
SELECT plan(16);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';

-- 01 the reader. 02 and 03 authors. 04 and 05 likers. 06 a banned liker.
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000450' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000450' || lpad(n::text, 2, '0')
FROM generate_series(1, 6) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000451' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000450' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 6) AS n;
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username, status)
SELECT ('00000000-0000-4000-8000-0000000450' || lpad(n::text, 2, '0'))::uuid, 'db45_' || n, CASE WHEN n = 6 THEN 'banned' ELSE 'active' END
FROM generate_series(1, 6) AS n;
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

INSERT INTO app.places (id, name, category_id, geom, source, status) VALUES
  ('00000000-0000-4000-8000-00000004d001', 'Ranked spot', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.400, 6.440), 4326), 'team', 'live');

-- 1: today. 2: three days old, three likes. 3: ten days old. 4: friends only. 101-120: 03's
-- posts today, so a page fills.
SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (id, client_id, author_id, place_id, text, audience, status, publish_at, published_on, day_rank)
VALUES
  (pg_temp.post(1), gen_random_uuid(), pg_temp.m(2), '00000000-0000-4000-8000-00000004d001', 'today', 'public', 'live', now() - interval '2 hours', current_date, 1),
  (pg_temp.post(2), gen_random_uuid(), pg_temp.m(2), '00000000-0000-4000-8000-00000004d001', 'liked', 'public', 'live', now() - interval '3 days', current_date - 3, 2),
  (pg_temp.post(3), gen_random_uuid(), pg_temp.m(2), '00000000-0000-4000-8000-00000004d001', 'older', 'public', 'live', now() - interval '10 days', current_date - 10, 3),
  (pg_temp.post(4), gen_random_uuid(), pg_temp.m(2), '00000000-0000-4000-8000-00000004d001', 'friends', 'friends', 'live', now() - interval '2 hours', current_date, 4);
INSERT INTO app.posts (id, client_id, author_id, place_id, text, audience, status, publish_at, published_on, day_rank)
SELECT pg_temp.post(100 + n), gen_random_uuid(), pg_temp.m(3), '00000000-0000-4000-8000-00000004d001', 'filler ' || n, 'public', 'live',
       now() - interval '2 hours', current_date, 100 + n
FROM generate_series(1, 20) AS n;
SELECT set_config('now.bulk_mode', '', true);
INSERT INTO app.likes (post_id, member_id) VALUES
  (pg_temp.post(2), pg_temp.m(1)), (pg_temp.post(2), pg_temp.m(4)), (pg_temp.post(2), pg_temp.m(5)),
  (pg_temp.post(1), pg_temp.m(2)), (pg_temp.post(1), pg_temp.m(6));

SELECT ok(
  has_function_privilege('anon', 'api.get_weekend_strip(double precision, double precision)', 'EXECUTE')
    AND NOT has_table_privilege('authenticated', 'app.post_rank', 'SELECT')
    AND NOT has_function_privilege('authenticated', 'private.refresh_post_ranks()', 'EXECUTE'),
  'the strip is open to guests through the edge function; the counts are not readable'
);

SELECT is(private.refresh_post_ranks(), 23, 'the hourly count covers every recent public post');
SELECT is((SELECT like_weight FROM app.post_rank WHERE post_id = pg_temp.post(2)), 3::numeric, 'three likes count three');
SELECT is((SELECT like_weight FROM app.post_rank WHERE post_id = pg_temp.post(1)), 0::numeric,
  'the author''s own like and a banned member''s like count nothing');
SELECT ok(NOT EXISTS (SELECT 1 FROM app.post_rank WHERE post_id = pg_temp.post(4)), 'a friends-only post is never ranked');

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
  23::bigint, 'every public post nearby once, the friends-only one never'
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
SELECT throws_ok($$SELECT api.get_weekend_strip(6.44, 181)$$, 'PT400', NULL, 'a location off the map is refused');

SELECT set_config('request.jwt.claims', '{"role": "anon"}', true), set_config('request.headers', '', true);
SELECT throws_ok($$SELECT api.get_weekend_strip(6.44, 3.40)$$, 'PT404', NULL, 'a guest straight from the public key is refused');
SELECT set_config('request.headers', jsonb_build_object('x-now-edge-key', (SELECT secret FROM db45_key))::text, true);
SELECT is(jsonb_array_length(api.get_weekend_strip(6.44, 3.40) -> 'posts'), 10, 'a guest through the edge function gets the strip');

SELECT is((SELECT schedule FROM cron.job WHERE jobname = 'refresh_post_ranks'), '15 * * * *', 'the likes are counted hourly');

SELECT * FROM finish();
ROLLBACK;
