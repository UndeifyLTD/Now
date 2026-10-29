-- DB-41 feeds: the Following feed from the inbox with every candidate checked again (rule 6, AD-25),
-- dates only and a random order within a day behind an encrypted cursor (AD-28), the direct query
-- past 300 (FR-FEED-01, NFR-PERF-07); Near you from the public projection only, for members and
-- guests through the edge function (FR-FEED-02); seed_inbox, drop_from_inbox, list and picked posts
-- in the inbox, and the daily trim to 300.
BEGIN;
SELECT plan(26);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';

-- 01 the reader. 02 someone they follow (one way). 03 a friend. 04 not followed. 05 followed and
-- muted. 06 followed and blocked. 07 a friend who picks the reader. 08 someone else. 09 a
-- private account the reader doesn't follow.
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000410' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000410' || lpad(n::text, 2, '0')
FROM generate_series(1, 9) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000411' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000410' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 9) AS n;
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username, is_private)
SELECT ('00000000-0000-4000-8000-0000000410' || lpad(n::text, 2, '0'))::uuid, 'db41_' || n, n = 9 FROM generate_series(1, 9) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db41_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000410' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.as_member(p_n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.headers', '', true),
         set_config('request.jwt.claims', json_build_object(
           'sub', pg_temp.m(p_n), 'session_id', ('00000000-0000-4000-8000-0000000411' || lpad(p_n::text, 2, '0'))::uuid, 'role', 'authenticated'
         )::text, true);
$$;
CREATE TEMP TABLE db41_key AS SELECT secret FROM private.edge_keys() ORDER BY tag DESC LIMIT 1;
CREATE FUNCTION pg_temp.as_guest() RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', '{"role": "anon"}', true),
         set_config('request.headers', jsonb_build_object('x-now-edge-key', (SELECT secret FROM db41_key))::text, true);
$$;
CREATE FUNCTION pg_temp.nobody() RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.headers', '', true), set_config('request.jwt.claims', '', true);
$$;

INSERT INTO app.follows (follower_id, followed_id) VALUES
  (pg_temp.m(1), pg_temp.m(2)),
  (pg_temp.m(1), pg_temp.m(3)), (pg_temp.m(3), pg_temp.m(1)),
  (pg_temp.m(1), pg_temp.m(5)),
  (pg_temp.m(1), pg_temp.m(6)),
  (pg_temp.m(1), pg_temp.m(7)), (pg_temp.m(7), pg_temp.m(1)),
  (pg_temp.m(8), pg_temp.m(7)), (pg_temp.m(7), pg_temp.m(8));
INSERT INTO app.mutes (member_id, muted_id) VALUES (pg_temp.m(1), pg_temp.m(5));
INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
  (pg_temp.m(1), pg_temp.m(6), pg_temp.m(1)), (pg_temp.m(6), pg_temp.m(1), pg_temp.m(1));

-- 41a in Lagos; 41b in Abuja, far outside the near radius; 41c in Lagos but not yet checked.
INSERT INTO app.places (id, name, category_id, geom, source, status) VALUES
  ('00000000-0000-4000-8000-00000004a001', 'Feed spot', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.400, 6.440), 4326), 'team', 'live'),
  ('00000000-0000-4000-8000-00000004a002', 'Far spot', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(7.490, 9.070), 4326), 'team', 'live');
INSERT INTO app.places (id, name, category_id, geom, source, status, added_by) VALUES
  ('00000000-0000-4000-8000-00000004a003', 'Pending spot', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.401, 6.441), 4326), 'member', 'pending', pg_temp.m(4));
