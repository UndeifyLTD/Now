-- DB-70: query plans for the slow reads in measure.sql. Their functions set search_path, so
-- Postgres can't inline them and EXPLAIN on a call shows only "Function Scan"; these are the
-- functions' own queries with the arguments written in, as they stood when this was written
-- (ranked_nearby from DB-45, get_follow_pins from DB-55, the followed part of DB-38's
-- place_visible_posts). Run after launch_scale.sql. Read only.
\pset footer off

\echo '=== Near you candidates (DB-45 ranked_nearby), member 4000, Lekki, 30 days, first page'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
WITH settings AS (
  SELECT feed.radius_m, feed.gravity,
         extensions.ST_SetSRID(extensions.ST_MakePoint(3.47, 6.44), 4326) AS point,
         feed.radius_m / 111000.0 / GREATEST(pg_catalog.cos(pg_catalog.radians(6.44)), 0.05) AS degrees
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
    AND post.published_on >= private.lagos_date() - 30
    AND post.author_id <> '00000000-0000-4000-a000-000000000fa0'
    AND NOT EXISTS (SELECT 1 FROM app.block_pairs AS block WHERE block.a_id = '00000000-0000-4000-a000-000000000fa0' AND block.b_id = post.author_id)
    AND NOT EXISTS (SELECT 1 FROM app.mutes AS mute WHERE mute.member_id = '00000000-0000-4000-a000-000000000fa0' AND mute.muted_id = post.author_id)
)
SELECT candidates.id, candidates.score, candidates.published_on, candidates.day_rank
FROM candidates
ORDER BY candidates.score DESC, candidates.published_on DESC, candidates.day_rank DESC, candidates.id DESC
LIMIT 21;

\echo '=== Follow pins (DB-55 get_follow_pins), the heaviest follower, 1-degree box over Lagos'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT post.place_id, pg_catalog.count(DISTINCT post.author_id) AS people
FROM app.follows AS follow
JOIN app.posts AS post ON post.author_id = follow.followed_id AND post.status = 'live'
JOIN app.places AS place ON place.id = post.place_id
JOIN app.categories AS category ON category.id = place.category_id
WHERE follow.follower_id = '00000000-0000-4000-a000-000000000001'
  AND place.status = 'live'
  AND place.geom OPERATOR(extensions.&&) extensions.ST_MakeEnvelope(3.0, 6.0, 4.0, 7.0, 4326)
  AND EXISTS (SELECT 1 FROM app.post_photos AS photo WHERE photo.post_id = post.id)
  AND NOT private.is_muted('00000000-0000-4000-a000-000000000001', post.author_id)
  AND private.can_view('00000000-0000-4000-a000-000000000001', post.id)
GROUP BY post.place_id
ORDER BY people DESC, post.place_id
LIMIT 300;

\echo '=== Preview, followed part (DB-38 place_visible_posts), the heaviest follower, busiest place, photos only'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT post.id
FROM (
  SELECT '00000000-0000-4000-a000-000000000001'::uuid AS member_id
  UNION ALL
  SELECT follow.followed_id FROM app.follows AS follow
  WHERE follow.follower_id = '00000000-0000-4000-a000-000000000001'
    AND NOT private.is_muted('00000000-0000-4000-a000-000000000001', follow.followed_id)
) AS who
CROSS JOIN LATERAL (
  SELECT candidate.id, candidate.published_on, candidate.day_rank
  FROM app.posts AS candidate
  WHERE candidate.author_id = who.member_id
    AND candidate.place_id = '00000000-0000-4000-b000-000000000001'
    AND candidate.status = 'live'
    AND EXISTS (SELECT 1 FROM app.post_photos AS photo WHERE photo.post_id = candidate.id)
    AND private.can_view('00000000-0000-4000-a000-000000000001', candidate.id)
  ORDER BY candidate.published_on DESC, candidate.day_rank DESC, candidate.id DESC
  LIMIT 5
) AS post
ORDER BY post.published_on DESC, post.day_rank DESC, post.id DESC
LIMIT 5;
