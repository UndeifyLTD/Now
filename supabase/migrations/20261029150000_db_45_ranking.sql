-- DB-45: ranking reads (system architecture F-09, F-17; FR-FEED-02, FR-MAP-08). Near you and the
-- "Tonight / This weekend near you" strip rank public posts by weighted likes and recency: each
-- like counts through the one weighting function (private.signal_weight, F-17: held signals 0,
-- young accounts half), the author's own like counts nothing, and the score falls with age:
-- (1 + weighted likes) / (days old + 2) ^ gravity. With no likes it is simply newest first. The
-- like weights are counted hourly, like every other total (rule 7: totals change once an hour),
-- so a like's time can't be read from a ranking. Saves and "Been here" never count (P16). The
-- formula and its numbers are proposed (Tolu to confirm; open question E12 settles place
-- ranking, not posts). Drafted by Claude for Tolu, 2026-10-29.
BEGIN;

-- gravity: how fast a post sinks with age; strip_days: how recent a strip post is (both proposed,
-- Tolu to confirm).
UPDATE app.app_config
SET value = value || '{"gravity": 1.5, "strip_days": 7}'::jsonb
WHERE key = 'feeds' AND NOT value ? 'gravity';

-- Each recent public post's weighted likes, counted hourly. Only aggregate numbers: no liker.
CREATE TABLE app.post_rank (
  post_id uuid PRIMARY KEY REFERENCES app.posts (id) ON DELETE CASCADE,
  like_weight numeric NOT NULL DEFAULT 0 CHECK (like_weight >= 0)
);
ALTER TABLE app.post_rank ENABLE ROW LEVEL SECURITY;
CREATE POLICY post_rank_no_direct_api_access
  ON app.post_rank
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.post_rank FROM PUBLIC, anon, authenticated, service_role;

-- Recounts the like weights of public posts from the last 90 days (older ones fall out of every
-- ranking window) and drops rows for posts that are older or no longer public. A like counts
-- only from an active member other than the author. Returns how many posts it counted.
CREATE FUNCTION private.refresh_post_ranks()
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_count integer;
BEGIN
  INSERT INTO app.post_rank (post_id, like_weight)
  SELECT post.id,
         COALESCE(pg_catalog.sum(CASE WHEN liker.id IS NOT NULL THEN private.signal_weight(liker.id, post.place_id) END), 0)
  FROM private.public_posts AS post
  LEFT JOIN app.likes AS liked ON liked.post_id = post.id AND liked.member_id <> post.author_id
  LEFT JOIN app.members AS liker ON liker.id = liked.member_id AND liker.status = 'active'
  WHERE post.published_on >= private.lagos_date() - 90
  GROUP BY post.id
  ON CONFLICT (post_id) DO UPDATE SET like_weight = EXCLUDED.like_weight;
  GET DIAGNOSTICS v_count = ROW_COUNT;

  DELETE FROM app.post_rank AS ranked
  WHERE NOT EXISTS (
    SELECT 1 FROM private.public_posts AS post
    WHERE post.id = ranked.post_id AND post.published_on >= private.lagos_date() - 90
  );
  RETURN v_count;
END;
$function$;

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

-- Public posts nearby with their scores, newest-window first: the shared candidates of Near you
-- and the strip. p_viewer null is a guest; a member never gets their own posts, an author they
-- blocked or who blocked them, or one they muted. Rounded to 6 decimal places so a cursor can
-- carry the score exactly.
CREATE FUNCTION private.ranked_nearby(p_viewer uuid, p_lat numeric, p_lng numeric, p_days integer)
RETURNS TABLE (post_id uuid, score numeric, published_on date, day_rank integer)
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_settings record;
  v_point extensions.geometry;
  v_degrees double precision;
BEGIN
  SELECT * INTO v_settings FROM private.feed_settings();
  v_point := extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng::double precision, p_lat::double precision), 4326);
  -- A box a little larger than the circle, so places_geom_idx does the first cut.
  v_degrees := v_settings.radius_m / 111000.0
    / GREATEST(pg_catalog.cos(pg_catalog.radians(LEAST(pg_catalog.abs(p_lat), 85)::double precision)), 0.05);
  RETURN QUERY
  SELECT post.id,
         pg_catalog.round(
           (1 + COALESCE(ranked.like_weight, 0))
           / pg_catalog.power((private.lagos_date() - post.published_on + 2)::numeric, v_settings.gravity),
           6
         ),
         post.published_on,
         post.day_rank
  FROM private.public_posts AS post
  JOIN app.places AS place ON place.id = post.place_id
  LEFT JOIN app.post_rank AS ranked ON ranked.post_id = post.id
  WHERE place.geom OPERATOR(extensions.&&) extensions.ST_Expand(v_point, v_degrees)
    AND extensions.ST_DWithin(place.geom::extensions.geography, v_point::extensions.geography, v_settings.radius_m)
    AND post.published_on >= private.lagos_date() - p_days
    AND (p_viewer IS NULL OR (
      post.author_id <> p_viewer
      AND NOT private.is_blocked(p_viewer, post.author_id)
      AND NOT private.is_muted(p_viewer, post.author_id)
    ));
END;
$function$;

-- Near you (F-09), now ranked: highest score first, then newest. Everything else as DB-41 built
-- it: members (rate-limited) and guests through the edge function, the location rounded to
-- about 100 m and never stored, 20 a page, a cursor bound to the rounded location. A page turned
-- across an hourly recount can repeat or skip a post; nothing private can follow from that.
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
  FROM private.ranked_nearby(v_viewer, v_lat, v_lng, v_days) AS nearby
  WHERE v_after IS NULL
     OR (nearby.score, nearby.published_on, nearby.day_rank, nearby.post_id)
        < (v_after_score, v_after_on, v_after_rank, v_after_post)
  ORDER BY nearby.score DESC, nearby.published_on DESC, nearby.day_rank DESC, nearby.post_id DESC
  LIMIT 21;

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
    FROM (
      SELECT nearby.*
      FROM private.ranked_nearby(v_viewer, pg_catalog.round(p_lat::numeric, 3), pg_catalog.round(p_lng::numeric, 3), v_days) AS nearby
      ORDER BY nearby.score DESC, nearby.published_on DESC, nearby.day_rank DESC, nearby.post_id DESC
      LIMIT 10
    ) AS top
  ), '[]'::jsonb));
END;
$function$;

REVOKE ALL ON FUNCTION
  private.refresh_post_ranks(),
  private.feed_settings(),
  private.ranked_nearby(uuid, numeric, numeric, integer),
  api.get_near_feed(double precision, double precision, text),
  api.get_weekend_strip(double precision, double precision)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION api.get_near_feed(double precision, double precision, text) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION api.get_weekend_strip(double precision, double precision) TO anon, authenticated;

-- Hourly at :15, after the place totals at :05.
SELECT cron.schedule('refresh_post_ranks', '15 * * * *', $cron$SELECT private.refresh_post_ranks()$cron$);

COMMIT;