CREATE FUNCTION pg_temp.post(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000004b' || lpad(p_n::text, 4, '0'))::uuid;
$$;

-- 02 has 305 older public posts (1-305); today: 03's friends-only post (401), public posts by 04
-- (402), 05 (403), 06 (404), and 08's public post in Abuja (405); 02's post hidden yesterday (407);
-- the private account's public post (408); 04's post at the unchecked place (409); 02's old
-- friends-only post (410), older than the inbox, so only the direct query meets it.
SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (id, client_id, author_id, place_id, text, audience, status, publish_at, published_on, day_rank)
SELECT pg_temp.post(n), gen_random_uuid(), pg_temp.m(2), '00000000-0000-4000-8000-00000004a001', 'old ' || n, 'public', 'live',
       now() - interval '30 days', current_date - 10 - n / 50, 1000 + n
FROM generate_series(1, 305) AS n;
INSERT INTO app.posts (id, client_id, author_id, place_id, text, audience, status, publish_at, published_on, day_rank)
VALUES
  (pg_temp.post(401), gen_random_uuid(), pg_temp.m(3), '00000000-0000-4000-8000-00000004a001', 'friends only', 'friends', 'live', now() - interval '2 hours', current_date, 401),
  (pg_temp.post(402), gen_random_uuid(), pg_temp.m(4), '00000000-0000-4000-8000-00000004a001', 'not followed', 'public', 'live', now() - interval '2 hours', current_date, 402),
  (pg_temp.post(403), gen_random_uuid(), pg_temp.m(5), '00000000-0000-4000-8000-00000004a001', 'muted', 'public', 'live', now() - interval '2 hours', current_date, 403),
  (pg_temp.post(404), gen_random_uuid(), pg_temp.m(6), '00000000-0000-4000-8000-00000004a001', 'blocked', 'public', 'live', now() - interval '2 hours', current_date, 404),
  (pg_temp.post(405), gen_random_uuid(), pg_temp.m(8), '00000000-0000-4000-8000-00000004a002', 'far away', 'public', 'live', now() - interval '2 hours', current_date, 405),
  (pg_temp.post(407), gen_random_uuid(), pg_temp.m(2), '00000000-0000-4000-8000-00000004a001', 'hidden', 'public', 'hidden', now() - interval '2 days', current_date - 1, 407),
  (pg_temp.post(408), gen_random_uuid(), pg_temp.m(9), '00000000-0000-4000-8000-00000004a001', 'private account', 'public', 'live', now() - interval '2 hours', current_date, 408),
  (pg_temp.post(409), gen_random_uuid(), pg_temp.m(4), '00000000-0000-4000-8000-00000004a003', 'unchecked place', 'public', 'live', now() - interval '2 hours', current_date, 409),
  (pg_temp.post(410), gen_random_uuid(), pg_temp.m(2), '00000000-0000-4000-8000-00000004a001', 'old friends only', 'friends', 'live', now() - interval '30 days', current_date - 20, 410);
SELECT set_config('now.bulk_mode', '', true);
INSERT INTO app.ratings (member_id, place_id, verdict, price_bucket, source, source_id, status, active_from)
VALUES (pg_temp.m(3), '00000000-0000-4000-8000-00000004a001', 'worth_it', '10k_20k', 'post', pg_temp.post(401), 'active', now());

-- The reader's inbox: 02's newest 300 public posts, plus stale or no-longer-allowed rows for 401 to
-- 404 and the hidden 407.
INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
SELECT pg_temp.m(1), post.id, post.author_id, post.published_on, post.day_rank
FROM app.posts AS post
WHERE post.author_id = pg_temp.m(2) AND post.status = 'live' AND post.audience = 'public'
ORDER BY post.published_on DESC, post.day_rank DESC, post.id DESC
LIMIT 300;
INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
SELECT pg_temp.m(1), post.id, post.author_id, post.published_on, post.day_rank
FROM app.posts AS post WHERE post.id IN (pg_temp.post(401), pg_temp.post(402), pg_temp.post(403), pg_temp.post(404), pg_temp.post(407));

-- Walks the Following feed to the end; one row per post shown, in order.
CREATE FUNCTION pg_temp.walk() RETURNS TABLE (n int, item jsonb) LANGUAGE plpgsql AS $$
DECLARE
  v_page jsonb;
  v_cursor text;
  v_n int := 0;
  v_item jsonb;
BEGIN
  LOOP
    v_page := api.get_following_feed(v_cursor);
    FOR v_item IN SELECT value FROM jsonb_array_elements(v_page -> 'posts') LOOP
      v_n := v_n + 1;
      n := v_n; item := v_item; RETURN NEXT;
    END LOOP;
    v_cursor := v_page ->> 'next';
    EXIT WHEN v_cursor IS NULL OR v_n > 1000;
  END LOOP;
END;
$$;

SELECT ok(
  NOT has_function_privilege('anon', 'api.get_following_feed(text)', 'EXECUTE')
    AND has_function_privilege('anon', 'api.get_near_feed(double precision, double precision, text)', 'EXECUTE')
    AND NOT has_table_privilege('authenticated', 'app.feed_items', 'SELECT'),
  'the Following feed is members only; nobody reads the inbox directly'
);

-- The Following feed.
SELECT pg_temp.as_member(1);
SELECT is(jsonb_array_length(api.get_following_feed(NULL) -> 'posts'), 20, '20 posts a page');
SELECT ok(api.get_following_feed(NULL) ->> 'next' IS NOT NULL, 'with a cursor to the next page');
CREATE TEMP TABLE db41_walk AS SELECT * FROM pg_temp.walk();
SELECT is(
  (SELECT count(*) FROM db41_walk), 306::bigint,
  'the whole feed: the friend''s post and all 305 of the followed account''s, past the 300 in the inbox'
);
SELECT is(
  (SELECT count(DISTINCT item ->> 'id') FROM db41_walk), 306::bigint, 'no post twice across pages'
);
SELECT is((SELECT item ->> 'id' FROM db41_walk WHERE n = 1), pg_temp.post(401)::text, 'newest day first');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM db41_walk AS a JOIN db41_walk AS b ON b.n = a.n + 1
              WHERE (b.item ->> 'published_on')::date > (a.item ->> 'published_on')::date),
  'ordered by day, never newer after older'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM db41_walk WHERE item ->> 'id' IN (
    pg_temp.post(402)::text, pg_temp.post(403)::text, pg_temp.post(404)::text, pg_temp.post(407)::text, pg_temp.post(410)::text)),
  'inbox rows are candidates only (an unfollowed, muted or blocked author, a hidden post), and past the inbox a friends-only post of someone not a friend stays out'
);
SELECT is(
  (SELECT item - 'photos' FROM db41_walk WHERE n = 1),
  jsonb_build_object(
    'id', pg_temp.post(401), 'author', jsonb_build_object('username', 'db41_3', 'display_name', NULL, 'is_team', false),
    'place', jsonb_build_object('id', '00000000-0000-4000-8000-00000004a001', 'public_id',
      (SELECT public_id FROM app.places WHERE id = '00000000-0000-4000-8000-00000004a001'), 'name', 'Feed spot', 'category', 'restaurant'),
    'text', 'friends only', 'tags', '[]'::jsonb, 'verdict', 'worth_it', 'price_bucket', '10k_20k',
    'published_on', current_date, 'visited_month', NULL, 'comments_off', false,
    'reactions', jsonb_build_object('liked', false, 'likes', 0, 'comments', 0)
  ),
  'a post shows its date (never a time), author, place, verdict and price, its reactions (DB-39), and nothing internal'
);
SELECT is((SELECT item -> 'photos' FROM db41_walk WHERE n = 1), '[]'::jsonb, 'no photo links until DB-50');

