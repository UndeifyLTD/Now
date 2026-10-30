-- DB-37 place totals: eligible public posts only (P16), people not posts, held ratings and inactive
-- or private accounts left out (FR-POST-16), an hour before anything counts (AD-12), no summary
-- below 3 posts or price below 3 givers (NFR-PRIV-12), the 6-month price window (FR-PLC-15), the
-- smoothed ranking (FR-MAP-04), pins (FR-MAP-03), and nothing for the API roles.
BEGIN;
SELECT plan(32);

-- Live posts are fixtures here: bulk mode with no member signed in (DB-34).
SELECT set_config('now.bulk_mode', 'on', true);

-- 3701-3705 and 3708-3710 are active public members; 3706 has a private account; 3707 is banned.
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000037' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated',
       '2348000037' || lpad(n::text, 2, '0')
FROM generate_series(1, 10) AS n;
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-0000000037' || lpad(n::text, 2, '0'))::uuid, 'db37_' || n FROM generate_series(1, 10) AS n;
UPDATE app.members SET is_private = true WHERE id = '00000000-0000-4000-8000-000000003706';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000037' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.pl(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000037a' || p_n)::uuid;
$$;
INSERT INTO app.places (id, name, category_id, geom, source, status, added_by)
VALUES
  (pg_temp.pl(1), 'Totals Live', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.47, 6.44), 4326), 'team', 'live', NULL),
  (pg_temp.pl(2), 'Totals Pending', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.48, 6.44), 4326), 'member', 'pending', pg_temp.m(1)),
  (pg_temp.pl(3), 'Totals Closed', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.49, 6.44), 4326), 'team', 'closed', NULL),
  (pg_temp.pl(4), 'Totals Small', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.50, 6.44), 4326), 'team', 'live', NULL),
  (pg_temp.pl(5), 'Totals Mixed', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.51, 6.44), 4326), 'team', 'live', NULL),
  (pg_temp.pl(6), 'Totals Timed', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.52, 6.44), 4326), 'team', 'live', NULL),
  (pg_temp.pl(7), 'Totals One Fan', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.53, 6.44), 4326), 'team', 'live', NULL);

-- A live post written p_age ago, with a photo if asked, and its author's rating of the place.
CREATE FUNCTION pg_temp.post(
  p_n int, p_member int, p_place int, p_verdict text, p_price text DEFAULT NULL, p_audience text DEFAULT 'public',
  p_age interval DEFAULT interval '2 hours', p_photo boolean DEFAULT false, p_visited date DEFAULT NULL,
  p_rating_status text DEFAULT 'active', p_live_age interval DEFAULT NULL
) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE
  v_post uuid := ('00000000-0000-4000-8000-0000000038' || lpad(to_hex(p_n), 2, '0'))::uuid;
BEGIN
  INSERT INTO app.posts (id, client_id, author_id, place_id, audience, status, publish_at, published_on, day_rank, visited_month, created_at)
  VALUES (v_post, v_post, pg_temp.m(p_member), pg_temp.pl(p_place), p_audience, 'live', now() - COALESCE(p_live_age, p_age),
          current_date, p_n, p_visited, now() - p_age);
  IF p_photo THEN
    INSERT INTO app.photos (id, owner_id) VALUES (v_post, pg_temp.m(p_member));
    INSERT INTO app.post_photos (post_id, photo_id, position, location_result) VALUES (v_post, v_post, 1, 'matches');
  END IF;
  INSERT INTO app.ratings (member_id, place_id, verdict, price_bucket, source, source_id, status, active_from, created_at)
  VALUES (pg_temp.m(p_member), pg_temp.pl(p_place), p_verdict, p_price, 'post', v_post, p_rating_status,
          CASE WHEN p_rating_status = 'active' THEN now() - p_age END, now() - p_age)
  ON CONFLICT DO NOTHING;
  RETURN v_post;
END;
$$;
CREATE FUNCTION pg_temp.stats(p_place int) RETURNS app.place_stats LANGUAGE sql AS $$
  SELECT * FROM app.place_stats WHERE place_id = pg_temp.pl(p_place);
$$;

-- Closed to the API roles, and the settings are not published.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_table_privilege(r.role_name, 'app.place_stats', 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  ),
  'API roles have no rights on place_stats'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['private.refresh_place_stats(boolean)', 'private.eligible_public_posts()']) AS f(signature)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_function_privilege(r.role_name, f.signature, 'EXECUTE')
  ),
  'API roles can''t run the refresh'
);
SELECT ok(NOT (api.get_app_config() ? 'place_ranking'), 'the ranking numbers are never published');

-- Two eligible posts: not enough for a summary.
SELECT pg_temp.post(1, 1, 1, 'worth_it', 'under_10k', p_photo => true);
SELECT pg_temp.post(2, 2, 1, 'worth_it', '10k_20k');
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT row(eligible_public_post_count, raters, worth_rate, price_givers, price_median, public_pin)::text FROM pg_temp.stats(1)),
  '(2,2,,2,,t)',
  'below 3 eligible posts there is no verdict, and below 3 price-givers no price; the place is pinned'
);

