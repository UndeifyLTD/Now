-- DB-38: place reads (system architecture F-08, AD-11, AD-12, EC-77; FR-PLC-02, FR-PLC-03,
-- FR-PLC-05, FR-PLC-06, FR-PLC-09, FR-PLC-12, FR-MAP-12 as amended). Guests (through the edge
-- function) and members:
--   api.get_place(public_id)                   the place page: the place, its public summary, a
--       photo grid, "people you follow went", and the member's own saved and "Been here" state.
--   api.get_place_preview(place)               the card a pin tap opens: the place, its public
--       summary, the best photo for this viewer, "people you follow went", saved; below the
--       summary threshold, the newest post the viewer may see, shown as one person's post.
--   api.get_place_posts(place, order, cursor)  the place's posts: the member's own and those of
--       people they follow first (newest first), then everyone else's public posts, newest or
--       most liked. Each post is a feed item: its own verdict and price, the team badge and
--       visit month for "NOW team · visited [date]", likes and comments as the viewer may see them.
--
-- The summary is the public one only (place_stats: eligible public posts, each number past its own
-- threshold, the same numbers as the pins). Friends-only posts reach a viewer as posts with their
-- authors, never inside a rolled-up number; a friend-inclusive summary (FR-PLC-04 "may") is not
-- built, proposed for Tolu. Every post shown passes the visibility rule: the followed part asks
-- can_view for each post; the rest is the public projection written inline (EC-77) for a place the
-- viewer may see, checked in the same statement, minus blocked authors; the DB-38 tests check both
-- against can_view. A muted person's posts are hidden everywhere for the muter (F-06), here too.
-- Merged places answer for the place they were merged into. A place the viewer may not see
-- (unknown, rejected, someone else's unchecked place) is "not found" every time; that error undoes
-- the rate count, which is accepted because place IDs can't be guessed (random UUIDs and 12-letter
-- public IDs; NOW-SF-193). Drafted by Junior for Tolu, 2026-10-30.
BEGIN;

-- Place reads a member may make (proposed, Tolu to confirm): 1,200 place pages and previews an
-- hour, since a preview opens with every pin tap, and 600 pages of a place's posts, as for feeds,
-- so an account can't copy posts in bulk (NOW-SF-194). Guests are limited by the edge function
-- and AWS WAF, which must limit place reads per IP before guests go live.
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES
  ('place_reads', 1200, 3600),
  ('place_posts', 600, 3600)
ON CONFLICT (action) DO NOTHING;

-- One author's live posts at one place, newest first: the followed parts walk this per person.
CREATE INDEX posts_author_place_idx ON app.posts (author_id, place_id, published_on DESC, day_rank DESC, id DESC)
WHERE status = 'live';

