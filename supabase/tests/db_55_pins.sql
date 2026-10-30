-- DB-55 map pins (AD-11; FR-MAP-03, 05, 06, 07, 10; NFR-PRIV-12): the shared tile through the edge
-- function only, from public posts with a photo, re-checked when read, totals past their
-- thresholds and nothing attributable; follow pins per member, only from posts they may see.
-- Tile 12/2086/1974 covers longitude 3.3398 to 3.4277 and latitude 6.4026 to 6.4900 (computed
-- with the standard web-map formula in Node).
BEGIN;
SELECT plan(22);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'follow_pins';

-- 1 public poster. 2 a private account, friends with 3. 3 the viewer. 4 muted by 3.
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000550' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000550' || lpad(n::text, 2, '0')
FROM generate_series(1, 4) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000551' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000550' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 4) AS n;
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username, is_private)
SELECT ('00000000-0000-4000-8000-0000000550' || lpad(n::text, 2, '0'))::uuid, 'db55_' || n, n = 2
FROM generate_series(1, 4) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db55_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT ('00000000-0000-4000-8000-0000000550' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.id(p_label text) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT md5('db55:' || p_label)::uuid
$$;
INSERT INTO app.follows (follower_id, followed_id) VALUES
  (pg_temp.m(3), pg_temp.m(1)), (pg_temp.m(3), pg_temp.m(2)), (pg_temp.m(2), pg_temp.m(3)), (pg_temp.m(3), pg_temp.m(4));
INSERT INTO app.mutes (member_id, muted_id) VALUES (pg_temp.m(3), pg_temp.m(4));

-- Places: a (pinned, good totals), b (pinned an hour ago, its public post since hidden), c (outside
-- the tile), d (a café), e (cheap), f (pending), g (private 2's friends-only post), h (muted 4's),
-- i (1's post with no photo).
INSERT INTO app.places (id, name, category_id, geom, source, status)
SELECT pg_temp.id(label), 'DB-55 ' || label, category,
       extensions.ST_SetSRID(extensions.ST_MakePoint(lng, 6.45), 4326), 'team', status
FROM (VALUES ('a', 'restaurant', 3.40, 'live'), ('b', 'restaurant', 3.41, 'live'), ('c', 'restaurant', 3.45, 'live'),
             ('d', 'cafe', 3.39, 'live'), ('e', 'restaurant', 3.38, 'live'), ('f', 'restaurant', 3.37, 'pending'),
             ('g', 'restaurant', 3.36, 'live'), ('h', 'restaurant', 3.35, 'live'), ('i', 'restaurant', 3.355, 'live'))
  AS p (label, category, lng, status);
UPDATE app.places SET added_by = pg_temp.m(1) WHERE id = pg_temp.id('f');

SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, status, publish_at, published_on, day_rank)
SELECT pg_temp.id('post_' || label), pg_temp.id('post_' || label), pg_temp.m(author), pg_temp.id(label), audience, status, now(), current_date, 0
FROM (VALUES ('a', 1, 'public', 'live'), ('b', 1, 'public', 'hidden'), ('c', 1, 'public', 'live'),
             ('d', 1, 'public', 'live'), ('e', 1, 'public', 'live'), ('f', 1, 'public', 'live'),
             ('g', 2, 'friends', 'live'), ('h', 4, 'public', 'live'), ('i', 1, 'public', 'live'))
  AS p (label, author, audience, status);
SELECT set_config('now.bulk_mode', '', true);
INSERT INTO app.photos (id, owner_id, status)
SELECT pg_temp.id('photo_' || label), post.author_id, 'attached'
FROM unnest(ARRAY['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']) AS label
JOIN app.posts AS post ON post.id = pg_temp.id('post_' || label);
INSERT INTO app.post_photos (post_id, photo_id, position, location_result)
SELECT pg_temp.id('post_' || label), pg_temp.id('photo_' || label), 1, 'unknown'
FROM unnest(ARRAY['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']) AS label;
INSERT INTO app.ratings (member_id, place_id, verdict, price_bucket, source, source_id, status, active_from)
VALUES (pg_temp.m(1), pg_temp.id('e'), 'worth_it', 'under_10k', 'post', pg_temp.id('post_e'), 'active', now());

-- The hourly totals as DB-37 left them: a past its thresholds, the rest below.
INSERT INTO app.place_stats (place_id, eligible_public_post_count, raters, rater_weight, worth_weighted, worth_rate, price_givers, price_median, score, public_pin)
VALUES
  (pg_temp.id('a'), 6, 6, 6, 5, 5 / 6.0, 4, '10k_20k', 0.9, true),
  (pg_temp.id('b'), 1, 1, 1, 1, NULL, 1, NULL, 0.5, true),
  (pg_temp.id('c'), 1, 1, 1, 1, NULL, 1, NULL, 0.5, true),
  (pg_temp.id('d'), 1, 1, 1, 1, NULL, 1, NULL, 0.4, true),
  (pg_temp.id('e'), 3, 3, 3, 3, 1, 3, 'under_10k', 0.3, true),
  (pg_temp.id('f'), 1, 1, 1, 1, NULL, 1, NULL, 0.2, true);

CREATE TEMP TABLE db55_key AS SELECT secret FROM private.edge_keys() ORDER BY tag DESC LIMIT 1;
CREATE FUNCTION pg_temp.as_guest() RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', '{"role": "anon"}', true),
         set_config('request.headers', jsonb_build_object('x-now-edge-key', (SELECT secret FROM db55_key))::text, true);
$$;
CREATE FUNCTION pg_temp.as_member(p_n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.headers', '', true),
         set_config('request.jwt.claims', json_build_object(
           'sub', pg_temp.m(p_n), 'session_id', ('00000000-0000-4000-8000-0000000551' || lpad(p_n::text, 2, '0'))::uuid, 'role', 'authenticated'
         )::text, true);
$$;
CREATE FUNCTION pg_temp.sorted(p_names text[]) RETURNS text[] LANGUAGE sql AS $$
  SELECT COALESCE(array_agg(n ORDER BY n), '{}') FROM unnest(p_names) AS n;
$$;
CREATE FUNCTION pg_temp.names(p_pins jsonb) RETURNS text[] LANGUAGE sql AS $$
  SELECT COALESCE(array_agg(f -> 'properties' ->> 'name' ORDER BY ord), '{}')
  FROM jsonb_array_elements(p_pins -> 'features') WITH ORDINALITY AS x (f, ord);
$$;

SELECT ok(
  has_function_privilege('anon', 'api.get_pins_tile(integer, integer, integer, text)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'api.get_pins_tile(integer, integer, integer, text)', 'EXECUTE')
    AND has_function_privilege('authenticated', 'api.get_follow_pins(double precision, double precision, double precision, double precision, text)', 'EXECUTE')
    AND NOT has_function_privilege('anon', 'api.get_follow_pins(double precision, double precision, double precision, double precision, text)', 'EXECUTE'),
  'tiles are for the edge function (shared, no token); follow pins for members only'
);

-- The shared tile.
SELECT pg_temp.as_guest();
CREATE TEMP TABLE db55_tile AS SELECT api.get_pins_tile(12, 2086, 1974, NULL) AS pins;
SELECT is(pg_temp.names((SELECT pins FROM db55_tile)), ARRAY['DB-55 a', 'DB-55 d', 'DB-55 e'],
  'live places in the tile with a public photo post, best first; not a hidden post''s place, a pending place, one outside the tile or one never counted');
SELECT is(
  (SELECT pins -> 'features' -> 0 FROM db55_tile),
  jsonb_build_object(
    'type', 'Feature',
    'geometry', jsonb_build_object('type', 'Point', 'coordinates', jsonb_build_array(3.40, 6.45)),
    'properties', jsonb_build_object(
      'id', pg_temp.id('a'), 'public_id', (SELECT public_id FROM app.places WHERE id = pg_temp.id('a')),
      'name', 'DB-55 a', 'category', 'restaurant', 'chip', 'eat', 'worth_10', 8, 'raters', 6, 'price', '10k_20k'
    )
  ),
  'a pin is GeoJSON with the place, its category and rounded totals; no score, weight or author'
);
SELECT is((SELECT pins -> 'features' -> 1 -> 'properties' -> 'raters' FROM db55_tile), 'null'::jsonb,
  'below the threshold there is no verdict and no count of raters');
SELECT is(pg_temp.names(api.get_pins_tile(12, 2086, 1974, 'cafes')), ARRAY['DB-55 d'], 'a chip filters by category');
SELECT is(pg_temp.names(api.get_pins_tile(12, 2086, 1974, 'free_or_cheap')), ARRAY['DB-55 e'], 'free or cheap filters by the public price');
UPDATE app.members SET is_private = true WHERE id = pg_temp.m(1);
SELECT is(pg_temp.names(api.get_pins_tile(12, 2086, 1974, NULL)), '{}'::text[],
  'a poster going private drops their pins at once, before the hourly count (FR-MAP-10)');
UPDATE app.members SET is_private = false WHERE id = pg_temp.m(1);
SELECT is(pg_temp.names(api.get_pins_tile(12, 2085, 1974, NULL)), '{}'::text[], 'the next tile west has none of them');
SELECT throws_ok($$SELECT api.get_pins_tile(9, 260, 246, NULL)$$, 'PT400', NULL, 'zoom below 10 is refused');
SELECT throws_ok($$SELECT api.get_pins_tile(12, 4096, 1974, NULL)$$, 'PT400', NULL, 'a tile off the map is refused');
SELECT throws_ok($$SELECT api.get_pins_tile(12, 2086, 1974, 'bars')$$, 'PT400', NULL, 'an unknown filter is refused');
SELECT set_config('request.headers', '', true);
SELECT throws_ok($$SELECT api.get_pins_tile(12, 2086, 1974, NULL)$$, 'PT404', NULL, 'straight from the public key: not found');

-- Follow pins.
SELECT pg_temp.as_member(3);
CREATE TEMP TABLE db55_follow AS SELECT api.get_follow_pins(3.3, 6.4, 3.5, 6.5, NULL) AS pins;
SELECT is(pg_temp.sorted(pg_temp.names((SELECT pins FROM db55_follow))), ARRAY['DB-55 a', 'DB-55 c', 'DB-55 d', 'DB-55 e', 'DB-55 g'],
  'places where people I follow posted with a photo, that I may see; not a muted author, a hidden post, a pending place or a post with no photo');
SELECT is(
  (SELECT f -> 'properties' FROM jsonb_array_elements((SELECT pins -> 'features' FROM db55_follow)) AS f WHERE f -> 'properties' ->> 'name' = 'DB-55 g'),
  jsonb_build_object('id', pg_temp.id('g'), 'public_id', (SELECT public_id FROM app.places WHERE id = pg_temp.id('g')),
    'name', 'DB-55 g', 'category', 'restaurant', 'chip', 'eat', 'people', 1),
  'a friend''s friends-only post makes a pin for me, with a count of people and no totals'
);
SELECT is(pg_temp.names(api.get_follow_pins(3.3, 6.4, 3.5, 6.5, 'free_or_cheap')), ARRAY['DB-55 e'], 'free or cheap: a post I can see rated under 10k');
SELECT is(pg_temp.names(api.get_follow_pins(3.3, 6.4, 3.5, 6.5, 'cafes')), ARRAY['DB-55 d'], 'chips filter');
SELECT pg_temp.as_member(1);
SELECT is(pg_temp.names(api.get_follow_pins(3.3, 6.4, 3.5, 6.5, NULL)), '{}'::text[], 'someone who follows nobody gets no pins');
SELECT pg_temp.as_member(3);
DELETE FROM app.follows WHERE follower_id = pg_temp.m(2) AND followed_id = pg_temp.m(3);
SELECT ok(NOT ('DB-55 g' = ANY (pg_temp.names(api.get_follow_pins(3.3, 6.4, 3.5, 6.5, NULL)))),
  'no longer a friend: the friends-only pin goes');
SELECT throws_ok($$SELECT api.get_follow_pins(3.0, 6.0, 4.5, 6.5, NULL)$$, 'PT400', NULL, 'a box over 1 degree is refused');
SELECT throws_ok($$SELECT api.get_follow_pins(3.5, 6.4, 3.3, 6.5, NULL)$$, 'PT400', NULL, 'a box inside out is refused');
SELECT throws_ok($$SELECT api.get_follow_pins(NULL, 6.4, 3.5, 6.5, NULL)$$, 'PT400', NULL, 'a box with a side missing is refused');
SELECT set_config('request.jwt.claims', '{"role": "anon"}', true);
SELECT throws_ok($$SELECT api.get_follow_pins(3.3, 6.4, 3.5, 6.5, NULL)$$, NULL, NULL, 'a guest gets no follow pins');

SELECT * FROM finish();
ROLLBACK;
