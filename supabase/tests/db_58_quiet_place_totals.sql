-- DB-58 quiet-place totals (EC-99): with quiet_daily on, a place with under 10 people counted keeps
-- its verdict, price and score through the hourly runs until the daily run; busy places, post
-- counts and the beta's default (off) stay hourly.
BEGIN;
SELECT plan(15);

-- Live posts are fixtures here: bulk mode with no member signed in (DB-34).
SELECT set_config('now.bulk_mode', 'on', true);

INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000058' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated',
       '2348000058' || lpad(n::text, 2, '0')
FROM generate_series(1, 8) AS n;
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-0000000058' || lpad(n::text, 2, '0'))::uuid, 'db58_' || n FROM generate_series(1, 8) AS n;
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000058' || lpad(p_n::text, 2, '0'))::uuid;
$$;
INSERT INTO app.places (id, name, category_id, geom, source, status)
VALUES ('00000000-0000-4000-8000-0000000058a1', 'Quiet Spot', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.47, 6.45), 4326), 'team', 'live');
-- A public post two hours old, live, with its author's rating of the place.
CREATE FUNCTION pg_temp.post(p_n int, p_member int, p_verdict text, p_price text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_post uuid := ('00000000-0000-4000-8000-0000000059' || lpad(p_n::text, 2, '0'))::uuid;
BEGIN
  INSERT INTO app.posts (id, client_id, author_id, place_id, audience, status, publish_at, published_on, day_rank, created_at)
  VALUES (v_post, v_post, pg_temp.m(p_member), '00000000-0000-4000-8000-0000000058a1', 'public', 'live',
          now() - interval '2 hours', current_date, p_n, now() - interval '2 hours');
  INSERT INTO app.ratings (member_id, place_id, verdict, price_bucket, source, source_id, status, active_from, created_at)
  VALUES (pg_temp.m(p_member), '00000000-0000-4000-8000-0000000058a1', p_verdict, p_price, 'post', v_post, 'active',
          now() - interval '2 hours', now() - interval '2 hours');
END;
$$;
CREATE FUNCTION pg_temp.stats() RETURNS app.place_stats LANGUAGE sql AS $$
  SELECT * FROM app.place_stats WHERE place_id = '00000000-0000-4000-8000-0000000058a1';
$$;
CREATE FUNCTION pg_temp.ranking(p_change jsonb) RETURNS void LANGUAGE sql AS $$
  UPDATE app.app_config SET value = value || p_change WHERE key = 'place_ranking';
$$;

SELECT is(
  (SELECT value -> 'quiet_daily' FROM app.app_config WHERE key = 'place_ranking'), 'false'::jsonb,
  'off in the beta: totals stay hourly, as the founders accepted'
);
SELECT ok(NOT (api.get_app_config() ? 'place_ranking'), 'and the setting is never published');

SELECT pg_temp.post(n, n, 'worth_it', '10k_20k') FROM generate_series(1, 4) AS n;
SELECT private.refresh_place_stats();
SELECT is((pg_temp.stats()).worth_rate, 1::numeric, 'four people, all worth it');

-- Off: the next hourly run moves the verdict at once.
SELECT pg_temp.post(5, 5, 'no', '35k_plus');
SELECT private.refresh_place_stats();
SELECT is((pg_temp.stats()).worth_rate, 0.8::numeric, 'with the setting off, an hourly run moves the verdict');

-- On: a quiet place's verdict and price wait for the daily run.
SELECT pg_temp.ranking('{"quiet_daily": true}');
SELECT pg_temp.post(6, 6, 'no', '35k_plus');
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT row(round(s.worth_rate, 3), s.raters, s.eligible_public_post_count)::text FROM pg_temp.stats() AS s),
  '(0.800,5,6)', 'with it on, an hourly run keeps a quiet place''s verdict, but its post count moves'
);
SELECT is((pg_temp.stats()).price_givers, 5, 'its price waits too');
SELECT is(private.refresh_place_stats(true) > 0, true, 'the daily run');
SELECT is(
  (SELECT row(round(s.worth_rate, 3), s.raters)::text FROM pg_temp.stats() AS s),
  '(0.667,6)', 'moves them'
);
SELECT is(private.refresh_place_stats(), 0, 'and a later hourly run with nothing new changes nothing');

-- A removal releases the hold at once (review M2).
SELECT pg_temp.post(8, 8, 'no');
SELECT private.refresh_place_stats();
SELECT is((pg_temp.stats()).raters, 6, 'a new rating at a quiet place waits for the night');
UPDATE app.posts SET status = 'removed' WHERE id = '00000000-0000-4000-8000-000000005901';
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT row(round(s.worth_rate, 3), s.raters)::text FROM pg_temp.stats() AS s),
  '(0.500,6)', 'but a removed post takes its rating out at the next hourly run'
);
SELECT private.refresh_place_stats(true);

-- The threshold can't go below 10; signal_weight is still DB-18's stub,
-- so every person counts the same.)
SELECT pg_temp.ranking('{"quiet_contributors": 5}');
SELECT pg_temp.post(7, 7, 'worth_it');
SELECT private.refresh_place_stats();
SELECT is((pg_temp.stats()).raters, 6, 'a threshold set below 10 still counts as 10, so 7 people is quiet');
SELECT pg_temp.ranking('{"quiet_daily": false}');
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT row(round(s.worth_rate, 3), s.raters)::text FROM pg_temp.stats() AS s),
  '(0.571,7)', 'with the setting off again, every place refreshes hourly'
);
SELECT pg_temp.ranking('{"quiet_daily": true}');

-- Founders switch it through set_app_config, which keeps its shape.
SELECT is(
  private.set_app_config('place_ranking', (SELECT value || '{"quiet_daily": false}'::jsonb FROM app.app_config WHERE key = 'place_ranking')) -> 'quiet_daily',
  'true'::jsonb, 'a founder can switch it'
);
SELECT throws_ok(
  $$SELECT private.set_app_config('place_ranking', (SELECT value || '{"quiet_daily": "yes"}'::jsonb FROM app.app_config WHERE key = 'place_ranking'))$$,
  'PT400', NULL, 'but only to true or false'
);

SELECT * FROM finish();
ROLLBACK;
