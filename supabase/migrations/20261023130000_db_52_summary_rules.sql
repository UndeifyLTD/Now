-- DB-52: summary rules (FR-PLC-14, FR-PLC-15; P16, P17). The public tag summary and the price
-- "Varies", worked out by the hourly refresh (DB-37) into place_stats.top_tags and price_varies.
-- A tag shows once at least min_summary_posts people's counted public posts carry it (people, not
-- posts, so one person's posts can't make a tag), and only at a place with a summary; the top 3
-- per group (vibe, practical) by people; for an opposite pair, the side with a clear lead, or
-- "Mixed". No AI decides any of it. A friends' view adds the friends-only posts that viewer can see
-- at read time (DB-38). Drafted by Claude for Tolu, 2026-10-23.
BEGIN;

-- Founder settings (FR-PLC-14 "the margin is a founder setting", FR-PLC-15 "Varies"):
--   tag_opposites        pairs of opposite tags (chill and turn up is the one pair the beta's tags have)
--   mixed_margin         the lead one side needs over the other, as a share of both (0.2 = 60/40)
--   price_varies_spread  how many buckets apart the middle half of the prices must be for "Varies"
UPDATE app.app_config
SET value = value || '{"tag_opposites": [["chill", "turn_up"]], "mixed_margin": 0.2, "price_varies_spread": 2}'::jsonb
WHERE key = 'place_ranking' AND NOT value ? 'tag_opposites';

-- "Varies" (FR-PLC-15): shown instead of price_median when the answers spread widely.
ALTER TABLE app.place_stats ADD COLUMN price_varies boolean NOT NULL DEFAULT false;
ALTER TABLE app.place_stats ALTER COLUMN top_tags SET DEFAULT '{"vibe": [], "practical": []}'::jsonb;
UPDATE app.place_stats SET top_tags = '{"vibe": [], "practical": []}'::jsonb WHERE top_tags = '[]'::jsonb;

-- The tag summary from {tag: people} (only tags already past the threshold):
-- {"vibe": [...], "practical": [...]}, each at most 3 entries, most people first, then by name;
-- an entry is {"tag": t} or, for an opposite pair without a clear lead, {"mixed": [a, b]}.
-- No counts are given out. Null input gives empty groups.
CREATE FUNCTION private.summarise_tags(p_counts jsonb, p_opposites jsonb, p_margin numeric)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_counts jsonb := COALESCE(p_counts, '{}'::jsonb);
  v_pair jsonb;
  v_a text;
  v_b text;
  v_ca numeric;
  v_cb numeric;
  v_entries jsonb := '[]'::jsonb;
  v_vibe constant text[] := ARRAY['chill', 'turn_up', 'date_spot', 'amapiano'];
  v_practical constant text[] := ARRAY['dress_code', 'parking', 'noise', 'group_size'];
BEGIN
  -- Opposite pairs first: keep the leader, or mark the pair Mixed.
  FOR v_pair IN SELECT pair FROM pg_catalog.jsonb_array_elements(COALESCE(p_opposites, '[]'::jsonb)) AS pair LOOP
    CONTINUE WHEN pg_catalog.jsonb_typeof(v_pair) <> 'array' OR pg_catalog.jsonb_array_length(v_pair) <> 2;
    v_a := v_pair ->> 0;
    v_b := v_pair ->> 1;
    -- Only a real pair of two different NOW tags.
    CONTINUE WHEN v_a IS NULL OR v_b IS NULL OR v_a = v_b OR NOT (v_a = ANY (v_vibe || v_practical) AND v_b = ANY (v_vibe || v_practical));
    v_ca := (v_counts ->> v_a)::numeric;
    v_cb := (v_counts ->> v_b)::numeric;
    CONTINUE WHEN v_ca IS NULL OR v_cb IS NULL OR v_ca + v_cb <= 0;
    v_counts := v_counts - v_a - v_b;
    -- A tie is never a clear lead, whatever the margin.
    IF v_ca <> v_cb AND pg_catalog.abs(v_ca - v_cb) / (v_ca + v_cb) >= COALESCE(p_margin, 1) THEN
      v_counts := v_counts || pg_catalog.jsonb_build_object(CASE WHEN v_ca > v_cb THEN v_a ELSE v_b END, GREATEST(v_ca, v_cb));
    ELSE
      v_entries := v_entries || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
        'group', CASE WHEN v_a = ANY (v_practical) THEN 'practical' ELSE 'vibe' END,
        'people', v_ca + v_cb, 'name', v_a, 'entry', pg_catalog.jsonb_build_object('mixed', pg_catalog.jsonb_build_array(v_a, v_b))
      ));
    END IF;
  END LOOP;

  SELECT v_entries || COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
           'group', CASE WHEN tag.key = ANY (v_practical) THEN 'practical' ELSE 'vibe' END,
           'people', tag.value::numeric, 'name', tag.key, 'entry', pg_catalog.jsonb_build_object('tag', tag.key)
         )), '[]'::jsonb)
  INTO v_entries
  FROM pg_catalog.jsonb_each_text(v_counts) AS tag
  WHERE tag.key = ANY (v_vibe || v_practical);

  RETURN pg_catalog.jsonb_build_object(
    'vibe', COALESCE((
      SELECT pg_catalog.jsonb_agg(ranked.entry -> 'entry' ORDER BY ranked.people DESC, ranked.name)
      FROM (
        SELECT item AS entry, (item ->> 'people')::numeric AS people, item ->> 'name' AS name
        FROM pg_catalog.jsonb_array_elements(v_entries) AS item
        WHERE item ->> 'group' = 'vibe'
        ORDER BY (item ->> 'people')::numeric DESC, item ->> 'name'
        LIMIT 3
      ) AS ranked
    ), '[]'::jsonb),
    'practical', COALESCE((
      SELECT pg_catalog.jsonb_agg(ranked.entry -> 'entry' ORDER BY ranked.people DESC, ranked.name)
      FROM (
        SELECT item AS entry, (item ->> 'people')::numeric AS people, item ->> 'name' AS name
        FROM pg_catalog.jsonb_array_elements(v_entries) AS item
        WHERE item ->> 'group' = 'practical'
        ORDER BY (item ->> 'people')::numeric DESC, item ->> 'name'
        LIMIT 3
      ) AS ranked
    ), '[]'::jsonb)
  );