-- What never counts.
SELECT pg_temp.post(3, 10, 1, 'worth_it', 'under_10k', p_audience => 'friends');
SELECT pg_temp.post(4, 6, 1, 'worth_it', 'under_10k');
SELECT pg_temp.post(5, 7, 1, 'worth_it', 'under_10k');
UPDATE app.members SET status = 'banned' WHERE id = pg_temp.m(7);
SELECT pg_temp.post(6, 5, 1, 'worth_it', 'under_10k', p_age => interval '10 minutes');
SELECT pg_temp.post(7, 8, 1, 'worth_it', 'under_10k', p_rating_status => 'held');
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT row(eligible_public_post_count, raters, price_givers)::text FROM pg_temp.stats(1)),
  '(2,2,2)',
  'a friends post, a private account, a banned member, a post under an hour old and a held rating change nothing'
);

-- A third eligible post brings the summary.
SELECT pg_temp.post(8, 3, 1, 'no', '20k_35k', p_audience => 'public');
SELECT private.refresh_place_stats();
SELECT ok(
  (SELECT eligible_public_post_count = 3 AND raters = 3 AND worth_rate = 2.0 / 3 FROM pg_temp.stats(1)),
  'with 3 eligible posts the worth-it share shows'
);
SELECT is(
  (SELECT row(price_givers, price_median)::text FROM pg_temp.stats(1)), '(3,10k_20k)',
  'and with 3 price-givers the middle price bucket'
);
SELECT ok(
  (SELECT raters = 3 AND rater_weight = 1.5 FROM pg_temp.stats(1)),
  'each person counts once, at half weight while their account is new (signal_weight, DB-63)'
);

-- People, not posts.
SELECT pg_temp.post(9, 1, 1, 'no');
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT row(eligible_public_post_count, raters)::text FROM pg_temp.stats(1)), '(4,3)',
  'a second post by the same person adds a post but not a person'
);
SELECT ok((SELECT worth_rate = 2.0 / 3 FROM pg_temp.stats(1)), 'and doesn''t change the verdict');

-- Prices: only visits in the last 6 months, a missing price never zero.
SELECT pg_temp.post(10, 9, 1, 'mid', '35k_plus', p_visited => (date_trunc('month', private.lagos_date()::timestamp) - interval '7 months')::date);
SELECT pg_temp.post(11, 4, 1, 'mid');
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT row(raters, price_givers, price_median)::text FROM pg_temp.stats(1)), '(5,3,10k_20k)',
  'a price from a visit 7 months ago and a post with no price are not price-givers'
);

-- Weights (F-17): young accounts count half, through signal_weight.
CREATE OR REPLACE FUNCTION private.signal_weight(p_member uuid, p_place uuid) RETURNS numeric LANGUAGE sql STABLE SET search_path = '' AS $f$
  SELECT CASE WHEN p_member = '00000000-0000-4000-8000-000000003704' THEN 0.5 ELSE 1 END::numeric;
$f$;
SELECT private.refresh_place_stats();
SELECT ok(
  (SELECT raters = 5 AND rater_weight = 4.5 AND worth_weighted = 2 FROM pg_temp.stats(1)), 'a half-weight person counts half'
);

-- The ranking is smoothed: a place with one Worth it doesn't top the map.
SELECT pg_temp.post(12, 1, 4, 'worth_it');
SELECT private.refresh_place_stats();
SELECT ok(
  (SELECT score > 0 AND score < 1 AND worth_rate IS NULL FROM pg_temp.stats(4)),
  'one Worth it gives a score pulled towards the average, and no verdict'
);
SELECT ok(
  (SELECT s4.score < 1 AND s1.score BETWEEN 0 AND 1 FROM pg_temp.stats(4) AS s4, pg_temp.stats(1) AS s1),
  'every score is between 0 and 1'
);

-- Unchecked and closed places.
SELECT pg_temp.post(13, 1, 2, 'worth_it', p_photo => true);
SELECT pg_temp.post(14, 2, 3, 'worth_it', p_photo => true);
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT row(eligible_public_post_count, public_pin)::text FROM pg_temp.stats(2)), '(0,f)',
  'a member''s unchecked place has no public totals and no pin'
);
SELECT is(
  (SELECT row(eligible_public_post_count, public_pin)::text FROM pg_temp.stats(3)), '(1,f)',
  'a closed place keeps its totals but is never a pin'
);
SELECT is((SELECT public_pin FROM pg_temp.stats(4)), false, 'a place with no photo is never a pin');

