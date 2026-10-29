-- DB-45: ranking reads (system architecture F-09, F-17; FR-FEED-02, FR-MAP-08). Near you and the
-- "Tonight / This weekend near you" strip rank public posts by weighted likes and recency: each
-- like counts through the one weighting function (private.signal_weight, F-17: held signals 0,
-- young accounts half), the author's own like counts nothing, and the score falls with age:
-- (1 + weighted likes) / (days old + 2) ^ gravity. With no likes it is simply newest first. Likes
-- and scores are counted hourly, like every other total (rule 7: totals change once an hour), so
-- a like's time can't be read from a ranking. Saves and "Been here" never count (P16). The
-- formula and its numbers are proposed (Tolu to confirm; open question E12 settles place
-- ranking, not posts). Drafted by Claude for Tolu, 2026-10-29.
BEGIN;

-- gravity: how fast a post sinks with age; strip_days: how recent a strip post is (both proposed,
-- Tolu to confirm).
UPDATE app.app_config
SET value = value || '{"gravity": 1.5, "strip_days": 7}'::jsonb
WHERE key = 'feeds' AND NOT value ? 'gravity';

-- A like counts in public ranking only if it was made while the post was public. A like on a
-- friends, list or picked post is seen only by the author and the liker (EC-02), so it must not
-- start lifting the post if the author later widens it to Public (DB-45 review M1). DB-39's like
-- sets this from the post's audience at the moment of the like; it never changes afterwards.
ALTER TABLE app.likes ADD COLUMN counts_in_public boolean NOT NULL DEFAULT false;

-- Each recent public post's weighted likes and score, counted hourly. Only totals: no liker.
CREATE TABLE app.post_rank (
  post_id uuid PRIMARY KEY REFERENCES app.posts (id) ON DELETE CASCADE,
  like_weight numeric NOT NULL DEFAULT 0 CHECK (like_weight >= 0),
  score numeric NOT NULL DEFAULT 0 CHECK (score >= 0)
);
ALTER TABLE app.post_rank ENABLE ROW LEVEL SECURITY;
CREATE POLICY post_rank_no_direct_api_access
  ON app.post_rank
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.post_rank FROM PUBLIC, anon, authenticated, service_role;

-- The ranking settings, clamped whatever app_config says: radius 1-50 km, window 1-90 days,
-- strip window 1-30 days, gravity 0.5-3.
CREATE FUNCTION private.feed_settings()
RETURNS TABLE (radius_m double precision, near_days integer, strip_days integer, gravity numeric)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT
    COALESCE(CASE WHEN pg_catalog.jsonb_typeof(config.value -> 'near_radius_m') = 'number'
      THEN LEAST(GREATEST((config.value ->> 'near_radius_m')::double precision, 1000), 50000) END, 10000),
    COALESCE(CASE WHEN pg_catalog.jsonb_typeof(config.value -> 'near_days') = 'number'
      THEN LEAST(GREATEST((config.value ->> 'near_days')::numeric, 1), 90)::integer END, 30),
    COALESCE(CASE WHEN pg_catalog.jsonb_typeof(config.value -> 'strip_days') = 'number'
      THEN LEAST(GREATEST((config.value ->> 'strip_days')::numeric, 1), 30)::integer END, 7),
    COALESCE(CASE WHEN pg_catalog.jsonb_typeof(config.value -> 'gravity') = 'number'
      THEN LEAST(GREATEST((config.value ->> 'gravity')::numeric, 0.5), 3) END, 1.5)
  FROM (SELECT 1) AS one
  LEFT JOIN app.app_config AS config ON config.key = 'feeds';
$function$;

-- The score: (1 + weighted likes) / (days old + 2) ^ gravity, to 6 decimal places so a cursor
-- can carry it exactly.
CREATE FUNCTION private.post_score(p_like_weight numeric, p_published_on date, p_gravity numeric)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.round(
    (1 + p_like_weight) / pg_catalog.power((GREATEST(private.lagos_date() - p_published_on, 0) + 2)::numeric, p_gravity),
    6
  );
$function$;

-- Recounts the like weights and scores of public posts from the last 90 days (older ones fall out
-- of every ranking window) and drops rows for posts that are older or no longer public. A like
-- counts only if it was made while the post was public, by an active member other than the
-- author. Rows that didn't change aren't rewritten; a run still going when the next one starts
-- makes the next one skip. Returns how many rows it wrote.
CREATE FUNCTION private.refresh_post_ranks()
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_gravity numeric;
  v_count integer;
