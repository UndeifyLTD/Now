-- DB-55: map pins (system architecture AD-11, F-01, §4.6; FR-MAP-03, FR-MAP-05, FR-MAP-06,
-- FR-MAP-07, FR-MAP-10, NFR-PRIV-12).
--   api.get_pins_tile(z, x, y, category)   "Everyone": one map tile, the same for every viewer,
--       through the edge function only (cached there), from the public projection only. A pin
--       carries the place, its category and the hourly totals already past their thresholds;
--       nothing about who posted. Public-ness is checked again when read, so a place whose last
--       public photo post went private, hidden or deleted loses its pin at once, not at the
--       next hourly count (AD-11 pass 2).
--   api.get_follow_pins(west, south, east, north, category)   "People I follow", members only:
--       places where people the member follows have a post the member may see (can_view) with a
--       photo; mutes applied, blocks through can_view. A pin carries how many of those people
--       posted there, nothing from posts the member can't see (NFR-PRIV-12). The app keeps these
--       in memory only (EC-100).
-- Category: null or 'all', a chip ('eat', 'drinks', 'cafes', 'go_out', 'outdoors'), or
-- 'free_or_cheap' (a price filter, not a type: the public price under ₦10k; for follow pins, a
-- visible post rated under ₦10k). Zoom 10 to 16 and 300 pins a tile or box, the best first, are
-- proposed (Tolu to confirm with the map screen). Drafted by Junior for Isaac, 2026-10-30.
BEGIN;

INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('follow_pins', 600, 3600)
ON CONFLICT (action) DO NOTHING;

-- True when p_category is a filter the map offers; null means all.
CREATE FUNCTION private.pin_category_ok(p_category text)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT p_category IS NULL
      OR p_category IN ('all', 'eat', 'drinks', 'cafes', 'go_out', 'outdoors', 'free_or_cheap');
$function$;

-- One pin as a GeoJSON feature: the place's point, ID, public ID, name, category and chip, and
-- p_properties.
CREATE FUNCTION private.pin_feature(p_place uuid, p_properties jsonb)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.jsonb_build_object(
    'type', 'Feature',
    'geometry', pg_catalog.jsonb_build_object(
      'type', 'Point',
      'coordinates', pg_catalog.jsonb_build_array(extensions.ST_X(place.geom), extensions.ST_Y(place.geom))
    ),
    'properties', pg_catalog.jsonb_build_object(
      'id', place.id, 'public_id', place.public_id, 'name', place.name,
      'category', place.category_id, 'chip', category.chip
    ) || p_properties
  )
  FROM app.places AS place
  JOIN app.categories AS category ON category.id = place.category_id
  WHERE place.id = p_place;
$function$;