-- Removals take effect at the next refresh.
UPDATE app.posts SET status = 'removed' WHERE id = '00000000-0000-4000-8000-000000003808';
SELECT private.refresh_place_stats();
SELECT ok(
  (SELECT raters = 4 AND worth_rate IS NOT NULL FROM pg_temp.stats(1)), 'a removed post takes its person out'
);
UPDATE app.posts SET status = 'removed' WHERE place_id = pg_temp.pl(4);
UPDATE app.posts SET created_at = now() - interval '200 days' WHERE place_id = pg_temp.pl(4);
UPDATE app.ratings SET created_at = now() - interval '200 days' WHERE place_id = pg_temp.pl(4);
SELECT private.refresh_place_stats();
SELECT is((SELECT raters FROM pg_temp.stats(4)), 0, 'a place with public totals is refreshed hourly, so a removal shows within the hour');
SELECT private.refresh_place_stats(true);
SELECT is(
  (SELECT row(eligible_public_post_count, raters, worth_rate, public_pin)::text FROM pg_temp.stats(4)), '(0,0,,f)',
  'the nightly refresh resets it, so nothing stale stays public'
);
SELECT is(private.refresh_place_stats(true), 0, 'a refresh with nothing new changes no row');

-- A verdict given on a private post never counts because an older public post exists (review H1):
-- the public post's own rating was replaced by the friends post's after 30 days.
SELECT pg_temp.post(15, 2, 5, 'worth_it', 'under_10k', p_age => interval '40 days', p_rating_status => 'superseded');
SELECT pg_temp.post(16, 2, 5, 'no', '35k_plus', p_audience => 'friends');
-- A rating given on a friends post and then shown on a later public post (DB-33 reuse) is public.
SELECT pg_temp.post(17, 3, 5, 'worth_it', p_audience => 'friends', p_age => interval '2 days');
SELECT pg_temp.post(18, 3, 5, 'no', p_age => interval '1 day');
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT row(eligible_public_post_count, raters)::text FROM pg_temp.stats(5)), '(1,1)',
  'a private verdict never reaches public totals; a verdict shown on a public post does'
);
SELECT is(
  (SELECT worth_weighted FROM pg_temp.stats(5)), 1::numeric, 'and the verdict counted is the one the public post shows'
);

-- An hour from going live, not only from writing (NFR-PRIV-10).
SELECT pg_temp.post(19, 5, 6, 'worth_it', p_age => interval '3 hours', p_live_age => interval '10 minutes');
SELECT private.refresh_place_stats();
SELECT is((SELECT raters FROM pg_temp.stats(6)), 0, 'a timed post written long ago counts only an hour after it goes live');

-- A verdict needs 3 people, not 3 posts by one (FR-MAP-12).
SELECT pg_temp.post(20, 9, 7, 'worth_it');
SELECT pg_temp.post(21, 9, 7, 'worth_it');
SELECT pg_temp.post(22, 9, 7, 'worth_it');
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT row(eligible_public_post_count, raters, worth_rate)::text FROM pg_temp.stats(7)), '(3,1,)',
  'three posts by one person show no verdict'
);

-- Settings: the floors hold whatever is set, and bad settings fail closed.
UPDATE app.app_config SET value = value || '{"min_summary_posts": 1, "min_price_givers": 0, "prior_ratings": 0}'::jsonb
WHERE key = 'place_ranking';
SELECT lives_ok($$SELECT private.refresh_place_stats(true)$$, 'a prior of 0 can''t divide by zero');
SELECT is(
  (SELECT row(worth_rate, price_median)::text FROM pg_temp.stats(7)), '(,)',
  'and the privacy floors of 3 hold even when set lower'
);
UPDATE app.app_config SET value = value || '{"min_summary_posts": "abc"}'::jsonb WHERE key = 'place_ranking';
SELECT throws_ok($$SELECT private.refresh_place_stats()$$, 'P0001', 'server error', 'a malformed setting fails closed');
UPDATE app.app_config SET value = '{"prior_ratings": 5, "score_days": 90, "price_days": 183, "min_summary_posts": 3, "min_price_givers": 3, "tag_opposites": [["chill", "turn_up"]], "mixed_margin": 0.2, "price_varies_spread": 2}'::jsonb
WHERE key = 'place_ranking';

-- Saves and "Been here" never count: there is no input for them (P16). The settings are needed.
UPDATE app.app_config SET value = value || '{"min_summary_posts": 6}'::jsonb WHERE key = 'place_ranking';
SELECT private.refresh_place_stats(true);
SELECT is((SELECT worth_rate FROM pg_temp.stats(1)), NULL::numeric, 'the summary threshold is a founder setting');
DELETE FROM app.app_config WHERE key = 'place_ranking';
SELECT throws_ok($$SELECT private.refresh_place_stats()$$, 'P0001', 'server error', 'without its settings the refresh fails closed');

SELECT is(
  (SELECT array_agg(jobname || ' ' || schedule ORDER BY jobname) FROM cron.job WHERE jobname LIKE 'refresh_place_stats%'),
  ARRAY['refresh_place_stats 5 * * * *', 'refresh_place_stats_all 40 2 * * *'],
  'hourly at :05, and nightly for every place'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'app' AND table_name = 'place_stats'
              AND data_type LIKE 'timestamp%'),
  'no refresh time is stored'
);

SELECT * FROM finish();
ROLLBACK;