-- The place as every read shows it. The pin is the place's, never a person's; an unchecked place
-- reaches only its adder and their friends, who already see it on their map.
CREATE FUNCTION private.place_card(p_place uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.jsonb_build_object(
    'id', place.id,
    'public_id', place.public_id,
    'name', place.name,
    'category', place.category_id,
    'chip', category.chip,
    'area', area.name,
    'status', place.status,
    'lat', extensions.ST_Y(place.geom),
    'lng', extensions.ST_X(place.geom)
  )
  FROM app.places AS place
  JOIN app.categories AS category ON category.id = place.category_id
  LEFT JOIN app.areas AS area ON area.id = place.area_id
  WHERE place.id = p_place;
$function$;

-- The public summary, as the pins show it (DB-55): worth_10 (the worth-it share out of 10, null
-- until min_summary_posts eligible public posts from as many people, FR-MAP-12), raters and posts
-- (only beside worth_10: how many people and public posts it rests on, FR-PLC-02), price (the
-- middle bucket or 'varies', null until min_price_givers people gave one), and the vibe and
-- practical tag summary (FR-PLC-09, empty below the threshold). Only numbers already past their
-- threshold; no score, no exact share.
CREATE FUNCTION private.place_summary(p_place uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.jsonb_build_object(
    'worth_10', pg_catalog.round(stats.worth_rate * 10)::integer,
    'raters', CASE WHEN stats.worth_rate IS NOT NULL THEN stats.raters END,
    'posts', CASE WHEN stats.worth_rate IS NOT NULL THEN stats.eligible_public_post_count END,
    'price', CASE WHEN stats.price_varies THEN 'varies' ELSE stats.price_median END,
    'tags', COALESCE(stats.top_tags, '{"vibe": [], "practical": []}'::jsonb)
  )
  FROM (SELECT 1) AS one
  LEFT JOIN app.place_stats AS stats ON stats.place_id = p_place;
$function$;

-- Posts at a place the viewer may see, newest first in two parts of up to p_limit each:
--   followed  the viewer's own and those of people they follow and haven't muted, each checked
--             by can_view (members only)
--   the rest  public posts by public, active accounts the viewer neither follows nor has muted,
--             minus blocked authors: what can_view allows anyone else at a place the viewer may
--             see, written inline so the query walks posts_public_idx and stops early (EC-77)
-- Nothing at all unless the viewer may see the place. p_with_photo keeps posts with a photo only.
-- Callers order and cut the rows themselves. get_place_posts repeats these rules with its cursor;
-- the two must match.
CREATE FUNCTION private.place_visible_posts(p_viewer uuid, p_place uuid, p_with_photo boolean, p_limit integer)
RETURNS TABLE (post_id uuid, author_id uuid, followed boolean, published_on date, day_rank integer)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  WITH place_ok AS (
    SELECT private.place_visible(p_place, p_viewer) AS visible
  )
  (
    SELECT post.id, post.author_id, true, post.published_on, post.day_rank
    FROM place_ok
    CROSS JOIN (
      SELECT p_viewer AS member_id WHERE p_viewer IS NOT NULL
      UNION ALL
      SELECT follow.followed_id
      FROM app.follows AS follow
      WHERE follow.follower_id = p_viewer AND NOT private.is_muted(p_viewer, follow.followed_id)
    ) AS who
    CROSS JOIN LATERAL (
      SELECT candidate.id, candidate.author_id, candidate.published_on, candidate.day_rank
      FROM app.posts AS candidate
      WHERE candidate.author_id = who.member_id
        AND candidate.place_id = p_place
        AND candidate.status = 'live'
        AND (NOT p_with_photo OR EXISTS (SELECT 1 FROM app.post_photos AS photo WHERE photo.post_id = candidate.id))
        AND private.can_view(p_viewer, candidate.id)
      ORDER BY candidate.published_on DESC, candidate.day_rank DESC, candidate.id DESC
      LIMIT p_limit
    ) AS post
    WHERE place_ok.visible
    ORDER BY post.published_on DESC, post.day_rank DESC, post.id DESC
    LIMIT p_limit
  )
  UNION ALL
  (
    SELECT post.id, post.author_id, false, post.published_on, post.day_rank
    FROM place_ok
    CROSS JOIN app.posts AS post
    JOIN app.members AS author ON author.id = post.author_id
    WHERE place_ok.visible
      AND post.place_id = p_place
      AND post.status = 'live'
      AND post.audience = 'public'
      AND author.status = 'active'
      AND NOT author.is_private
      AND (NOT p_with_photo OR EXISTS (SELECT 1 FROM app.post_photos AS photo WHERE photo.post_id = post.id))
      AND (p_viewer IS NULL OR (
        post.author_id <> p_viewer
        AND NOT private.is_blocked(p_viewer, post.author_id)
        AND NOT private.is_follower(p_viewer, post.author_id)
        AND NOT private.is_muted(p_viewer, post.author_id)
      ))
    ORDER BY post.published_on DESC, post.day_rank DESC, post.id DESC
    LIMIT p_limit
  );
$function$;

-- "People you follow went" (FR-PLC-05): people the viewer follows and hasn't muted with a live
-- post at the place the viewer may see, friends first, then the most recent. count is all of
-- them; people the first p_limit, each with their profile photo link (null if they have none).
CREATE FUNCTION private.followed_went(p_viewer uuid, p_place uuid, p_limit integer)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  WITH went AS (
    SELECT follow.followed_id AS member_id,
           private.is_friend(p_viewer, follow.followed_id) AS is_friend,
           latest.published_on,
           latest.day_rank
    FROM app.follows AS follow
    CROSS JOIN LATERAL (
      SELECT post.published_on, post.day_rank
      FROM app.posts AS post
      WHERE post.author_id = follow.followed_id
        AND post.place_id = p_place
        AND post.status = 'live'
        AND private.can_view(p_viewer, post.id)
      ORDER BY post.published_on DESC, post.day_rank DESC, post.id DESC
      LIMIT 1
    ) AS latest
    WHERE follow.follower_id = p_viewer
      AND NOT private.is_muted(p_viewer, follow.followed_id)
  )
  SELECT pg_catalog.jsonb_build_object(
    'count', (SELECT pg_catalog.count(*)::integer FROM went),
    'people', COALESCE((
      SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
               'username', member.username,
               'display_name', member.display_name,
               'is_team', member.is_team,
               'is_friend', top.is_friend,
               'photo', private.sign_photo_url(p_viewer, member.photo_id, 's')
             ) ORDER BY top.is_friend DESC, top.published_on DESC, top.day_rank DESC, top.member_id)
      FROM (
        SELECT * FROM went
        ORDER BY went.is_friend DESC, went.published_on DESC, went.day_rank DESC, went.member_id
        LIMIT p_limit
      ) AS top
      JOIN app.members AS member ON member.id = top.member_id
    ), '[]'::jsonb)
  );