-- The shared tile (web map z/x/y). Each pin's properties: worth_10 (worth-it share out of 10,
-- rounded; null below the summary threshold), raters (only beside worth_10), price (the middle
-- price bucket, 'varies', or null below its threshold). No score: it orders the pins only.
CREATE FUNCTION api.get_pins_tile(p_z integer, p_x integer, p_y integer, p_category text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_n double precision;
  v_box extensions.geometry;
  v_features jsonb;
BEGIN
  PERFORM private.require_edge();
  IF p_z IS NULL OR p_z NOT BETWEEN 10 AND 16
    OR p_x IS NULL OR p_y IS NULL OR p_x < 0 OR p_y < 0 OR p_x >= (1 << p_z) OR p_y >= (1 << p_z)
    OR NOT private.pin_category_ok(p_category)
  THEN
    PERFORM private.bad_request();
  END IF;
  v_n := (1 << p_z)::double precision;
  v_box := extensions.ST_MakeEnvelope(
    p_x / v_n * 360 - 180,
    pg_catalog.degrees(pg_catalog.atan(pg_catalog.sinh(pg_catalog.pi() * (1 - 2 * (p_y + 1) / v_n)))),
    (p_x + 1) / v_n * 360 - 180,
    pg_catalog.degrees(pg_catalog.atan(pg_catalog.sinh(pg_catalog.pi() * (1 - 2 * p_y / v_n)))),
    4326
  );

  SELECT COALESCE(pg_catalog.jsonb_agg(pin.feature ORDER BY pin.score DESC, pin.id), '[]'::jsonb)
  INTO v_features
  FROM (
    SELECT place.id, stats.score,
           private.pin_feature(place.id, pg_catalog.jsonb_build_object(
             'worth_10', pg_catalog.round(stats.worth_rate * 10)::integer,
             'raters', CASE WHEN stats.worth_rate IS NOT NULL THEN stats.raters END,
             'price', CASE WHEN stats.price_varies THEN 'varies' ELSE stats.price_median END
           )) AS feature
    FROM app.places AS place
    JOIN app.place_stats AS stats ON stats.place_id = place.id AND stats.public_pin
    JOIN app.categories AS category ON category.id = place.category_id
    WHERE place.status = 'live'
      AND place.geom OPERATOR(extensions.&&) v_box
      AND (p_category IS NULL OR p_category = 'all' OR category.chip = p_category
           OR (p_category = 'free_or_cheap' AND stats.price_median = 'under_10k' AND NOT stats.price_varies))
      AND EXISTS (
        SELECT 1 FROM private.public_posts AS post
        JOIN app.post_photos AS photo ON photo.post_id = post.id
        WHERE post.place_id = place.id
      )
    ORDER BY stats.score DESC, place.id
    LIMIT 300
  ) AS pin;

  RETURN pg_catalog.jsonb_build_object('type', 'FeatureCollection', 'features', v_features);
END;
$function$;

-- The member's own pins for a map box of at most 1 degree each way. Each pin's properties:
-- people, how many people the member follows have a post there the member may see.
CREATE FUNCTION api.get_follow_pins(
  p_west double precision, p_south double precision, p_east double precision, p_north double precision,
  p_category text
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_features jsonb;
BEGIN
  IF p_west IS NULL OR p_south IS NULL OR p_east IS NULL OR p_north IS NULL
    OR p_west < -180 OR p_east > 180 OR p_south < -85 OR p_north > 85
    OR p_east <= p_west OR p_north <= p_south OR p_east - p_west > 1 OR p_north - p_south > 1
    OR NOT private.pin_category_ok(p_category)
  THEN
    PERFORM private.bad_request();
  END IF;
  PERFORM private.check_rate(v_member::text, 'follow_pins');

  SELECT COALESCE(pg_catalog.jsonb_agg(
           private.pin_feature(pin.place_id, pg_catalog.jsonb_build_object('people', pin.people))
           ORDER BY pin.people DESC, pin.place_id
         ), '[]'::jsonb)
  INTO v_features
  FROM (
    SELECT post.place_id, pg_catalog.count(DISTINCT post.author_id) AS people
    FROM app.follows AS follow
    JOIN app.posts AS post ON post.author_id = follow.followed_id AND post.status = 'live'
    JOIN app.places AS place ON place.id = post.place_id
    JOIN app.categories AS category ON category.id = place.category_id
    WHERE follow.follower_id = v_member
      AND place.status = 'live'
      AND place.geom OPERATOR(extensions.&&) extensions.ST_MakeEnvelope(p_west, p_south, p_east, p_north, 4326)
      AND EXISTS (SELECT 1 FROM app.post_photos AS photo WHERE photo.post_id = post.id)
      AND (p_category IS NULL OR p_category = 'all' OR category.chip = p_category
           OR (p_category = 'free_or_cheap' AND EXISTS (
             SELECT 1 FROM app.ratings AS rating
             WHERE rating.source = 'post' AND rating.source_id = post.id AND rating.price_bucket = 'under_10k'
           )))
      AND NOT private.is_muted(v_member, post.author_id)
      AND private.can_view(v_member, post.id)
    GROUP BY post.place_id
    ORDER BY people DESC, post.place_id
    LIMIT 300
  ) AS pin;

  RETURN pg_catalog.jsonb_build_object('type', 'FeatureCollection', 'features', v_features);
END;
$function$;

REVOKE ALL ON FUNCTION
  private.pin_category_ok(text),
  private.pin_feature(uuid, jsonb),
  api.get_pins_tile(integer, integer, integer, text),
  api.get_follow_pins(double precision, double precision, double precision, double precision, text)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION api.get_pins_tile(integer, integer, integer, text) TO anon;
GRANT EXECUTE ON FUNCTION
  api.get_follow_pins(double precision, double precision, double precision, double precision, text)
TO authenticated;

COMMIT;