END;
$function$;

-- The refresh reads each post's tags; the function's columns change, so it is dropped and made again.
DROP FUNCTION private.eligible_public_posts();

-- An eligible public post (P16, AD-12, NFR-PRIV-10): live, public, by an active member with a
-- public account, written and due at least an hour ago (so neither a "Post now" nor a timed post
-- moves a count while the member may still be there), at a live or closed place (a member's
-- unchecked place is private to the adder and their friends, FR-PLC-07). Its visit date is the
-- month visited for a past visit (FR-POST-15), otherwise the day it went live.
CREATE FUNCTION private.eligible_public_posts()
RETURNS TABLE (post_id uuid, place_id uuid, author_id uuid, visited_on date, has_photo boolean, created_at timestamptz, tags text[])
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT post.id, post.place_id, post.author_id, COALESCE(post.visited_month, post.published_on),
         EXISTS (SELECT 1 FROM app.post_photos AS photo WHERE photo.post_id = post.id), post.created_at, post.tags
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
  SET eligible_public_post_count = EXCLUDED.eligible_public_post_count,
      raters = EXCLUDED.raters,
      rater_weight = EXCLUDED.rater_weight,
      worth_weighted = EXCLUDED.worth_weighted,
      worth_rate = EXCLUDED.worth_rate,
      price_givers = EXCLUDED.price_givers,
      price_median = EXCLUDED.price_median,
      price_varies = EXCLUDED.price_varies,
      top_tags = EXCLUDED.top_tags,
      score = EXCLUDED.score,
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

REVOKE ALL ON FUNCTION
  private.eligible_public_posts(),
  private.summarise_tags(jsonb, jsonb, numeric)
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