$function$;

-- One post shown on the preview card below the summary threshold (FR-MAP-12 as amended): one
-- person's post, with its author, its own verdict and price (left out while the rating is held
-- for review, FR-POST-16) and its date. "people" is always 1, so the app never styles it as the
-- place's verdict. The caller has checked the viewer may see the post.
CREATE FUNCTION private.place_post_brief(p_post uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.jsonb_build_object(
    'id', post.id,
    'author', pg_catalog.jsonb_build_object(
      'username', author.username, 'display_name', author.display_name, 'is_team', author.is_team
    ),
    'verdict', rating.verdict,
    'price_bucket', rating.price_bucket,
    'published_on', post.published_on,
    'visited_month', post.visited_month,
    'people', 1
  )
  FROM app.posts AS post
  JOIN app.members AS author ON author.id = post.author_id
  LEFT JOIN app.ratings AS rating
    ON rating.source = 'post' AND rating.source_id = post.id AND rating.status IN ('pending', 'active', 'superseded')
  WHERE post.id = p_post;
$function$;

-- The place page (FR-PLC-03). The share link's public ID, or an old one from before a merge.
-- {"place", "summary", "photos": up to 12 [{post, url}], followed first, then newest, one small
-- photo per post; "followed_went": {count, people (10)} or null for a guest; "saved",
-- "been_here": the member's own state, null for a guest}. Directions use place.lat and place.lng.
CREATE FUNCTION api.get_place(p_public_id text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_viewer uuid := private.require_edge_or_member();
  v_place uuid;
BEGIN
  IF v_viewer IS NOT NULL THEN
    PERFORM private.check_rate(v_viewer::text, 'place_reads');
  END IF;
  IF p_public_id IS NULL OR p_public_id !~ '^[A-Za-z0-9]{12}$' THEN
    PERFORM private.bad_request();
  END IF;
  v_place := private.resolve_public_id(p_public_id);
  IF v_place IS NULL OR NOT private.place_visible(v_place, v_viewer) THEN
    PERFORM private.not_found();
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'place', private.place_card(v_place),
    'summary', private.place_summary(v_place),
    'photos', COALESCE((
      SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('post', grid.post_id, 'url', grid.url) ORDER BY grid.n)
      FROM (
        SELECT visible.post_id,
               private.sign_photo_url(v_viewer, first_photo.photo_id, 's') AS url,
               pg_catalog.row_number() OVER (
                 ORDER BY visible.followed DESC, visible.published_on DESC, visible.day_rank DESC, visible.post_id DESC
               ) AS n
        FROM private.place_visible_posts(v_viewer, v_place, true, 12) AS visible
        CROSS JOIN LATERAL (
          SELECT photo.photo_id FROM app.post_photos AS photo
          WHERE photo.post_id = visible.post_id
          ORDER BY photo.position
          LIMIT 1
        ) AS first_photo
      ) AS grid
      WHERE grid.n <= 12 AND grid.url IS NOT NULL
    ), '[]'::jsonb),
    'followed_went', CASE WHEN v_viewer IS NOT NULL THEN private.followed_went(v_viewer, v_place, 10) END,
    'saved', CASE WHEN v_viewer IS NOT NULL THEN EXISTS (
      SELECT 1 FROM app.saves AS saved WHERE saved.member_id = v_viewer AND saved.place_id = v_place
    ) END,
    'been_here', CASE WHEN v_viewer IS NOT NULL THEN EXISTS (
      SELECT 1 FROM app.been_here AS been WHERE been.member_id = v_viewer AND been.place_id = v_place
    ) END
  );
END;
$function$;

-- The preview card a pin tap opens (FR-PLC-02, FR-MAP-12, AD-11), by the place ID the pin carries.
-- {"place", "summary", "photo": {post, url} or null: the best photo for this viewer, from a friend
-- first, then someone they follow, then anyone's public post, newest first;
-- "newest_post": while summary.worth_10 is null, the newest post the viewer may see as one
-- person's post (place_post_brief), otherwise null; "followed_went": {count, people (3)} or null
-- for a guest; "saved": the member's own, null for a guest}. No save or "Been here" counts.
CREATE FUNCTION api.get_place_preview(p_place uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_viewer uuid := private.require_edge_or_member();
  v_place uuid;
  v_summary jsonb;
BEGIN
  IF v_viewer IS NOT NULL THEN
    PERFORM private.check_rate(v_viewer::text, 'place_reads');
  END IF;
  IF p_place IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  v_place := private.resolve_place(p_place);
  IF v_place IS NULL OR NOT private.place_visible(v_place, v_viewer) THEN
    PERFORM private.not_found();
  END IF;
  v_summary := private.place_summary(v_place);

  RETURN pg_catalog.jsonb_build_object(
    'place', private.place_card(v_place),
    'summary', v_summary,
    'photo', (
      SELECT pg_catalog.jsonb_build_object('post', best.post_id, 'url', best.url)
      FROM (
        SELECT visible.post_id, visible.followed, visible.published_on, visible.day_rank,
               v_viewer IS NOT NULL AND private.is_friend(v_viewer, visible.author_id) AS by_friend,
               private.sign_photo_url(v_viewer, first_photo.photo_id, 's') AS url
        FROM private.place_visible_posts(v_viewer, v_place, true, 5) AS visible
        CROSS JOIN LATERAL (
          SELECT photo.photo_id FROM app.post_photos AS photo
          WHERE photo.post_id = visible.post_id
          ORDER BY photo.position
          LIMIT 1
        ) AS first_photo
      ) AS best
      WHERE best.url IS NOT NULL
      ORDER BY best.by_friend DESC, best.followed DESC, best.published_on DESC, best.day_rank DESC, best.post_id DESC
      LIMIT 1
    ),
    'newest_post', CASE WHEN v_summary ->> 'worth_10' IS NULL THEN (
      SELECT private.place_post_brief(newest.post_id)
      FROM private.place_visible_posts(v_viewer, v_place, false, 1) AS newest
      ORDER BY newest.published_on DESC, newest.day_rank DESC, newest.post_id DESC
      LIMIT 1
    ) END,
    'followed_went', CASE WHEN v_viewer IS NOT NULL THEN private.followed_went(v_viewer, v_place, 3) END,
    'saved', CASE WHEN v_viewer IS NOT NULL THEN EXISTS (
      SELECT 1 FROM app.saves AS saved WHERE saved.member_id = v_viewer AND saved.place_id = v_place
    ) END
  );
END;
$function$;

-- The place's posts (FR-PLC-03, FR-PLC-12), 20 a page behind an encrypted cursor bound to the
-- viewer, the place and the order. A member's own posts and those of people they follow come
-- first, newest first; then everyone else's public posts, newest first ('newest') or by weighted
-- public likes ('liked': app.post_rank, counted hourly from likes made while the post was public;
-- older than 90 days counts as none), then newest. Each post is private.feed_item plus "followed".
-- {"posts": [...], "next": cursor or null}.
CREATE FUNCTION api.get_place_posts(p_place uuid, p_order text, p_cursor text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_viewer uuid := private.require_edge_or_member();
  v_order text := COALESCE(p_order, 'newest');
  v_place uuid;
  v_kind text;
  v_after jsonb;
  v_after_part integer;
  v_after_w numeric;
  v_after_on date;
  v_after_rank integer;
  v_after_post uuid;
  v_found integer := 0;
  v_rows jsonb;
  v_last record;
  v_count integer;
BEGIN
  IF v_viewer IS NOT NULL THEN
    PERFORM private.check_rate(v_viewer::text, 'place_posts');
  END IF;
  IF p_place IS NULL OR v_order NOT IN ('newest', 'liked') THEN
    PERFORM private.bad_request();
  END IF;
  v_place := private.resolve_place(p_place);
  IF v_place IS NULL OR NOT private.place_visible(v_place, v_viewer) THEN
    PERFORM private.not_found();
  END IF;

  v_kind := 'place:' || v_place::text || ':' || v_order;
  v_after := private.decode_cursor(v_kind, p_cursor);
  IF v_after IS NOT NULL THEN
    IF pg_catalog.jsonb_typeof(v_after -> 'f') IS DISTINCT FROM 'number'
      OR pg_catalog.jsonb_typeof(v_after -> 'w') IS DISTINCT FROM 'number'
      OR pg_catalog.jsonb_typeof(v_after -> 'd') IS DISTINCT FROM 'string'
      OR pg_catalog.jsonb_typeof(v_after -> 'r') IS DISTINCT FROM 'number'
      OR pg_catalog.jsonb_typeof(v_after -> 'p') IS DISTINCT FROM 'string'
      OR (v_after ->> 'f') NOT IN ('1', '2')
      OR (v_after ->> 'f' = '1' AND v_viewer IS NULL)
    THEN
      PERFORM private.bad_request();
    END IF;
    v_after_part := (v_after ->> 'f')::integer;
    v_after_w := (v_after ->> 'w')::numeric;
    v_after_on := (v_after ->> 'd')::date;
    v_after_rank := (v_after ->> 'r')::integer;
    v_after_post := (v_after ->> 'p')::uuid;
  END IF;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.place_page (
    post_id uuid, part integer, w numeric, published_on date, day_rank integer
  ) ON COMMIT DROP;
  TRUNCATE pg_temp.place_page;

  -- The followed part: as place_visible_posts, from the cursor on.
  IF v_viewer IS NOT NULL AND (v_after IS NULL OR v_after_part = 1) THEN
    INSERT INTO pg_temp.place_page
    SELECT post.id, 1, 0, post.published_on, post.day_rank
    FROM (
      SELECT v_viewer AS member_id
      UNION ALL
      SELECT follow.followed_id
      FROM app.follows AS follow
      WHERE follow.follower_id = v_viewer AND NOT private.is_muted(v_viewer, follow.followed_id)
    ) AS who
    CROSS JOIN LATERAL (
      SELECT candidate.id, candidate.published_on, candidate.day_rank
      FROM app.posts AS candidate
      WHERE candidate.author_id = who.member_id
        AND candidate.place_id = v_place
        AND candidate.status = 'live'
        AND (v_after IS NULL OR (candidate.published_on, candidate.day_rank, candidate.id) < (v_after_on, v_after_rank, v_after_post))
        AND private.can_view(v_viewer, candidate.id)
      ORDER BY candidate.published_on DESC, candidate.day_rank DESC, candidate.id DESC
      LIMIT 21
    ) AS post
    ORDER BY post.published_on DESC, post.day_rank DESC, post.id DESC
    LIMIT 21;
    GET DIAGNOSTICS v_found = ROW_COUNT;
  END IF;

  -- The rest: as place_visible_posts, in the chosen order, from the cursor on (or from the start
  -- when the cursor is still in the followed part). The place is checked again in this statement,
  -- so an unfriending or a rejection committed since the check above ends access here too
  -- (NOW-SF-192); the followed part's can_view already does.
  IF v_found < 21 THEN
    INSERT INTO pg_temp.place_page
    SELECT ranked.id, 2, ranked.w, ranked.published_on, ranked.day_rank
    FROM (
      SELECT post.id, post.published_on, post.day_rank,
             CASE WHEN v_order = 'liked' THEN COALESCE(rank.like_weight, 0) ELSE 0 END AS w
      FROM (SELECT private.place_visible(v_place, v_viewer) AS visible) AS place_ok
      CROSS JOIN app.posts AS post
      JOIN app.members AS author ON author.id = post.author_id
      LEFT JOIN app.post_rank AS rank ON rank.post_id = post.id
      WHERE place_ok.visible
        AND post.place_id = v_place
        AND post.status = 'live'
        AND post.audience = 'public'
        AND author.status = 'active'
        AND NOT author.is_private
        AND (v_viewer IS NULL OR (
          post.author_id <> v_viewer
          AND NOT private.is_blocked(v_viewer, post.author_id)
          AND NOT private.is_follower(v_viewer, post.author_id)
          AND NOT private.is_muted(v_viewer, post.author_id)
        ))
    ) AS ranked
    WHERE v_after IS NULL OR v_after_part = 1
       OR (ranked.w, ranked.published_on, ranked.day_rank, ranked.id) < (v_after_w, v_after_on, v_after_rank, v_after_post)
    ORDER BY ranked.w DESC, ranked.published_on DESC, ranked.day_rank DESC, ranked.id DESC
    LIMIT 21 - v_found;
  END IF;

  SELECT pg_catalog.count(*)::integer INTO v_count FROM pg_temp.place_page;
  SELECT COALESCE(pg_catalog.jsonb_agg(
           private.feed_item(v_viewer, top.post_id) || pg_catalog.jsonb_build_object('followed', top.part = 1)
           ORDER BY top.part, top.w DESC, top.published_on DESC, top.day_rank DESC, top.post_id DESC
         ), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT * FROM pg_temp.place_page AS page
    ORDER BY page.part, page.w DESC, page.published_on DESC, page.day_rank DESC, page.post_id DESC
    LIMIT 20
  ) AS top;
  SELECT page.part, page.w, page.post_id, page.published_on, page.day_rank INTO v_last
  FROM pg_temp.place_page AS page
  ORDER BY page.part, page.w DESC, page.published_on DESC, page.day_rank DESC, page.post_id DESC
  OFFSET 19 LIMIT 1;

  RETURN pg_catalog.jsonb_build_object(
    'posts', v_rows,
    'next', CASE WHEN v_count > 20 THEN private.encode_cursor(v_kind, pg_catalog.jsonb_build_object(
      'f', v_last.part, 'w', v_last.w, 'd', v_last.published_on::text, 'r', v_last.day_rank, 'p', v_last.post_id::text
    )) END
  );
END;
$function$;

REVOKE ALL ON FUNCTION
  private.place_card(uuid),
  private.place_summary(uuid),
  private.place_visible_posts(uuid, uuid, boolean, integer),
  private.followed_went(uuid, uuid, integer),
  private.place_post_brief(uuid),
  api.get_place(text),
  api.get_place_preview(uuid),
  api.get_place_posts(uuid, text, text)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
  api.get_place(text),
  api.get_place_preview(uuid),
  api.get_place_posts(uuid, text, text)
TO anon, authenticated;

COMMIT;
