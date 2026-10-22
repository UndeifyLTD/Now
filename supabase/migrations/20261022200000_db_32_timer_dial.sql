-- FR-POST-19 amended (Tolu, 2026-10-22; Isaac's agreement reported by Tolu): the member sets the
-- post timer on a dial, in minutes, from 5 minutes to 24 hours, used exactly; the untouched
-- default (about 1 hour), "tonight" and "tomorrow morning" keep the random extra, because those
-- are the delays a watcher could guess. "Tomorrow morning" chosen between 00:00 and 05:00 means
-- 08:00 the same day. create_post takes p_delay_minutes, a new argument: no app version uses the
-- old signature yet (pre-beta), so it is replaced rather than kept beside a create_post_v2
-- (contracts.md §1 rule 5). The 20-posts-an-hour limit is accepted by Tolu. Drafted by Claude for
-- Tolu, 2026-10-22.
BEGIN;

DROP FUNCTION api.create_post(uuid, uuid, uuid, jsonb, text, text, text[], text, text, uuid, uuid[], text, boolean, date);
DROP FUNCTION private.post_publish_at(text);

-- When a post should go live (F-03 step 6; decision 0010 as amended; FR-POST-19). Only the result
-- is stored, never the choice.
--   now               at once
--   custom            exactly p_delay_minutes from now (5-1440): the member's own, unpredictable
--   default           1 hour
--   tonight           22:00 Lagos time, offered only before 21:00 (null after: "timer_unavailable")
--   tomorrow_morning  08:00 Lagos time the next morning (the same day when chosen before 05:00)
-- The last three get a random 0-30 minutes and go out at the next quarter-hour, so the default is
-- 60-105 minutes.
CREATE FUNCTION private.post_publish_at(p_timer text, p_delay_minutes integer)
RETURNS timestamptz
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_lagos timestamp := pg_catalog.timezone('Africa/Lagos', pg_catalog.now());
  v_base timestamptz;
BEGIN
  CASE p_timer
    WHEN 'now' THEN
      RETURN pg_catalog.now();
    WHEN 'custom' THEN
      IF p_delay_minutes IS NULL OR p_delay_minutes NOT BETWEEN 5 AND 1440 THEN
        PERFORM private.bad_request();
      END IF;
      RETURN pg_catalog.now() + pg_catalog.make_interval(mins => p_delay_minutes);
    WHEN 'default' THEN
      v_base := pg_catalog.now() + interval '1 hour';
    WHEN 'tonight' THEN
      IF v_lagos::time >= time '21:00' THEN
        RETURN NULL;
      END IF;
      v_base := pg_catalog.timezone('Africa/Lagos', v_lagos::date + time '22:00');
    WHEN 'tomorrow_morning' THEN
      v_base := pg_catalog.timezone(
        'Africa/Lagos',
        (CASE WHEN v_lagos::time < time '05:00' THEN v_lagos::date ELSE v_lagos::date + 1 END) + time '08:00'
      );
    ELSE
      PERFORM private.bad_request();
  END CASE;

  v_base := v_base + pg_catalog.random() * interval '30 minutes';
  RETURN pg_catalog.to_timestamp(pg_catalog.ceil(EXTRACT(epoch FROM v_base) / 900) * 900);
END;
$function$;

-- The member's new post (contracts.md §4). Arguments:
--   p_acting_member  the member the app believes is posting (a shared-phone guard, EC-61): it
--                    must be the signed-in member; the author always comes from the token
--   p_client_id      the app's own ID for the post, so a retry never posts twice
--   p_place          a live place, or a pending one the member can see (FR-PLC-07)
--   p_photos         1-5 of {"receipt": ..., "location_result": "matches"|"far_away"|"unknown"}
--   p_verdict        worth_it, mid or no (FR-POST-02); p_price_bucket optional (FR-POST-03)
--   p_tags           vibe and practical tags (FR-POST-04)
--   p_text           optional, up to 500 characters (FR-POST-05)
--   p_audience       public, friends, list (with p_list, one of the member's lists), picked
--                    (with p_picks, 1-100 members: only current friends who aren't blocked are
--                    kept, FR-AUD-03, in app.post_picks until publish; E19) or only_me
--   p_timer          when it shows (FR-POST-07, FR-POST-19 as amended 2026-10-22): default (about
--                    1 hour), custom (p_delay_minutes, 5-1440, used exactly), tonight,
--                    tomorrow_morning or now; p_post_now true is the same as now
--   p_visited_month  a past visit: the first day of this month or one of the 3 before (FR-POST-15)
-- Returns {"status": "scheduled" or "held", "post", "rating": {"reused", "verdict",
-- "price_bucket", "rated_on"}}; a retry with the same client ID returns the first post's ID with
-- "duplicate": true and "held" if it was held, otherwise "scheduled", so a retry never shows a
-- staff decision (hidden or removed). Other answers: wrong_member, read_only, posting_paused (with
-- posting_paused_until, a date), place_closed, text_invalid, timer_unavailable, and picks_empty
-- when none of the people picked is still a friend. A place or list
-- the member can't use is "not found"; anything malformed, or a receipt that fails, is "bad
-- request". Never returns a time (NFR-PRIV-11).
CREATE FUNCTION api.create_post(
  p_acting_member uuid,
  p_client_id uuid,
  p_place uuid,
  p_photos jsonb,
  p_verdict text,
  p_price_bucket text,
  p_tags text[],
  p_text text,
  p_audience text,
  p_list uuid,
  p_picks uuid[],
  p_timer text,
  p_delay_minutes integer,
  p_post_now boolean,
  p_visited_month date
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid;
  v_existing app.posts%ROWTYPE;
  v_paused_until timestamptz;
  v_place_status text;
  v_text text := NULLIF(pg_catalog.btrim(p_text), '');
  v_tags text[];
  v_publish_at timestamptz;
  v_status text;
  v_post uuid;
  v_photo jsonb;
  v_photo_id uuid;
  v_position smallint := 0;
  v_rating jsonb;
  v_month_start date := pg_catalog.date_trunc('month', private.lagos_date()::timestamp)::date;
  v_picks uuid[];
BEGIN
  v_member := private.require_member();

  -- EC-61: the app's queue belongs to another member on this phone. The app keeps the post.
  IF p_acting_member IS DISTINCT FROM v_member THEN
    RETURN pg_catalog.jsonb_build_object('status', 'wrong_member');
  END IF;

  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;

  PERFORM private.check_rate(v_member::text, 'create_post');

  -- Malformed input: the app never sends these, so they are errors, not answers.
  IF p_client_id IS NULL OR p_place IS NULL
    -- The array checks only run on an array, whatever order the planner picks. (In brackets, so
    -- PL/pgSQL doesn't take the CASE's THEN for the IF's.)
    OR (CASE WHEN pg_catalog.jsonb_typeof(p_photos) IS DISTINCT FROM 'array' THEN true
       ELSE pg_catalog.jsonb_array_length(p_photos) NOT BETWEEN 1 AND 5
         OR EXISTS (
           SELECT 1 FROM pg_catalog.jsonb_array_elements(p_photos) AS photo(value)
           WHERE pg_catalog.jsonb_typeof(photo.value) <> 'object'
             OR pg_catalog.jsonb_typeof(photo.value -> 'receipt') IS DISTINCT FROM 'string'
             OR (photo.value ->> 'location_result') IS NULL
             OR (photo.value ->> 'location_result') NOT IN ('matches', 'far_away', 'unknown')
         )
       END)
    OR p_verdict IS NULL OR p_verdict NOT IN ('worth_it', 'mid', 'no')
    OR (p_price_bucket IS NOT NULL AND p_price_bucket NOT IN ('under_10k', '10k_20k', '20k_35k', '35k_plus'))
    OR pg_catalog.cardinality(COALESCE(p_tags, '{}')) > 8
    OR pg_catalog.array_position(COALESCE(p_tags, '{}'), NULL) IS NOT NULL
    OR NOT COALESCE(p_tags, '{}') <@ ARRAY['chill', 'turn_up', 'date_spot', 'amapiano', 'dress_code', 'parking', 'noise', 'group_size']
    OR p_audience IS NULL OR p_audience NOT IN ('public', 'friends', 'list', 'picked', 'only_me')
    OR (p_audience = 'list') <> (p_list IS NOT NULL)
    OR (p_audience = 'picked') <> (p_picks IS NOT NULL)
    OR pg_catalog.cardinality(COALESCE(p_picks, '{}')) > 100
    OR (p_picks IS NOT NULL AND pg_catalog.cardinality(p_picks) = 0)
    OR pg_catalog.array_position(COALESCE(p_picks, '{}'), NULL) IS NOT NULL
    OR (p_post_now IS NOT TRUE AND p_timer IS NULL)
    OR (p_timer = 'custom' AND p_delay_minutes IS NULL)
    OR (p_delay_minutes IS NOT NULL AND (p_timer IS DISTINCT FROM 'custom' OR p_post_now IS TRUE))
    OR p_delay_minutes NOT BETWEEN 5 AND 1440
    OR (p_visited_month IS NOT NULL AND (
      EXTRACT(day FROM p_visited_month) <> 1
      OR p_visited_month > v_month_start
      OR p_visited_month < (v_month_start - interval '3 months')::date
    ))
  THEN
    PERFORM private.bad_request();
  END IF;

  -- A retry of a post already made answers as the first call did, without claiming anything.
  SELECT * INTO v_existing FROM app.posts WHERE author_id = v_member AND client_id = p_client_id;
  IF FOUND THEN
    RETURN pg_catalog.jsonb_build_object(
      'status', CASE WHEN v_existing.status = 'held' THEN 'held' ELSE 'scheduled' END, 'post', v_existing.id, 'duplicate', true
    );
  END IF;

  SELECT details.posting_paused_until INTO v_paused_until
  FROM app.member_private AS details WHERE details.member_id = v_member;
  IF v_paused_until > pg_catalog.now() THEN
    RETURN pg_catalog.jsonb_build_object(
      'status', 'posting_paused', 'posting_paused_until', private.lagos_date(v_paused_until)
    );
  END IF;

  -- A place the member can see; a closed one keeps its history but takes no new posts.
  SELECT place.status INTO v_place_status FROM app.places AS place WHERE place.id = p_place FOR SHARE;
  IF v_place_status IS NULL OR v_place_status NOT IN ('live', 'pending', 'closed')
    OR NOT private.place_visible(p_place, v_member)
  THEN
    PERFORM private.not_found();
  END IF;
  IF v_place_status = 'closed' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'place_closed');
  END IF;

  IF v_text IS NOT NULL AND (pg_catalog.length(v_text) > 500 OR NOT private.is_clean_text(v_text, true)) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'text_invalid');
  END IF;

  IF p_audience = 'list' AND NOT EXISTS (
    SELECT 1 FROM app.audience_lists AS list WHERE list.id = p_list AND list.owner_id = v_member
  ) THEN
    PERFORM private.not_found();
  END IF;

  IF p_audience = 'picked' THEN
    v_picks := private.friends_among(v_member, p_picks);
    IF pg_catalog.cardinality(v_picks) = 0 THEN
      RETURN pg_catalog.jsonb_build_object('status', 'picks_empty');
    END IF;
  END IF;

  v_publish_at := private.post_publish_at(CASE WHEN p_post_now THEN 'now' ELSE p_timer END, p_delay_minutes);
  IF v_publish_at IS NULL THEN
    RETURN pg_catalog.jsonb_build_object('status', 'timer_unavailable');
  END IF;

  SELECT COALESCE(pg_catalog.array_agg(DISTINCT tag ORDER BY tag), '{}') INTO v_tags
  FROM pg_catalog.unnest(COALESCE(p_tags, '{}')) AS tag;

  -- Risky words hold the post for review (FR-POST-06): "Your post is being checked."
  v_status := CASE WHEN v_text IS NOT NULL AND private.check_risky_text(v_text) THEN 'held' ELSE 'scheduled' END;

  BEGIN
    INSERT INTO app.posts (client_id, author_id, place_id, text, tags, audience, list_id, status, publish_at, visited_month)
    VALUES (p_client_id, v_member, p_place, v_text, v_tags, p_audience, p_list, v_status, v_publish_at, p_visited_month)
    RETURNING id INTO v_post;
  EXCEPTION
    -- The same retry arrived twice at once: the first one made the post.
    WHEN unique_violation THEN
      SELECT * INTO v_existing FROM app.posts WHERE author_id = v_member AND client_id = p_client_id;
      RETURN pg_catalog.jsonb_build_object(
        'status', CASE WHEN v_existing.status = 'held' THEN 'held' ELSE 'scheduled' END, 'post', v_existing.id, 'duplicate', true
      );
  END;

  IF v_picks IS NOT NULL THEN
    INSERT INTO app.post_picks (post_id, member_id)
    SELECT v_post, pick FROM pg_catalog.unnest(v_picks) AS pick;
  END IF;

  -- Each receipt claims its photo for the member, once; any failure undoes the whole post.
  FOR v_photo IN SELECT photo.value FROM pg_catalog.jsonb_array_elements(p_photos) AS photo(value) LOOP
    v_position := v_position + 1;
    v_photo_id := private.verify_receipt(v_photo ->> 'receipt', v_member);
    INSERT INTO app.post_photos (post_id, photo_id, position, location_result)
    VALUES (v_post, v_photo_id, v_position, v_photo ->> 'location_result');
  END LOOP;

  v_rating := private.take_rating(v_member, p_place, p_verdict, p_price_bucket, 'post', v_post);

  PERFORM private.log_event('post_created', pg_catalog.jsonb_build_object(
    'audience', p_audience,
    'photos', v_position,
    'location_matches', (SELECT pg_catalog.count(*) FROM pg_catalog.jsonb_array_elements(p_photos) AS photo(value) WHERE photo.value ->> 'location_result' = 'matches'),
    'location_far_away', (SELECT pg_catalog.count(*) FROM pg_catalog.jsonb_array_elements(p_photos) AS photo(value) WHERE photo.value ->> 'location_result' = 'far_away'),
    'held', v_status = 'held',
    'rating_reused', (v_rating ->> 'reused')::boolean,
    'past_visit', p_visited_month IS NOT NULL,
    'post_now', p_post_now IS TRUE OR p_timer = 'now',
    'custom_timer', p_post_now IS NOT TRUE AND p_timer = 'custom'
  ));

  RETURN pg_catalog.jsonb_build_object(
    'status', v_status,
    'post', v_post,
    'rating', v_rating - 'rating'
  );
END;
$function$;

REVOKE ALL ON FUNCTION private.post_publish_at(text, integer) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION api.create_post(uuid, uuid, uuid, jsonb, text, text, text[], text, text, uuid, uuid[], text, integer, boolean, date) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION api.create_post(uuid, uuid, uuid, jsonb, text, text, text[], text, text, uuid, uuid[], text, integer, boolean, date) TO authenticated;

COMMIT;
