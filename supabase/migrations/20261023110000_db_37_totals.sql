-- DB-37: place totals (system architecture AD-12, F-08, F-17; FR-PLC-04, FR-PLC-08, FR-PLC-15,
-- FR-MAP-03, FR-MAP-04, FR-MAP-12, FR-POST-16, NFR-PRIV-10, NFR-PRIV-12). app.place_stats holds
-- each place's public totals, worked out hourly at a fixed minute from eligible public posts only,
-- never from saves, "Been here" taps or posts a stranger can't see. No API role can read it: pins
-- (DB-55) and place reads (DB-38) take only fields already past their thresholds. No refresh time
-- is stored or shown. Tag summaries and "Varies" are DB-52's. Drafted by Claude for Tolu, 2026-10-23.
BEGIN;

-- The ranking numbers are founder settings tuned in the beta (FR-MAP-04), kept with the others
-- but never published (get_app_config leaves this key out). The refresh never lets the two
-- privacy floors go below 3, nor prior_ratings below 1:
--   prior_ratings      imaginary average ratings each place starts with, so small samples
--                      don't top the map
--   score_days         the ranking window
--   price_days         the price window, by visit date (FR-PLC-15, P17)
--   min_summary_posts  eligible public posts before any summary shows (FR-PLC-04, FR-MAP-12)
--   min_price_givers   distinct people who gave a price before a price shows (NFR-PRIV-12)
INSERT INTO app.app_config (key, value)
VALUES ('place_ranking', '{"prior_ratings": 5, "score_days": 90, "price_days": 183, "min_summary_posts": 3, "min_price_givers": 3}'::jsonb)
ON CONFLICT (key) DO NOTHING;

CREATE OR REPLACE FUNCTION api.get_app_config()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  WITH cap_state AS (
    SELECT
      COALESCE(
        bool_or(
          config.key = 'ai_limits'
          AND jsonb_typeof(config.value -> 'monthly_cap_usd') = 'number'
          AND (config.value ->> 'monthly_cap_usd')::numeric > 0
        ),
        false
      ) AS ai_cap_ready,
      COALESCE(
        bool_or(
          config.key = 'sms_limits'
          AND CASE
            WHEN jsonb_typeof(config.value -> 'monthly_cap_usd') = 'number'
              THEN (config.value ->> 'monthly_cap_usd')::numeric > 0
            ELSE false
          END
        ),
        false
      ) AS sms_cap_ready,
      COALESCE(
        bool_or(
          config.key = 'sms_limits'
          AND CASE
            WHEN jsonb_typeof(config.value -> 'foreign_monthly_cap_usd') = 'number'
              THEN (config.value ->> 'foreign_monthly_cap_usd')::numeric > 0
            ELSE false
          END
        ),
        false
      ) AS foreign_sms_cap_ready
    FROM app.app_config AS config
  )
  SELECT COALESCE(
    pg_catalog.jsonb_object_agg(
      config.key,
      CASE
        WHEN config.key = 'ai_search_enabled' AND NOT cap_state.ai_cap_ready THEN 'false'::jsonb
        WHEN config.key = 'signups_enabled' AND NOT cap_state.sms_cap_ready THEN 'false'::jsonb
        WHEN config.key = 'sms_limits' THEN
          config.value || pg_catalog.jsonb_build_object(
            'foreign_codes_enabled', cap_state.foreign_sms_cap_ready
          )
        ELSE config.value
      END
      ORDER BY config.key
    ),
    '{}'::jsonb
  )
  FROM app.app_config AS config
  CROSS JOIN cap_state
  -- Server-only settings (DB-37): the ranking numbers are not published.
  WHERE config.key <> 'place_ranking'
$function$;

