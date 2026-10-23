-- DB-58: quiet-place totals (EC-99, NFR-PRIV-10; accepted by the founders for before public
-- launch, section 15). At a place with under 10 people counted, an hourly change in the verdict or
-- price can let an owner match a hidden "No" with that evening's customers; there the verdict,
-- price and score refresh once a day, in the nightly full run, instead of hourly. Off in the beta
-- (hourly, as accepted): a founder turns place_ranking.quiet_daily on before public launch with
-- set_app_config. Rounding counts above 10 was optional and isn't chosen (EC-06: exact in the
-- beta). Drafted by Claude for Tolu, 2026-10-23.
BEGIN;

UPDATE app.app_config
SET value = value || '{"quiet_daily": false, "quiet_contributors": 10}'::jsonb
WHERE key = 'place_ranking' AND NOT value ? 'quiet_daily';

-- DB-57's refresh, with the hold for quiet places.
CREATE OR REPLACE FUNCTION private.refresh_place_stats(p_all boolean DEFAULT false)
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
  v_opposites jsonb;
  v_margin numeric;
  v_spread integer;
  v_mean numeric;
  v_count integer;
  v_hold boolean;
  v_quiet integer;
BEGIN
  SELECT config.value INTO v_settings FROM app.app_config AS config WHERE config.key = 'place_ranking';
  IF v_settings IS NULL OR EXISTS (
    SELECT 1 FROM pg_catalog.unnest(ARRAY['prior_ratings', 'score_days', 'price_days', 'min_summary_posts', 'min_price_givers']) AS key
    WHERE CASE WHEN pg_catalog.jsonb_typeof(v_settings -> key) = 'number' THEN (v_settings ->> key)::numeric < 0 ELSE true END
  ) OR EXISTS (
    SELECT 1 FROM pg_catalog.unnest(ARRAY['mixed_margin', 'price_varies_spread']) AS key
    WHERE CASE WHEN pg_catalog.jsonb_typeof(v_settings -> key) = 'number' THEN (v_settings ->> key)::numeric < 0 ELSE true END
  ) OR pg_catalog.jsonb_typeof(v_settings -> 'tag_opposites') IS DISTINCT FROM 'array'
  THEN
    RAISE LOG 'refresh_place_stats: place_ranking settings missing or malformed';
    RAISE EXCEPTION 'server error';
  END IF;
  -- The privacy floors (NFR-PRIV-12) and a prior that can't divide by zero hold whatever is set.
  v_prior := GREATEST((v_settings ->> 'prior_ratings')::numeric, 1);
  v_score_days := GREATEST((v_settings ->> 'score_days')::numeric, 1)::integer;
  v_price_days := GREATEST((v_settings ->> 'price_days')::numeric, 1)::integer;
  v_min_posts := GREATEST((v_settings ->> 'min_summary_posts')::numeric, 3)::integer;
  v_min_givers := GREATEST((v_settings ->> 'min_price_givers')::numeric, 3)::integer;
  v_opposites := v_settings -> 'tag_opposites';
  v_margin := LEAST(GREATEST((v_settings ->> 'mixed_margin')::numeric, 0.01), 1);
  v_spread := GREATEST((v_settings ->> 'price_varies_spread')::numeric, 1)::integer;
  -- DB-58 (EC-99): with quiet_daily on, an hourly run leaves a quiet place's verdict, price and
  -- score as the last daily run set them; only the daily run (p_all) moves them. A missing or
  -- malformed setting means hourly, as in the beta.
  v_hold := NOT p_all AND (v_settings -> 'quiet_daily') = 'true'::jsonb;
  v_quiet := CASE WHEN pg_catalog.jsonb_typeof(v_settings -> 'quiet_contributors') = 'number'
    THEN LEAST(GREATEST((v_settings ->> 'quiet_contributors')::numeric, 10), 1000)::integer ELSE 10 END;
  -- Never below EC-99's 10, nor so high it breaks the refresh (DB-58 review L3).

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.refresh_people (
    place_id uuid, member_id uuid, verdict text, price_bucket text, rated_at timestamptz, weight numeric,
    last_visit date, posts integer, tags text[]
  ) ON COMMIT DROP;
  TRUNCATE pg_temp.refresh_people;

  -- One row per person per place: an active rating shown on an eligible public post, that is the
  -- post that made it, or a later post that reused it (DB-33: a post within 30 days shares the
  -- rating, and one after supersedes it). A verdict given on a friends-only or other private post
  -- never counts because an older public post exists (DB-37 review H1).
  INSERT INTO pg_temp.refresh_people
  SELECT rating.place_id, rating.member_id, rating.verdict, rating.price_bucket, rating.created_at,
         LEAST(GREATEST(COALESCE(private.signal_weight(rating.member_id, rating.place_id), 0), 0), 1),
         linked.last_visit, linked.posts, linked.tags
  FROM app.ratings AS rating
  CROSS JOIN LATERAL (
    -- One scan of the person's linked posts: their last visit, how many, and every tag on them.
    SELECT pg_catalog.max(eligible.visited_on) AS last_visit,
           pg_catalog.count(DISTINCT eligible.post_id)::integer AS posts,
           COALESCE(pg_catalog.array_agg(DISTINCT post_tag.tag) FILTER (WHERE post_tag.tag IS NOT NULL), '{}') AS tags
    FROM private.eligible_public_posts() AS eligible
    LEFT JOIN LATERAL pg_catalog.unnest(eligible.tags) AS post_tag(tag) ON true
    WHERE eligible.author_id = rating.member_id
      AND eligible.place_id = rating.place_id
      AND (eligible.post_id = rating.source_id OR eligible.created_at >= rating.created_at)
  ) AS linked
  WHERE rating.status = 'active'
    AND rating.source = 'post'
    AND linked.posts > 0
    -- A member under a rating restriction counts for nothing until it ends (FR-MOD-08, DB-57).
    AND NOT EXISTS (
      SELECT 1 FROM app.member_private AS details
      WHERE details.member_id = rating.member_id AND details.rating_restricted_until > pg_catalog.now()
    );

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
           ] AS median,
           pg_catalog.percentile_disc(0.75) WITHIN GROUP (
             ORDER BY pg_catalog.array_position(ARRAY['under_10k', '10k_20k', '20k_35k', '35k_plus'], person.price_bucket)
           ) - pg_catalog.percentile_disc(0.25) WITHIN GROUP (
             ORDER BY pg_catalog.array_position(ARRAY['under_10k', '10k_20k', '20k_35k', '35k_plus'], person.price_bucket)
           ) AS spread
    FROM pg_temp.refresh_people AS person
    WHERE person.price_bucket IS NOT NULL
      AND person.last_visit >= private.lagos_date() - v_price_days
    GROUP BY person.place_id
  ),
  -- FR-PLC-14: how many people's counted public posts carry each tag, from min_summary_posts.
  tags_per_place AS (
    SELECT counted.place_id, pg_catalog.jsonb_object_agg(counted.tag, counted.people) AS counts
    FROM (
      SELECT person.place_id, tag, pg_catalog.count(*)::integer AS people
      FROM pg_temp.refresh_people AS person
      CROSS JOIN pg_catalog.unnest(person.tags) AS tag
      GROUP BY person.place_id, tag
      HAVING pg_catalog.count(*) >= v_min_posts
    ) AS counted
    GROUP BY counted.place_id
  )
  INSERT INTO app.place_stats AS stats (
    place_id, eligible_public_post_count, raters, rater_weight, worth_weighted, worth_rate,
    price_givers, price_median, price_varies, top_tags, score, public_pin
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
         COALESCE(prices.givers, 0) >= v_min_givers AND prices.spread >= v_spread,
         CASE WHEN COALESCE(people.posts, 0) >= v_min_posts AND people.raters >= v_min_posts
           THEN private.summarise_tags(tags.counts, v_opposites, v_margin)
           ELSE private.summarise_tags(NULL, v_opposites, v_margin) END,
         (COALESCE(people.recent_worth, 0) + v_prior * v_mean) / (COALESCE(people.recent_weight, 0) + v_prior),
         place.status = 'live' AND COALESCE(posts.any_photo, false)
  FROM places_in_scope AS scope
  JOIN app.places AS place ON place.id = scope.place_id
  LEFT JOIN posts_per_place AS posts ON posts.place_id = scope.place_id
  LEFT JOIN people_per_place AS people ON people.place_id = scope.place_id
  LEFT JOIN prices_per_place AS prices ON prices.place_id = scope.place_id
  LEFT JOIN tags_per_place AS tags ON tags.place_id = scope.place_id
  ON CONFLICT (place_id) DO UPDATE
  -- A quiet place's verdict, price and score wait for the daily run when held (DB-58); its post
  -- count, tags and pin stay hourly, since the posts themselves are public at once. Held only while
  -- nothing went down: a removed or deleted post, a ban or a rating restriction releases it at once,
  -- so a verdict never keeps counting removed content (FR-MOD-08), nor shows without the posts that
  -- justify it (DB-58 review M2). A place is quiet while either count is under the threshold, so
  -- one crossing it waits for the night (review M1).
  SET eligible_public_post_count = EXCLUDED.eligible_public_post_count,
      raters = CASE WHEN v_hold AND LEAST(stats.raters, EXCLUDED.raters) < v_quiet AND EXCLUDED.raters >= stats.raters
        AND EXCLUDED.eligible_public_post_count >= stats.eligible_public_post_count AND EXCLUDED.worth_rate IS NOT NULL THEN stats.raters ELSE EXCLUDED.raters END,
      rater_weight = CASE WHEN v_hold AND LEAST(stats.raters, EXCLUDED.raters) < v_quiet AND EXCLUDED.raters >= stats.raters
        AND EXCLUDED.eligible_public_post_count >= stats.eligible_public_post_count AND EXCLUDED.worth_rate IS NOT NULL THEN stats.rater_weight ELSE EXCLUDED.rater_weight END,
      worth_weighted = CASE WHEN v_hold AND LEAST(stats.raters, EXCLUDED.raters) < v_quiet AND EXCLUDED.raters >= stats.raters
        AND EXCLUDED.eligible_public_post_count >= stats.eligible_public_post_count AND EXCLUDED.worth_rate IS NOT NULL THEN stats.worth_weighted ELSE EXCLUDED.worth_weighted END,
      worth_rate = CASE WHEN v_hold AND LEAST(stats.raters, EXCLUDED.raters) < v_quiet AND EXCLUDED.raters >= stats.raters
        AND EXCLUDED.eligible_public_post_count >= stats.eligible_public_post_count AND EXCLUDED.worth_rate IS NOT NULL THEN stats.worth_rate ELSE EXCLUDED.worth_rate END,
      price_givers = CASE WHEN v_hold AND LEAST(stats.raters, EXCLUDED.raters) < v_quiet AND EXCLUDED.raters >= stats.raters
        AND EXCLUDED.eligible_public_post_count >= stats.eligible_public_post_count AND EXCLUDED.worth_rate IS NOT NULL THEN stats.price_givers ELSE EXCLUDED.price_givers END,
      price_median = CASE WHEN v_hold AND LEAST(stats.raters, EXCLUDED.raters) < v_quiet AND EXCLUDED.raters >= stats.raters
        AND EXCLUDED.eligible_public_post_count >= stats.eligible_public_post_count AND EXCLUDED.worth_rate IS NOT NULL THEN stats.price_median ELSE EXCLUDED.price_median END,
      price_varies = CASE WHEN v_hold AND LEAST(stats.raters, EXCLUDED.raters) < v_quiet AND EXCLUDED.raters >= stats.raters
        AND EXCLUDED.eligible_public_post_count >= stats.eligible_public_post_count AND EXCLUDED.worth_rate IS NOT NULL THEN stats.price_varies ELSE EXCLUDED.price_varies END,
      score = CASE WHEN v_hold AND LEAST(stats.raters, EXCLUDED.raters) < v_quiet AND EXCLUDED.raters >= stats.raters
        AND EXCLUDED.eligible_public_post_count >= stats.eligible_public_post_count AND EXCLUDED.worth_rate IS NOT NULL THEN stats.score ELSE EXCLUDED.score END,
      top_tags = EXCLUDED.top_tags,
      public_pin = EXCLUDED.public_pin
  WHERE (stats.eligible_public_post_count, stats.raters, stats.rater_weight, stats.worth_weighted, stats.worth_rate,
         stats.price_givers, stats.price_median, stats.price_varies, stats.top_tags, stats.score, stats.public_pin)
    IS DISTINCT FROM
        (EXCLUDED.eligible_public_post_count, EXCLUDED.raters, EXCLUDED.rater_weight, EXCLUDED.worth_weighted,
         EXCLUDED.worth_rate, EXCLUDED.price_givers, EXCLUDED.price_median, EXCLUDED.price_varies, EXCLUDED.top_tags,
         EXCLUDED.score, EXCLUDED.public_pin);
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$function$;

COMMIT;