BEGIN
  IF NOT pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtext('refresh_post_ranks')) THEN
    RETURN 0;
  END IF;
  SELECT settings.gravity INTO v_gravity FROM private.feed_settings() AS settings;

  INSERT INTO app.post_rank (post_id, like_weight, score)
  SELECT counted.id, counted.weight, private.post_score(counted.weight, counted.published_on, v_gravity)
  FROM (
    SELECT post.id, post.published_on,
           GREATEST(COALESCE(pg_catalog.sum(
             CASE WHEN liker.id IS NOT NULL THEN private.signal_weight(liker.id, post.place_id) END
           ), 0), 0) AS weight
    FROM private.public_posts AS post
    LEFT JOIN app.likes AS liked
      ON liked.post_id = post.id AND liked.counts_in_public AND liked.member_id <> post.author_id
    LEFT JOIN app.members AS liker ON liker.id = liked.member_id AND liker.status = 'active'
    WHERE post.published_on >= private.lagos_date() - 90
    GROUP BY post.id, post.published_on
  ) AS counted
  ON CONFLICT (post_id) DO UPDATE SET like_weight = EXCLUDED.like_weight, score = EXCLUDED.score
  WHERE app.post_rank.like_weight IS DISTINCT FROM EXCLUDED.like_weight
     OR app.post_rank.score IS DISTINCT FROM EXCLUDED.score;
  GET DIAGNOSTICS v_count = ROW_COUNT;

  DELETE FROM app.post_rank AS ranked
  WHERE NOT EXISTS (
    SELECT 1 FROM private.public_posts AS post
    WHERE post.id = ranked.post_id AND post.published_on >= private.lagos_date() - 90
  );
  RETURN v_count;
END;
$function$;

-- Public posts nearby, best first, from the last p_days days: the candidates of Near you and the
-- strip. Plain SQL with the cursor and the page size passed in, so the database cuts as early as
-- it can (review M2). A post published since the last hourly count is scored as having no likes.
-- p_viewer null is a guest; a member never gets their own posts, an author they blocked or who
-- blocked them, or one they muted.
CREATE FUNCTION private.ranked_nearby(
  p_viewer uuid, p_lat numeric, p_lng numeric, p_days integer,
  p_after_score numeric, p_after_on date, p_after_rank integer, p_after_post uuid, p_limit integer
)
RETURNS TABLE (post_id uuid, score numeric, published_on date, day_rank integer)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  WITH settings AS (
    SELECT feed.radius_m, feed.gravity,
           extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng::double precision, p_lat::double precision), 4326) AS point,
           -- A box a little larger than the circle, so places_geom_idx does the first cut.
           feed.radius_m / 111000.0
             / GREATEST(pg_catalog.cos(pg_catalog.radians(LEAST(pg_catalog.abs(p_lat), 85)::double precision)), 0.05) AS degrees
    FROM private.feed_settings() AS feed
  ),
  candidates AS (
    SELECT post.id, post.published_on, post.day_rank,
           COALESCE(ranked.score, private.post_score(0, post.published_on, settings.gravity)) AS score
    FROM settings
    CROSS JOIN private.public_posts AS post
    JOIN app.places AS place ON place.id = post.place_id
    LEFT JOIN app.post_rank AS ranked ON ranked.post_id = post.id
    WHERE place.geom OPERATOR(extensions.&&) extensions.ST_Expand(settings.point, settings.degrees)
      AND extensions.ST_DWithin(place.geom::extensions.geography, settings.point::extensions.geography, settings.radius_m)
      AND post.published_on >= private.lagos_date() - p_days
      AND (p_viewer IS NULL OR (
        post.author_id <> p_viewer
        AND NOT EXISTS (
          SELECT 1 FROM app.block_pairs AS block WHERE block.a_id = p_viewer AND block.b_id = post.author_id
        )
        AND NOT EXISTS (
          SELECT 1 FROM app.mutes AS mute WHERE mute.member_id = p_viewer AND mute.muted_id = post.author_id
        )
      ))
  )
  SELECT candidates.id, candidates.score, candidates.published_on, candidates.day_rank
  FROM candidates
  WHERE p_after_score IS NULL
     OR (candidates.score, candidates.published_on, candidates.day_rank, candidates.id)
        < (p_after_score, p_after_on, p_after_rank, p_after_post)
  ORDER BY candidates.score DESC, candidates.published_on DESC, candidates.day_rank DESC, candidates.id DESC
  LIMIT p_limit;
$function$;