-- One row per place with activity. Public outputs only, all from eligible public posts (below):
--   eligible_public_post_count  eligible public posts that carry a counted rating (a post with a
--                               held or replaced rating counts for nothing, FR-POST-16)
--   raters, rater_weight        people (not posts) with an active rating shown on an eligible
--                               public post there (below), and their total
--                               weight through private.signal_weight (half for young accounts,
--                               nothing for held signals: F-17, FR-POST-12, FR-POST-16)
--   worth_weighted              the weight of those who said Worth it
--   worth_rate                  the worth-it share; null until min_summary_posts posts from as
--                               many people (FR-MAP-12)
--   price_givers, price_median  people who gave a price for a visit in the price window, and the
--                               middle bucket; the median is null until min_price_givers
--   top_tags                    the tag summary, filled by DB-52
--   score                       the ranking: the smoothed worth-it share over score_days (FR-MAP-04)
--   public_pin                  a live place with an eligible public post with a photo (FR-MAP-03)
CREATE TABLE app.place_stats (
  place_id uuid PRIMARY KEY REFERENCES app.places (id) ON DELETE CASCADE,
  eligible_public_post_count integer NOT NULL DEFAULT 0 CHECK (eligible_public_post_count >= 0),
  raters integer NOT NULL DEFAULT 0 CHECK (raters >= 0),
  rater_weight numeric NOT NULL DEFAULT 0 CHECK (rater_weight >= 0),
  worth_weighted numeric NOT NULL DEFAULT 0 CHECK (worth_weighted >= 0 AND worth_weighted <= rater_weight),
  worth_rate numeric CHECK (worth_rate BETWEEN 0 AND 1),
  price_givers integer NOT NULL DEFAULT 0 CHECK (price_givers >= 0),
  price_median text CHECK (price_median IN ('under_10k', '10k_20k', '20k_35k', '35k_plus')),
  top_tags jsonb NOT NULL DEFAULT '[]',
  score numeric NOT NULL DEFAULT 0 CHECK (score BETWEEN 0 AND 1),
  public_pin boolean NOT NULL DEFAULT false
);
CREATE INDEX place_stats_pins_idx ON app.place_stats (score DESC) WHERE public_pin;

ALTER TABLE app.place_stats ENABLE ROW LEVEL SECURITY;
CREATE POLICY place_stats_no_direct_api_access
  ON app.place_stats
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.place_stats FROM PUBLIC, anon, authenticated, service_role;

-- An eligible public post (P16, AD-12, NFR-PRIV-10): live, public, by an active member with a
-- public account, written and due at least an hour ago (so neither a "Post now" nor a timed post
-- moves a count while the member may still be there), at a live or closed place (a member's
-- unchecked place is private to the adder and their friends, FR-PLC-07). Its visit date is the
-- month visited for a past visit (FR-POST-15), otherwise the day it went live.
CREATE FUNCTION private.eligible_public_posts()
RETURNS TABLE (post_id uuid, place_id uuid, author_id uuid, visited_on date, has_photo boolean, created_at timestamptz)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT post.id, post.place_id, post.author_id, COALESCE(post.visited_month, post.published_on),
         EXISTS (SELECT 1 FROM app.post_photos AS photo WHERE photo.post_id = post.id), post.created_at
  FROM app.posts AS post
  JOIN app.members AS member ON member.id = post.author_id
  JOIN app.places AS place ON place.id = post.place_id
  WHERE post.status = 'live'
    AND post.audience = 'public'
    AND member.status = 'active'
    AND NOT member.is_private
    AND post.created_at <= pg_catalog.now() - interval '1 hour'
    AND post.publish_at <= pg_catalog.now() - interval '1 hour'
    AND place.status IN ('live', 'closed');
$function$;

-- Works out place_stats (AD-12): hourly for every place with a post or rating in the last
-- score_days or with public totals now (so a ban, a removal or a hold shows within the hour), and
-- nightly (p_all) for every place that has a post or a row. A place whose posts have all gone
-- keeps a row of zeros, so nothing stale stays public. Returns how many rows changed.
CREATE FUNCTION private.refresh_place_stats(p_all boolean DEFAULT false)
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_settings jsonb;
  v_prior numeric;
  v_score_days integer;
  v_price_days integer;
  v_min_posts integer;
  v_min_givers integer;
  v_mean numeric;
  v_count integer;
