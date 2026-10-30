-- DB-70: launch-scale data for profiling (system architecture §17, EC-77; NFR-PERF-02, NFR-PERF-07).
-- About the size the prototype measured: 5,000 members, about 260,000 follows, 60,000 posts,
-- 16,000 places, the busiest place with 2,400 posts, one member following about 800 people, likes,
-- comments, ratings, photos, each member's inbox (newest 300) and the hourly totals. All made up.
--
-- Only for an empty local database: the "Profile at launch scale" workflow runs it on CI's own
-- Supabase, which `supabase start` makes fresh each run. It refuses a database with any member or
-- beta tester. Never run it with --linked, --db-url or the SQL editor.
--
-- The rows are written directly, not through the API, so the load takes minutes, not hours. While
-- it runs, the analytics triggers (DB-46) and the rating-signal trigger (DB-63) are switched off:
-- they would write about 450,000 events nobody reads here. Every guard trigger stays on. Run with
-- psql -v ON_ERROR_STOP=1; it is one transaction.
BEGIN;

DO $guard$
BEGIN
  IF EXISTS (SELECT 1 FROM app.members) OR EXISTS (SELECT 1 FROM app.beta_testers) THEN
    RAISE EXCEPTION 'refusing to load: this database already has members or testers';
  END IF;
END;
$guard$;

SELECT setseed(0.38);
SET LOCAL now.bulk_mode = 'on';

ALTER TABLE app.follows DISABLE TRIGGER analytics_facts;
ALTER TABLE app.likes DISABLE TRIGGER analytics_facts;
ALTER TABLE app.posts DISABLE TRIGGER analytics_facts;
ALTER TABLE app.ratings DISABLE TRIGGER ratings_record_signals;