-- Near you (F-09), now ranked: highest score first, then newest. Everything else as DB-41 built
-- it: members (rate-limited) and guests through the edge function, the location rounded to
-- about 100 m and never stored, 20 a page, a cursor bound to the rounded location. A page turned
-- across an hourly recount can repeat or skip a post; nothing private can follow from that. A
-- cursor made before DB-45 is refused (bad request), and the app starts again from the top.
CREATE OR REPLACE FUNCTION api.get_near_feed(p_lat double precision, p_lng double precision, p_cursor text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_viewer uuid := private.require_edge_or_member();
  v_lat numeric;
  v_lng numeric;
  v_kind text;
  v_after jsonb;
  v_after_score numeric;
  v_after_on date;
  v_after_rank integer;
  v_after_post uuid;
  v_days integer;
  v_rows jsonb;
  v_last record;
  v_count integer;
BEGIN
  IF v_viewer IS NOT NULL THEN
    PERFORM private.check_rate(v_viewer::text, 'feeds');
  END IF;
  -- NaN fails "between", so it is refused with the rest.
  IF p_lat IS NULL OR p_lng IS NULL OR NOT (p_lat BETWEEN -90 AND 90) OR NOT (p_lng BETWEEN -180 AND 180) THEN
    PERFORM private.bad_request();
  END IF;
  v_lat := pg_catalog.round(p_lat::numeric, 3);
  v_lng := pg_catalog.round(p_lng::numeric, 3);
  v_kind := 'near:' || v_lat::text || ',' || v_lng::text;
  v_after := private.decode_cursor(v_kind, p_cursor);
  IF v_after IS NOT NULL THEN
    IF pg_catalog.jsonb_typeof(v_after -> 's') IS DISTINCT FROM 'string'
      OR pg_catalog.jsonb_typeof(v_after -> 'd') IS DISTINCT FROM 'string'
      OR pg_catalog.jsonb_typeof(v_after -> 'r') IS DISTINCT FROM 'number'
      OR pg_catalog.jsonb_typeof(v_after -> 'p') IS DISTINCT FROM 'string'
    THEN
      PERFORM private.bad_request();
    END IF;
    v_after_score := (v_after ->> 's')::numeric;
    v_after_on := (v_after ->> 'd')::date;
    v_after_rank := (v_after ->> 'r')::integer;
    v_after_post := (v_after ->> 'p')::uuid;
  END IF;
  SELECT settings.near_days INTO v_days FROM private.feed_settings() AS settings;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.near_ranked (
    post_id uuid, score numeric, published_on date, day_rank integer
  ) ON COMMIT DROP;
  TRUNCATE pg_temp.near_ranked;
  INSERT INTO pg_temp.near_ranked
  SELECT nearby.post_id, nearby.score, nearby.published_on, nearby.day_rank
  FROM private.ranked_nearby(
    v_viewer, v_lat, v_lng, v_days, v_after_score, v_after_on, v_after_rank, v_after_post, 21
  ) AS nearby;

  SELECT pg_catalog.count(*)::integer INTO v_count FROM pg_temp.near_ranked;
  SELECT COALESCE(pg_catalog.jsonb_agg(private.feed_item(v_viewer, top.post_id)
    ORDER BY top.score DESC, top.published_on DESC, top.day_rank DESC, top.post_id DESC), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT * FROM pg_temp.near_ranked AS page
    ORDER BY page.score DESC, page.published_on DESC, page.day_rank DESC, page.post_id DESC
    LIMIT 20
  ) AS top;
  SELECT page.post_id, page.score, page.published_on, page.day_rank INTO v_last
  FROM pg_temp.near_ranked AS page
  ORDER BY page.score DESC, page.published_on DESC, page.day_rank DESC, page.post_id DESC
  OFFSET 19 LIMIT 1;

  RETURN pg_catalog.jsonb_build_object(
    'posts', v_rows,
    'next', CASE WHEN v_count > 20 THEN private.encode_cursor(v_kind, pg_catalog.jsonb_build_object(
      's', v_last.score::text, 'd', v_last.published_on::text, 'r', v_last.day_rank, 'p', v_last.post_id::text
    )) END
  );
END;
$function$;

-- The "Tonight near you" (Monday to Wednesday) or "This weekend near you" (Thursday to Sunday)
-- strip (FR-MAP-08): the 10 best public posts nearby from the last strip_days days. The phone
-- picks the title from its own day; the server never needs it. Members (rate-limited) and guests
-- through the edge function. {"posts": [...]}.
CREATE FUNCTION api.get_weekend_strip(p_lat double precision, p_lng double precision)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_viewer uuid := private.require_edge_or_member();
  v_days integer;
BEGIN
  IF v_viewer IS NOT NULL THEN
    PERFORM private.check_rate(v_viewer::text, 'feeds');
  END IF;
  IF p_lat IS NULL OR p_lng IS NULL OR NOT (p_lat BETWEEN -90 AND 90) OR NOT (p_lng BETWEEN -180 AND 180) THEN
    PERFORM private.bad_request();
  END IF;
  SELECT settings.strip_days INTO v_days FROM private.feed_settings() AS settings;
  RETURN pg_catalog.jsonb_build_object('posts', COALESCE((
    SELECT pg_catalog.jsonb_agg(private.feed_item(v_viewer, top.post_id)
      ORDER BY top.score DESC, top.published_on DESC, top.day_rank DESC, top.post_id DESC)
    FROM private.ranked_nearby(
      v_viewer, pg_catalog.round(p_lat::numeric, 3), pg_catalog.round(p_lng::numeric, 3), v_days,
      NULL, NULL, NULL, NULL, 10
    ) AS top
  ), '[]'::jsonb));
END;
$function$;

REVOKE ALL ON FUNCTION
  private.feed_settings(),
  private.post_score(numeric, date, numeric),
  private.refresh_post_ranks(),
  private.ranked_nearby(uuid, numeric, numeric, integer, numeric, date, integer, uuid, integer),
  api.get_near_feed(double precision, double precision, text),
  api.get_weekend_strip(double precision, double precision)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION api.get_near_feed(double precision, double precision, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION api.get_weekend_strip(double precision, double precision) TO anon, authenticated;

-- Hourly at :15, after the place totals at :05.
SELECT cron.schedule('refresh_post_ranks', '15 * * * *', $cron$SELECT private.refresh_post_ranks()$cron$);

COMMIT;