BEGIN
  SELECT config.value INTO v_settings FROM app.app_config AS config WHERE config.key = 'place_ranking';
  IF v_settings IS NULL OR EXISTS (
    SELECT 1 FROM pg_catalog.unnest(ARRAY['prior_ratings', 'score_days', 'price_days', 'min_summary_posts', 'min_price_givers']) AS key
    WHERE CASE WHEN pg_catalog.jsonb_typeof(v_settings -> key) = 'number' THEN (v_settings ->> key)::numeric < 0 ELSE true END
  ) THEN
    RAISE LOG 'refresh_place_stats: place_ranking settings missing or malformed';
    RAISE EXCEPTION 'server error';
  END IF;
  -- The privacy floors (NFR-PRIV-12) and a prior that can't divide by zero hold whatever is set.
  v_prior := GREATEST((v_settings ->> 'prior_ratings')::numeric, 1);
  v_score_days := GREATEST((v_settings ->> 'score_days')::numeric, 1)::integer;
  v_price_days := GREATEST((v_settings ->> 'price_days')::numeric, 1)::integer;
  v_min_posts := GREATEST((v_settings ->> 'min_summary_posts')::numeric, 3)::integer;
  v_min_givers := GREATEST((v_settings ->> 'min_price_givers')::numeric, 3)::integer;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.refresh_people (
    place_id uuid, member_id uuid, verdict text, price_bucket text, rated_at timestamptz, weight numeric,
    last_visit date, posts integer
  ) ON COMMIT DROP;
  TRUNCATE pg_temp.refresh_people;

  -- One row per person per place: an active rating shown on an eligible public post, that is the
  -- post that made it, or a later post that reused it (DB-33: a post within 30 days shares the
  -- rating, and one after supersedes it). A verdict given on a friends-only or other private post
  -- never counts because an older public post exists (DB-37 review H1).
  INSERT INTO pg_temp.refresh_people
  SELECT rating.place_id, rating.member_id, rating.verdict, rating.price_bucket, rating.created_at,
         LEAST(GREATEST(COALESCE(private.signal_weight(rating.member_id, rating.place_id), 0), 0), 1),
         linked.last_visit, linked.posts
  FROM app.ratings AS rating
  CROSS JOIN LATERAL (
    SELECT pg_catalog.max(eligible.visited_on) AS last_visit, pg_catalog.count(*)::integer AS posts
    FROM private.eligible_public_posts() AS eligible
    WHERE eligible.author_id = rating.member_id
      AND eligible.place_id = rating.place_id
      AND (eligible.post_id = rating.source_id OR eligible.created_at >= rating.created_at)
  ) AS linked
  WHERE rating.status = 'active'
    AND rating.source = 'post'
    AND linked.posts > 0;

  -- The average the imaginary ratings carry: the worth-it share across all places in the window.
  SELECT COALESCE(pg_catalog.sum(person.weight * (person.verdict = 'worth_it')::integer) / NULLIF(pg_catalog.sum(person.weight), 0), 0.5)
  INTO v_mean
  FROM pg_temp.refresh_people AS person
  WHERE person.rated_at > pg_catalog.now() - pg_catalog.make_interval(days => v_score_days);

  WITH places_in_scope AS (
    SELECT place.id AS place_id
    FROM app.places AS place
    WHERE CASE
      WHEN p_all THEN EXISTS (SELECT 1 FROM app.posts AS post WHERE post.place_id = place.id)
        OR EXISTS (SELECT 1 FROM app.place_stats AS stats WHERE stats.place_id = place.id)
      ELSE EXISTS (
        SELECT 1 FROM app.place_stats AS stats
        WHERE stats.place_id = place.id AND (stats.eligible_public_post_count > 0 OR stats.raters > 0 OR stats.public_pin)
      ) OR EXISTS (
        SELECT 1 FROM app.posts AS post
        WHERE post.place_id = place.id AND post.created_at > pg_catalog.now() - pg_catalog.make_interval(days => v_score_days)
      ) OR EXISTS (
        SELECT 1 FROM app.ratings AS rating
        WHERE rating.place_id = place.id AND rating.created_at > pg_catalog.now() - pg_catalog.make_interval(days => v_score_days)
      )
    END
  ),
  posts_per_place AS (
    SELECT eligible.place_id, pg_catalog.bool_or(eligible.has_photo) AS any_photo
    FROM private.eligible_public_posts() AS eligible
    GROUP BY eligible.place_id
  ),
  people_per_place AS (
    SELECT person.place_id,
           pg_catalog.sum(person.posts)::integer AS posts,
           pg_catalog.count(*)::integer AS raters,
           pg_catalog.sum(person.weight) AS rater_weight,
           pg_catalog.sum(person.weight * (person.verdict = 'worth_it')::integer) AS worth_weighted,
           pg_catalog.sum(person.weight) FILTER (
             WHERE person.rated_at > pg_catalog.now() - pg_catalog.make_interval(days => v_score_days)
           ) AS recent_weight,
           pg_catalog.sum(person.weight * (person.verdict = 'worth_it')::integer) FILTER (
             WHERE person.rated_at > pg_catalog.now() - pg_catalog.make_interval(days => v_score_days)
           ) AS recent_worth
    FROM pg_temp.refresh_people AS person
    GROUP BY person.place_id
  ),
  prices_per_place AS (
    SELECT person.place_id,
           pg_catalog.count(*)::integer AS givers,
           (ARRAY['under_10k', '10k_20k', '20k_35k', '35k_plus'])[
             pg_catalog.percentile_disc(0.5) WITHIN GROUP (
               ORDER BY pg_catalog.array_position(ARRAY['under_10k', '10k_20k', '20k_35k', '35k_plus'], person.price_bucket)
             )
           ] AS median
    FROM pg_temp.refresh_people AS person
    WHERE person.price_bucket IS NOT NULL
      AND person.last_visit >= private.lagos_date() - v_price_days
    GROUP BY person.place_id
  )
  INSERT INTO app.place_stats AS stats (
    place_id, eligible_public_post_count, raters, rater_weight, worth_weighted, worth_rate,
    price_givers, price_median, score, public_pin
  )
  SELECT scope.place_id,
         COALESCE(people.posts, 0),
         COALESCE(people.raters, 0),
         COALESCE(people.rater_weight, 0),
         COALESCE(people.worth_weighted, 0),
         CASE WHEN COALESCE(people.posts, 0) >= v_min_posts AND people.raters >= v_min_posts AND people.rater_weight > 0
           THEN people.worth_weighted / people.rater_weight END,
         COALESCE(prices.givers, 0),
         CASE WHEN COALESCE(prices.givers, 0) >= v_min_givers THEN prices.median END,
         (COALESCE(people.recent_worth, 0) + v_prior * v_mean) / (COALESCE(people.recent_weight, 0) + v_prior),
         place.status = 'live' AND COALESCE(posts.any_photo, false)
  FROM places_in_scope AS scope
  JOIN app.places AS place ON place.id = scope.place_id
  LEFT JOIN posts_per_place AS posts ON posts.place_id = scope.place_id
  LEFT JOIN people_per_place AS people ON people.place_id = scope.place_id
  LEFT JOIN prices_per_place AS prices ON prices.place_id = scope.place_id
  ON CONFLICT (place_id) DO UPDATE
  SET eligible_public_post_count = EXCLUDED.eligible_public_post_count,
      raters = EXCLUDED.raters,
      rater_weight = EXCLUDED.rater_weight,
      worth_weighted = EXCLUDED.worth_weighted,
      worth_rate = EXCLUDED.worth_rate,
      price_givers = EXCLUDED.price_givers,
      price_median = EXCLUDED.price_median,
      score = EXCLUDED.score,
      public_pin = EXCLUDED.public_pin
  WHERE (stats.eligible_public_post_count, stats.raters, stats.rater_weight, stats.worth_weighted, stats.worth_rate,
         stats.price_givers, stats.price_median, stats.score, stats.public_pin)
    IS DISTINCT FROM
        (EXCLUDED.eligible_public_post_count, EXCLUDED.raters, EXCLUDED.rater_weight, EXCLUDED.worth_weighted,
         EXCLUDED.worth_rate, EXCLUDED.price_givers, EXCLUDED.price_median, EXCLUDED.score, EXCLUDED.public_pin);
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION
  private.eligible_public_posts(),
  private.refresh_place_stats(boolean)
FROM PUBLIC, anon, authenticated, service_role;

-- Hourly at :05 (AD-12, §4.8), and nightly for every place.
SELECT cron.schedule('refresh_place_stats', '5 * * * *', $cron$SELECT private.refresh_place_stats(false)$cron$);
SELECT cron.schedule('refresh_place_stats_all', '40 2 * * *', $cron$SELECT private.refresh_place_stats(true)$cron$);

COMMIT;