CREATE TEMP TABLE db41_cursor AS SELECT api.get_following_feed(NULL) ->> 'next' AS c;
SELECT pg_temp.as_member(8);
SELECT throws_ok(format('SELECT api.get_following_feed(%L)', (SELECT c FROM db41_cursor)), 'PT400', NULL,
  'a cursor works only for the member it was made for');
SELECT pg_temp.as_member(1);
SELECT throws_ok($$SELECT api.get_following_feed('not-a-cursor')$$, 'PT400', NULL, 'a made-up cursor is refused');

-- seed_inbox and drop_from_inbox.
SELECT pg_temp.nobody();
DELETE FROM app.feed_items WHERE member_id = pg_temp.m(1) AND post_id = pg_temp.post(402);
INSERT INTO app.follows (follower_id, followed_id) VALUES (pg_temp.m(1), pg_temp.m(4));
SELECT private.seed_inbox(pg_temp.m(1), pg_temp.m(4));
SELECT ok(EXISTS (SELECT 1 FROM app.feed_items WHERE member_id = pg_temp.m(1) AND post_id = pg_temp.post(402)),
  'a new follow puts the author''s posts in the inbox');
SELECT private.seed_inbox(pg_temp.m(8), pg_temp.m(3));
SELECT ok(NOT EXISTS (SELECT 1 FROM app.feed_items WHERE member_id = pg_temp.m(8) AND post_id = pg_temp.post(401)),
  'but never one the follower may not see (a friends-only post, not friends)');
