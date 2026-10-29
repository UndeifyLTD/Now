-- DB-41: the feeds (system architecture F-09, AD-25, AD-28; FR-FEED-01, FR-FEED-02, NFR-PERF-07).
-- The Following feed reads the member's inbox (feed_items), newest day first and in random order
-- within a day, and checks every candidate again: the visibility rule (can_view, which covers
-- blocks and places), that the member still follows the author, and mutes. Past the newest 300
-- inbox rows it falls back to a direct query over the people they follow. Near you reads only the
-- public projection around the phone's rounded location; DB-45 replaces its order with the
-- weighted ranking. Also: the real seed_inbox and drop_from_inbox (replacing DB-17's stubs), list
-- and picked posts in the inbox through their snapshot, the daily trim to 300, and a stub of
-- Isaac's sign_photo_url (DB-50) so feed photos appear the day DB-50 lands. Drafted by Claude for
-- Tolu, 2026-10-29.
BEGIN;

-- Near you looks this far around the phone, at posts from the last near_days days (both proposed,
-- Tolu to confirm; DB-45's ranking may replace the window). Shown to guests by get_app_config like
-- every other setting; nothing in it is private.
INSERT INTO app.app_config (key, value) VALUES ('feeds', '{"near_radius_m": 10000, "near_days": 30}'::jsonb)
ON CONFLICT (key) DO NOTHING;

-- Feed pages a member may ask for (proposed, Tolu to confirm): 600 an hour, both feeds together.
-- Guests reach Near you only through the edge function, limited there and by AWS WAF.
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('feeds', 600, 3600)
ON CONFLICT (action) DO NOTHING;

-- The inbox index walks newest first all the way down, so a page stops after 21 rows (review M1).
DROP INDEX app.feed_items_order_idx;
CREATE INDEX feed_items_order_idx ON app.feed_items (member_id, published_on DESC, day_rank DESC, post_id DESC);
-- One author's live posts newest first, for the Following feed past the inbox and seed_inbox.
CREATE INDEX posts_author_live_idx ON app.posts (author_id, published_on DESC, day_rank DESC, id DESC)
WHERE status = 'live';

-- Contract stub for Isaac's DB-50 (contracts.md §2): no photo link yet. The feeds call it now, so
-- they need no change when the real signer replaces it.
CREATE FUNCTION private.sign_photo_url(p_viewer uuid, p_photo uuid, p_size text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT NULL::text;
$function$;
COMMENT ON FUNCTION private.sign_photo_url(uuid, uuid, text) IS 'contract stub: replaced by DB-50';

-- A new follow puts the author's newest 20 posts the follower may see into their inbox (F-05).
-- Called by Isaac's follow and request approval (DB-22). Replaces DB-17's stub.
CREATE OR REPLACE FUNCTION private.seed_inbox(p_follower uuid, p_author uuid)
RETURNS void
LANGUAGE sql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
  INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
  SELECT p_follower, post.id, post.author_id, post.published_on, post.day_rank
  FROM app.posts AS post
  WHERE post.author_id = p_author
    AND p_follower IS DISTINCT FROM p_author
    AND post.status = 'live'
    AND private.can_view(p_follower, post.id)
  ORDER BY post.published_on DESC, post.day_rank DESC, post.id DESC
  LIMIT 20
  ON CONFLICT (member_id, post_id) DO NOTHING;
$function$;
COMMENT ON FUNCTION private.seed_inbox(uuid, uuid) IS NULL;

-- An unfollow, a removed follower or a block clears the author's posts from the member's inbox.
-- Called by Isaac's DB-22 and DB-23. Replaces DB-17's stub. The read checks again anyway.
CREATE OR REPLACE FUNCTION private.drop_from_inbox(p_member uuid, p_author uuid)
RETURNS void
LANGUAGE sql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
  DELETE FROM app.feed_items AS item WHERE item.member_id = p_member AND item.author_id = p_author;
$function$;
COMMENT ON FUNCTION private.drop_from_inbox(uuid, uuid) IS NULL;

-- One post as a feed shows it: the date, never a time (FR-POST-08); the author's username, name
-- and team badge (the app shows "NOW team · visited [month]" from is_team and visited_month); the
-- place; the post's own verdict and price, unless held for integrity review (FR-POST-16); its
-- small photo links in order, none until DB-50 (a missing link is left out, so the count of
-- photos says nothing). Likes and comments come with DB-39. The caller has checked the viewer may
-- see the post.
CREATE FUNCTION private.feed_item(p_viewer uuid, p_post uuid)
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
    'place', pg_catalog.jsonb_build_object(
      'id', place.id, 'public_id', place.public_id, 'name', place.name, 'category', place.category_id
    ),
    'text', post.text,
    'tags', pg_catalog.to_jsonb(post.tags),
    'verdict', rating.verdict,
    'price_bucket', rating.price_bucket,
    'published_on', post.published_on,
    'visited_month', post.visited_month,
    'comments_off', post.comments_off,
    'photos', COALESCE((
      SELECT pg_catalog.jsonb_agg(signed.url ORDER BY signed.position)
      FROM (
        SELECT photo.position, private.sign_photo_url(p_viewer, photo.photo_id, 's') AS url
        FROM app.post_photos AS photo
        WHERE photo.post_id = post.id
      ) AS signed
      WHERE signed.url IS NOT NULL
    ), '[]'::jsonb)
  )
  FROM app.posts AS post
  JOIN app.members AS author ON author.id = post.author_id
  JOIN app.places AS place ON place.id = post.place_id
  LEFT JOIN app.ratings AS rating
    ON rating.source = 'post' AND rating.source_id = post.id AND rating.status IN ('pending', 'active', 'superseded')
  WHERE post.id = p_post;
$function$;

-- The Following feed (F-09): 20 a page behind an encrypted cursor bound to the member (AD-28).
-- Every inbox row is a candidate only: it shows only if the member may see the post now, still
-- follows its author and hasn't muted them. The inbox is read first, walking its index; only when
-- it runs out (the newest 300 are kept, and a new follow seeds only 20) does the page continue
-- with each followed account's own newest posts older than that point, at most 21 per account
-- (review M1). A post a new follow didn't seed and that is newer than the inbox's end shows only
-- on the author's profile. {"posts": [...], "next": cursor or null}.
CREATE FUNCTION api.get_following_feed(p_cursor text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_after jsonb := private.decode_cursor('following', p_cursor);
  v_after_on date;
  v_after_rank integer;
  v_after_post uuid;
  v_found integer;
  v_rows jsonb;
  v_last record;
  v_count integer;
BEGIN
  PERFORM private.check_rate(v_member::text, 'feeds');
  IF v_after IS NOT NULL THEN
    IF pg_catalog.jsonb_typeof(v_after -> 'd') IS DISTINCT FROM 'string'
      OR pg_catalog.jsonb_typeof(v_after -> 'r') IS DISTINCT FROM 'number'
      OR pg_catalog.jsonb_typeof(v_after -> 'p') IS DISTINCT FROM 'string'
    THEN
      PERFORM private.bad_request();
    END IF;
    v_after_on := (v_after ->> 'd')::date;
    v_after_rank := (v_after ->> 'r')::integer;
    v_after_post := (v_after ->> 'p')::uuid;
  END IF;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.feed_page (post_id uuid, published_on date, day_rank integer) ON COMMIT DROP;
  TRUNCATE pg_temp.feed_page;

  INSERT INTO pg_temp.feed_page
  SELECT item.post_id, item.published_on, item.day_rank
  FROM app.feed_items AS item
  WHERE item.member_id = v_member
    AND (v_after IS NULL OR (item.published_on, item.day_rank, item.post_id) < (v_after_on, v_after_rank, v_after_post))
    AND private.can_view(v_member, item.post_id)
    AND private.is_follower(v_member, item.author_id)
    AND NOT private.is_muted(v_member, item.author_id)
  ORDER BY item.published_on DESC, item.day_rank DESC, item.post_id DESC
  LIMIT 21;
  GET DIAGNOSTICS v_found = ROW_COUNT;

  IF v_found < 21 THEN
    -- The inbox has nothing visible older than its last row on this page (or the cursor), so the
    -- direct rows below never repeat one.
    IF v_found > 0 THEN
      SELECT page.published_on, page.day_rank, page.post_id INTO v_after_on, v_after_rank, v_after_post
      FROM pg_temp.feed_page AS page
      ORDER BY page.published_on, page.day_rank, page.post_id
      LIMIT 1;
    END IF;
    INSERT INTO pg_temp.feed_page
    SELECT later.id, later.published_on, later.day_rank
    FROM app.follows AS follow
    CROSS JOIN LATERAL (
      SELECT post.id, post.published_on, post.day_rank
      FROM app.posts AS post
      WHERE post.author_id = follow.followed_id
        AND post.status = 'live'
        AND (v_after_on IS NULL OR (post.published_on, post.day_rank, post.id) < (v_after_on, v_after_rank, v_after_post))
        AND private.can_view(v_member, post.id)
      ORDER BY post.published_on DESC, post.day_rank DESC, post.id DESC
      LIMIT 21 - v_found
    ) AS later
    WHERE follow.follower_id = v_member
      AND NOT private.is_muted(v_member, follow.followed_id)
    ORDER BY later.published_on DESC, later.day_rank DESC, later.id DESC
    LIMIT 21 - v_found;
  END IF;

  SELECT pg_catalog.count(*)::integer INTO v_count FROM pg_temp.feed_page;
  SELECT COALESCE(pg_catalog.jsonb_agg(private.feed_item(v_member, top.post_id)
    ORDER BY top.published_on DESC, top.day_rank DESC, top.post_id DESC), '[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT * FROM pg_temp.feed_page AS page
    ORDER BY page.published_on DESC, page.day_rank DESC, page.post_id DESC
    LIMIT 20
  ) AS top;
  SELECT page.post_id, page.published_on, page.day_rank INTO v_last
  FROM pg_temp.feed_page AS page
  ORDER BY page.published_on DESC, page.day_rank DESC, page.post_id DESC
  OFFSET 19 LIMIT 1;

  RETURN pg_catalog.jsonb_build_object(
    'posts', v_rows,
    'next', CASE WHEN v_count > 20 THEN private.encode_cursor('following', pg_catalog.jsonb_build_object(
      'd', v_last.published_on::text, 'r', v_last.day_rank, 'p', v_last.post_id::text
    )) END
  );
END;
$function$;

-- Near you (F-09): public posts from the last near_days days at places within the near radius of
-- the phone's location, newest day first and random within a day (DB-45 replaces the order with
-- the weighted ranking). Members (rate-limited) and guests (through the edge function). The location comes rounded to about 100 m and is
-- rounded again here; it is never stored or logged. A member never sees an author they blocked,
-- who blocked them, or whom they muted. 20 a page; the cursor is bound to the rounded location.
-- {"posts": [...], "next": cursor or null}.
CREATE FUNCTION api.get_near_feed(p_lat double precision, p_lng double precision, p_cursor text)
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
  v_after_on date;
  v_after_rank integer;
  v_after_post uuid;
  v_radius double precision;
  v_days integer;
  v_degrees double precision;
  v_point extensions.geometry;
  v_here extensions.geography;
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
    IF pg_catalog.jsonb_typeof(v_after -> 'd') IS DISTINCT FROM 'string'
      OR pg_catalog.jsonb_typeof(v_after -> 'r') IS DISTINCT FROM 'number'
      OR pg_catalog.jsonb_typeof(v_after -> 'p') IS DISTINCT FROM 'string'
    THEN
      PERFORM private.bad_request();
    END IF;
    v_after_on := (v_after ->> 'd')::date;
    v_after_rank := (v_after ->> 'r')::integer;
    v_after_post := (v_after ->> 'p')::uuid;
  END IF;

  -- Clamped to 1-50 km and 1-90 days whatever the setting says.
  SELECT CASE WHEN pg_catalog.jsonb_typeof(config.value -> 'near_radius_m') = 'number'
           THEN LEAST(GREATEST((config.value ->> 'near_radius_m')::double precision, 1000), 50000) END,
         CASE WHEN pg_catalog.jsonb_typeof(config.value -> 'near_days') = 'number'
           THEN LEAST(GREATEST((config.value ->> 'near_days')::numeric, 1), 90)::integer END
  INTO v_radius, v_days
  FROM app.app_config AS config WHERE config.key = 'feeds';
  v_radius := COALESCE(v_radius, 10000);
  v_days := COALESCE(v_days, 30);
  v_point := extensions.ST_SetSRID(extensions.ST_MakePoint(v_lng::double precision, v_lat::double precision), 4326);
  v_here := v_point::extensions.geography;
  -- A box a little larger than the circle, in degrees, so places_geom_idx does the first cut (review M2).
  v_degrees := v_radius / 111000.0
    / GREATEST(pg_catalog.cos(pg_catalog.radians(LEAST(pg_catalog.abs(v_lat), 85)::double precision)), 0.05);

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.near_page (
    post_id uuid, published_on date, day_rank integer, n integer
  ) ON COMMIT DROP;
  TRUNCATE pg_temp.near_page;
  INSERT INTO pg_temp.near_page
  SELECT post.id, post.published_on, post.day_rank,
         pg_catalog.row_number() OVER (ORDER BY post.published_on DESC, post.day_rank DESC, post.id DESC)::integer
  FROM private.public_posts AS post
  JOIN app.places AS place ON place.id = post.place_id
  WHERE place.geom OPERATOR(extensions.&&) extensions.ST_Expand(v_point, v_degrees)
    AND extensions.ST_DWithin(place.geom::extensions.geography, v_here, v_radius)
    AND post.published_on >= private.lagos_date() - v_days
    AND (v_after IS NULL OR (post.published_on, post.day_rank, post.id) < (v_after_on, v_after_rank, v_after_post))
    AND (v_viewer IS NULL OR (
      post.author_id <> v_viewer
      AND NOT private.is_blocked(v_viewer, post.author_id)
      AND NOT private.is_muted(v_viewer, post.author_id)
    ))
  ORDER BY post.published_on DESC, post.day_rank DESC, post.id DESC
  LIMIT 21;

  SELECT pg_catalog.count(*)::integer INTO v_count FROM pg_temp.near_page;
  SELECT COALESCE(pg_catalog.jsonb_agg(private.feed_item(v_viewer, page.post_id) ORDER BY page.n), '[]'::jsonb)
  INTO v_rows
  FROM pg_temp.near_page AS page WHERE page.n <= 20;
  SELECT page.post_id, page.published_on, page.day_rank INTO v_last FROM pg_temp.near_page AS page WHERE page.n = 20;

  RETURN pg_catalog.jsonb_build_object(
    'posts', v_rows,
    'next', CASE WHEN v_count > 20 THEN private.encode_cursor(v_kind, pg_catalog.jsonb_build_object(
      'd', v_last.published_on::text, 'r', v_last.day_rank, 'p', v_last.post_id::text
    )) END
  );
END;
$function$;

-- DB-34's publish step (as DB-46 left it), with list and picked posts now written to the inbox of
-- the people in their snapshot.
CREATE OR REPLACE FUNCTION private.publish_post(p_post uuid)
RETURNS text
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_post app.posts%ROWTYPE;
  v_author_status text;
  v_was_held boolean;
BEGIN
  SELECT * INTO v_post FROM app.posts WHERE id = p_post FOR UPDATE;
  IF NOT FOUND OR v_post.status NOT IN ('scheduled', 'held') OR v_post.published_on IS NOT NULL THEN
    PERFORM private.bad_request();
  END IF;
  v_was_held := v_post.status = 'held';

  SELECT member.status INTO v_author_status FROM app.members AS member WHERE member.id = v_post.author_id;
  IF v_author_status IS DISTINCT FROM 'active' THEN
    PERFORM private.hold_post(p_post, 'author_inactive');
    RETURN 'held';
  END IF;
  IF v_post.audience = 'list' AND v_post.list_id IS NULL THEN
    PERFORM private.hold_post(p_post, 'list_deleted');
    RETURN 'held';
  END IF;
  IF v_post.audience = 'picked' AND pg_catalog.cardinality(private.friends_among(
    v_post.author_id, ARRAY(SELECT pick.member_id FROM app.post_picks AS pick WHERE pick.post_id = p_post)
  )) = 0 THEN
    PERFORM private.hold_post(p_post, 'picks_gone');
    RETURN 'held';
  END IF;

  IF v_post.audience IN ('list', 'picked') THEN
    PERFORM private.take_audience_snapshot(p_post);
  END IF;

  PERFORM pg_catalog.set_config('now.go_live', p_post::text, true);
  UPDATE app.posts
  SET status = 'live',
      held_reason = NULL,
      published_on = private.lagos_date(),
      day_rank = pg_catalog.floor(pg_catalog.random() * 2147483647)::integer
  WHERE id = p_post
  RETURNING * INTO v_post;
  PERFORM pg_catalog.set_config('now.go_live', '', true);

  PERFORM private.activate_post_rating(p_post);

  IF v_post.audience IN ('public', 'friends') THEN
    INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
    SELECT follower, v_post.id, v_post.author_id, v_post.published_on, v_post.day_rank
    FROM private.followers_of(v_post.author_id) AS follower
    WHERE follower <> v_post.author_id
      AND NOT private.is_blocked(v_post.author_id, follower)
      AND (v_post.audience = 'public' OR private.is_friend(v_post.author_id, follower))
      AND private.place_visible(v_post.place_id, follower)
    ON CONFLICT (member_id, post_id) DO NOTHING;
  ELSIF v_post.audience IN ('list', 'picked') THEN
    -- DB-41: a list or picked post reaches the people in its snapshot (DB-26), each checked by
    -- the visibility rule itself, so a row is written only for someone who can see the post.
    INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
    SELECT audience.member_id, v_post.id, v_post.author_id, v_post.published_on, v_post.day_rank
    FROM app.post_audience AS audience
    WHERE audience.post_id = v_post.id
      AND audience.member_id <> v_post.author_id
      AND private.can_view(audience.member_id, v_post.id)
    ON CONFLICT (member_id, post_id) DO NOTHING;
  END IF;

  PERFORM private.log_event('post_published', pg_catalog.jsonb_build_object(
    'audience', v_post.audience, 'after_hold', v_was_held
  ), v_post.author_id);
  RETURN 'live';
END;
$function$;

-- The daily clean-up (DB-15 and the tasks after it, as DB-07's fix left it), with the inbox trim.
CREATE OR REPLACE FUNCTION private.cleanup()
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_result jsonb := '{}'::jsonb;
  v_failed text[] := '{}';
  v_count integer;
BEGIN
  BEGIN
    DELETE FROM auth.users AS login
    WHERE login.id IN (
      SELECT candidate.id
      FROM auth.users AS candidate
      WHERE GREATEST(candidate.created_at, COALESCE(candidate.last_sign_in_at, candidate.created_at))
              < pg_catalog.now() - interval '7 days'
        AND COALESCE(candidate.phone, '') <> ''
        AND NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = candidate.id)
        AND NOT EXISTS (SELECT 1 FROM auth.mfa_factors AS factor WHERE factor.user_id = candidate.id)
        AND NOT EXISTS (SELECT 1 FROM app.staff AS staff WHERE staff.login_id = candidate.id)
      FOR UPDATE OF candidate SKIP LOCKED
    )
      AND NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = login.id)
      AND NOT EXISTS (SELECT 1 FROM app.staff AS staff WHERE staff.login_id = login.id);
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('logins_without_profile', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: logins step failed with %', SQLSTATE;
    v_failed := v_failed || 'logins_without_profile';
  END;

  BEGIN
    -- Unused invites a day past expiry (revoked ones included): nobody can use them any more.
    DELETE FROM app.invites AS invite
    WHERE invite.used_by IS NULL AND invite.used_at IS NULL
      AND invite.expires_at < pg_catalog.now() - interval '1 day';
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('expired_invites', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: invites step failed with %', SQLSTATE;
    v_failed := v_failed || 'expired_invites';
  END;

  BEGIN
    DELETE FROM app.age_refusals AS refusal WHERE refusal.refused_until < pg_catalog.now();
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('age_refusals', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: age refusals step failed with %', SQLSTATE;
    v_failed := v_failed || 'age_refusals';
  END;

  BEGIN
    v_result := v_result || pg_catalog.jsonb_build_object('rate_buckets', private.purge_rate_buckets());
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: rate buckets step failed with %', SQLSTATE;
    v_failed := v_failed || 'rate_buckets';
  END;

  BEGIN
    v_result := v_result || pg_catalog.jsonb_build_object('unattached_photos', private.expire_unattached_photos());
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: photos step failed with %', SQLSTATE;
    v_failed := v_failed || 'unattached_photos';
  END;

  BEGIN
    -- DB-44: notifications past their 90 days (proposed, Tolu to confirm).
    DELETE FROM app.notifications AS note WHERE note.created_at < pg_catalog.now() - interval '90 days';
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('old_notifications', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: notifications step failed with %', SQLSTATE;
    v_failed := v_failed || 'old_notifications';
  END;

  BEGIN
    -- DB-44: founder alerts 30 days after they were sent or held back.
    DELETE FROM app.founder_alerts AS alert
    WHERE alert.sent_at < pg_catalog.now() - interval '30 days'
       OR (NOT alert.queued AND alert.created_at < pg_catalog.now() - interval '30 days');
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('old_founder_alerts', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: founder alerts step failed with %', SQLSTATE;
    v_failed := v_failed || 'old_founder_alerts';
  END;

  BEGIN
    -- DB-36: rejected places lose their name, pin and adder (decision 0011 point 10).
    v_result := v_result || pg_catalog.jsonb_build_object('rejected_places', private.erase_rejected_places());
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: rejected places step failed with %', SQLSTATE;
    v_failed := v_failed || 'rejected_places';
  END;

  BEGIN
    -- DB-46: analytics events past 13 months (analytics plan §1); the weekly reports stay.
    DELETE FROM analytics.events AS event WHERE event.on_date < private.lagos_date() - interval '13 months';
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('old_events', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: analytics step failed with %', SQLSTATE;
    v_failed := v_failed || 'old_events';
  END;

  BEGIN
    -- DB-48: merges undone or past their 90-day undo window keep no member data.
    UPDATE app.place_merges AS merge
    SET saves = '{}', saves_dropped = '[]', been_here = '{}', been_here_dropped = '[]', purged_at = pg_catalog.now()
    WHERE merge.purged_at IS NULL
      AND (merge.undone_at IS NOT NULL OR merge.merged_at < pg_catalog.now() - interval '90 days');
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('merges_purged', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: merges step failed with %', SQLSTATE;
    v_failed := v_failed || 'merges_purged';
  END;

  BEGIN
    -- DB-13: emails 30 days after they were made, and address requests a week after they ended.
    DELETE FROM app.email_jobs AS job WHERE job.created_at < pg_catalog.now() - interval '30 days';
    DELETE FROM app.recovery_email_requests AS request
    WHERE COALESCE(request.used_at, request.expires_at) < pg_catalog.now() - interval '7 days';
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('old_email_requests', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: email step failed with %', SQLSTATE;
    v_failed := v_failed || 'old_email_requests';
  END;

  BEGIN
    -- DB-59: sign-in email checks a day after they were made.
    DELETE FROM app.sign_in_email_checks AS check_row WHERE check_row.created_at < pg_catalog.now() - interval '1 day';
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('old_sign_in_checks', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: sign-in checks step failed with %', SQLSTATE;
    v_failed := v_failed || 'old_sign_in_checks';
  END;

  BEGIN
    -- DB-41: each inbox keeps its newest 300 rows (AD-25); older posts come from the slower
    -- direct query in get_following_feed.
    DELETE FROM app.feed_items AS item
    USING (
      SELECT ranked.member_id, ranked.post_id
      FROM (
        SELECT inbox.member_id, inbox.post_id,
               pg_catalog.row_number() OVER (
                 PARTITION BY inbox.member_id
                 ORDER BY inbox.published_on DESC, inbox.day_rank DESC, inbox.post_id DESC
               ) AS n
        FROM app.feed_items AS inbox
        -- Only inboxes over 300 are ranked at all (review L3).
        WHERE inbox.member_id IN (
          SELECT full_inbox.member_id FROM app.feed_items AS full_inbox
          GROUP BY full_inbox.member_id HAVING pg_catalog.count(*) > 300
        )
      ) AS ranked
      WHERE ranked.n > 300
    ) AS old
    WHERE item.member_id = old.member_id AND item.post_id = old.post_id;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('inbox_trimmed', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: inbox step failed with %', SQLSTATE;
    v_failed := v_failed || 'inbox_trimmed';
  END;

  RETURN v_result || pg_catalog.jsonb_build_object('failed', pg_catalog.to_jsonb(v_failed));
END;
$function$;

REVOKE ALL ON FUNCTION
  private.sign_photo_url(uuid, uuid, text),
  private.seed_inbox(uuid, uuid),
  private.drop_from_inbox(uuid, uuid),
  private.feed_item(uuid, uuid),
  private.publish_post(uuid),
  private.cleanup(),
  api.get_following_feed(text),
  api.get_near_feed(double precision, double precision, text)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION api.get_following_feed(text) TO authenticated;
GRANT EXECUTE ON FUNCTION api.get_near_feed(double precision, double precision, text) TO anon, authenticated;

COMMIT;