-- IDs that say what they are: members ...a000-, places ...b000-, posts ...c000-, photos ...d000-.
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT ('00000000-0000-4000-a000-' || lpad(to_hex(p_n), 12, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.pl(p_n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT ('00000000-0000-4000-b000-' || lpad(to_hex(p_n), 12, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.po(p_n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT ('00000000-0000-4000-c000-' || lpad(to_hex(p_n), 12, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.ph(p_n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT ('00000000-0000-4000-d000-' || lpad(to_hex(p_n), 12, '0'))::uuid;
$$;

-- Members: 1 follows the most people (the heavy case); 4000, an account few follow back, is the
-- typical one (about 50); 5% are private accounts.
-- Accounts are 1 to 300 days old, so some are under 14 days and count half (F-17).
INSERT INTO auth.users (id, aud, role, phone)
SELECT pg_temp.m(n), 'authenticated', 'authenticated', '23470' || lpad(n::text, 7, '0')
FROM generate_series(1, 5000) AS n;
INSERT INTO app.members (id, username, is_private, created_at)
SELECT pg_temp.m(n), 'lp' || lpad(n::text, 5, '0'), n NOT IN (1, 4000) AND random() < 0.05, now() - (1 + floor(300 * random())) * interval '1 day'
FROM generate_series(1, 5000) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT pg_temp.m(n), true, 1 FROM generate_series(1, 5000) AS n;
-- Sessions for the members the measurements sign in as.
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-e000-' || lpad(to_hex(n), 12, '0'))::uuid, pg_temp.m(n), now() FROM unnest(ARRAY[1, 4000]) AS n;
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE session.user_id IN (pg_temp.m(1), pg_temp.m(4000));

-- Follows: popular accounts are followed far more (random squared); 30% are followed back.
INSERT INTO app.follows (follower_id, followed_id)
SELECT DISTINCT pg_temp.m(pick.follower), pg_temp.m(pick.followed)
FROM (
  SELECT follower.n AS follower, 1 + floor(4999 * random() ^ 2)::int AS followed
  FROM generate_series(1, 5000) AS follower (n)
  CROSS JOIN LATERAL generate_series(1, CASE WHEN follower.n = 1 THEN 1000 ELSE 15 + floor(55 * random())::int END) AS k
) AS pick
WHERE pick.follower <> pick.followed
ON CONFLICT DO NOTHING;
INSERT INTO app.follows (follower_id, followed_id)
SELECT follow.followed_id, follow.follower_id FROM app.follows AS follow WHERE random() < 0.3
ON CONFLICT DO NOTHING;

-- Places across Lagos; place 1 is the busiest, in Lekki; 3% are closed.
INSERT INTO app.places (id, name, category_id, geom, source, status)
SELECT pg_temp.pl(n), 'Profile place ' || n,
       (ARRAY['restaurant', 'bukka', 'fast_food', 'street_food', 'suya_spot', 'bakery', 'dessert', 'bar', 'lounge', 'rooftop',
              'cafe', 'club', 'live_music', 'event_venue', 'cinema', 'games', 'art_gallery', 'beach', 'park', 'market'])[1 + floor(20 * random())::int],
       CASE WHEN n = 1 THEN extensions.ST_SetSRID(extensions.ST_MakePoint(3.4706, 6.4397), 4326)
            ELSE extensions.ST_SetSRID(extensions.ST_MakePoint(3.10 + 0.60 * random(), 6.40 + 0.30 * random()), 4326) END,
       'team', CASE WHEN n > 1 AND random() < 0.03 THEN 'closed' ELSE 'live' END
FROM generate_series(1, 16000) AS n;

-- Posts over the last 120 days, more of them recent: 2,400 at the busiest place, the rest spread
-- unevenly (random cubed); 80% public, 15% friends, 5% only me; busy posters post more.
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, status, publish_at, created_at, published_on, day_rank)
SELECT pg_temp.po(n), pg_temp.po(n), pg_temp.m(1 + floor(5000 * random() ^ 1.5)::int),
       CASE WHEN n <= 2400 THEN pg_temp.pl(1) ELSE pg_temp.pl(2 + floor(15999 * random() ^ 3)::int) END,
       CASE WHEN r < 0.80 THEN 'public' WHEN r < 0.95 THEN 'friends' ELSE 'only_me' END,
       'live', day::timestamptz + interval '12 hours', day::timestamptz + interval '11 hours', day, floor(2147483647 * random())::int
FROM (
  SELECT n, random() AS r, current_date - floor(120 * random() ^ 2)::int - 1 AS day FROM generate_series(1, 60000) AS n
) AS draw;

-- One photo on 70% of posts.
INSERT INTO app.photos (id, owner_id, status)
SELECT pg_temp.ph(n), post.author_id, 'attached'
FROM generate_series(1, 60000) AS n JOIN app.posts AS post ON post.id = pg_temp.po(n)
WHERE n % 10 < 7;
INSERT INTO app.post_photos (post_id, photo_id, position, location_result)
SELECT pg_temp.po(n), pg_temp.ph(n), 1, 'unknown' FROM generate_series(1, 60000) AS n WHERE n % 10 < 7;

-- One active rating per person per place, from their first public or friends post there.
INSERT INTO app.ratings (member_id, place_id, verdict, price_bucket, source, source_id, status, active_from, created_at)
SELECT DISTINCT ON (post.author_id, post.place_id)
       post.author_id, post.place_id,
       (ARRAY['worth_it', 'worth_it', 'worth_it', 'mid', 'no'])[1 + floor(5 * random())::int],
       (ARRAY['under_10k', '10k_20k', '20k_35k', '35k_plus', NULL])[1 + floor(5 * random())::int],
       'post', post.id, 'active', post.publish_at, post.publish_at
FROM app.posts AS post
WHERE post.audience IN ('public', 'friends')
ORDER BY post.author_id, post.place_id, post.published_on, post.id;

-- 150,000 likes on public posts (counted in public), 30,000 comments.
CREATE TEMP TABLE public_post AS
SELECT row_number() OVER (ORDER BY id)::int AS n, id FROM app.posts WHERE audience = 'public';
CREATE TEMP TABLE public_post_count AS SELECT count(*)::int AS total FROM public_post;
INSERT INTO app.likes (post_id, member_id, counts_in_public)
SELECT post.id, pg_temp.m(draw.member), true
FROM (
  SELECT 1 + floor(total * random())::int AS n, 1 + floor(5000 * random())::int AS member
  FROM generate_series(1, 150000), public_post_count
) AS draw
JOIN public_post AS post ON post.n = draw.n
ON CONFLICT DO NOTHING;
INSERT INTO app.comments (post_id, author_id, text)
SELECT post.id, pg_temp.m(draw.member), 'Profile comment ' || draw.k
FROM (
  SELECT k, 1 + floor(total * random())::int AS n, 1 + floor(5000 * random())::int AS member
  FROM generate_series(1, 30000) AS k, public_post_count
) AS draw
JOIN public_post AS post ON post.n = draw.n;

-- Each member's inbox: the newest 300 posts they may see from people they follow (AD-25), as the
-- publish step and the daily trim leave it.
INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
SELECT ranked.member_id, ranked.post_id, ranked.author_id, ranked.published_on, ranked.day_rank
FROM (
  SELECT follow.follower_id AS member_id, post.id AS post_id, post.author_id, post.published_on, post.day_rank,
         row_number() OVER (PARTITION BY follow.follower_id ORDER BY post.published_on DESC, post.day_rank DESC, post.id DESC) AS n
  FROM app.follows AS follow
  JOIN app.posts AS post ON post.author_id = follow.followed_id AND post.status = 'live'
  WHERE post.audience = 'public'
     OR (post.audience = 'friends' AND EXISTS (
       SELECT 1 FROM app.follows AS back WHERE back.follower_id = follow.followed_id AND back.followed_id = follow.follower_id
     ))
) AS ranked
WHERE ranked.n <= 300;

-- The hourly totals and post ranks, as the jobs leave them.
SELECT private.refresh_place_stats(true);
SELECT private.refresh_post_ranks();

ALTER TABLE app.follows ENABLE TRIGGER analytics_facts;
ALTER TABLE app.likes ENABLE TRIGGER analytics_facts;
ALTER TABLE app.posts ENABLE TRIGGER analytics_facts;
ALTER TABLE app.ratings ENABLE TRIGGER ratings_record_signals;

COMMIT;

ANALYZE;

SELECT
  (SELECT count(*) FROM app.members) AS members,
  (SELECT count(*) FROM app.follows) AS follows,
  (SELECT count(*) FROM app.follows WHERE follower_id = '00000000-0000-4000-a000-000000000001') AS heavy_follows,
  (SELECT count(*) FROM app.follows WHERE follower_id = '00000000-0000-4000-a000-000000000fa0') AS typical_follows,
  (SELECT count(*) FROM app.places) AS places,
  (SELECT count(*) FROM app.posts) AS posts,
  (SELECT count(*) FROM app.posts WHERE place_id = '00000000-0000-4000-b000-000000000001') AS busiest_place_posts,
  (SELECT count(*) FROM app.likes) AS likes,
  (SELECT count(*) FROM app.feed_items) AS inbox_rows;