SELECT private.drop_from_inbox(pg_temp.m(1), pg_temp.m(4));
SELECT ok(NOT EXISTS (SELECT 1 FROM app.feed_items WHERE member_id = pg_temp.m(1) AND author_id = pg_temp.m(4)),
  'an unfollow or block clears that author from the inbox');

-- A picked post reaches the people in its snapshot through the one publish step.
SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (id, client_id, author_id, place_id, text, audience, status, publish_at)
VALUES (pg_temp.post(406), gen_random_uuid(), pg_temp.m(7), '00000000-0000-4000-8000-00000004a001', 'picked', 'picked', 'scheduled', now() - interval '1 minute');
SELECT set_config('now.bulk_mode', '', true);
INSERT INTO app.post_picks (post_id, member_id) VALUES (pg_temp.post(406), pg_temp.m(1));
INSERT INTO app.post_audience (post_id, member_id) VALUES (pg_temp.post(406), pg_temp.m(1));
SELECT is(private.publish_post(pg_temp.post(406)), 'live', 'the picked post goes live');
SELECT ok(EXISTS (SELECT 1 FROM app.feed_items WHERE member_id = pg_temp.m(1) AND post_id = pg_temp.post(406)),
  'the picked person gets it in their inbox');
SELECT ok(NOT EXISTS (SELECT 1 FROM app.feed_items WHERE member_id = pg_temp.m(8) AND post_id = pg_temp.post(406)),
  'a friend who wasn''t picked does not');

-- The daily trim.
SELECT is((private.cleanup() ->> 'inbox_trimmed')::int > 0, true, 'the daily clean-up trims inboxes');
SELECT is((SELECT count(*) FROM app.feed_items WHERE member_id = pg_temp.m(1)), 300::bigint, 'to their newest 300');

-- Near you.
SELECT pg_temp.as_member(1);
CREATE TEMP TABLE db41_near AS SELECT value AS item FROM jsonb_array_elements(api.get_near_feed(6.4401, 3.4002, NULL) -> 'posts');
SELECT ok(EXISTS (SELECT 1 FROM db41_near WHERE item ->> 'id' = pg_temp.post(402)::text),
  'Near you shows public posts nearby, followed or not');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM db41_near WHERE item ->> 'id' IN (
    pg_temp.post(401)::text, pg_temp.post(403)::text, pg_temp.post(404)::text, pg_temp.post(405)::text, pg_temp.post(406)::text,
    pg_temp.post(408)::text, pg_temp.post(409)::text)),
  'never a friends-only or picked post, a muted or blocked author, a private account, an unchecked place or a place far away'
);
SELECT throws_ok($$SELECT api.get_near_feed(91, 3.4, NULL)$$, 'PT400', NULL, 'a location off the map is refused');
SELECT throws_ok(
  format('SELECT api.get_near_feed(9.07, 7.49, %L)', api.get_near_feed(6.44, 3.40, NULL) ->> 'next'),
  'PT400', NULL, 'a Near-you cursor works only at the location it was made for'
);

SELECT set_config('request.jwt.claims', '{"role": "anon"}', true), set_config('request.headers', '', true);
SELECT throws_ok($$SELECT api.get_near_feed(6.44, 3.40, NULL)$$, 'PT404', NULL, 'a guest straight from the public key is refused');
SELECT pg_temp.as_guest();
SELECT ok(
  EXISTS (SELECT 1 FROM jsonb_array_elements(api.get_near_feed(6.44, 3.40, NULL) -> 'posts') AS post
          WHERE post ->> 'id' = pg_temp.post(403)::text),
  'a guest through the edge function sees Near you (no mutes for a guest)'
);

SELECT * FROM finish();
ROLLBACK;
