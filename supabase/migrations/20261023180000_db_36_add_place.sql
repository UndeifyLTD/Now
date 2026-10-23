-- DB-36: adding a place (system architecture F-18; decision 0011; FR-PLC-07, FR-PLC-11,
-- NFR-SAFE-02, NFR-PRIV-02, T-10). A member-added place is pending: only its adder and the adder's
-- friends can see it (private.place_visible) until the team checks it, so a home pinned by mistake
-- never reaches the public map. Before one is made, the member is shown the places they can
-- already see with a similar name within 100 m, and the server repeats that check, so no app bug
-- or script can skip it. Only the confirmed pin is stored, as the place's location, never as where
-- the member was and without a time. Within 30 days of the team rejecting a place, its name, pin and
-- adder are erased and only its IDs stay (decision 0011 point 10). Drafted by Claude for Tolu,
-- 2026-10-23.
BEGIN;

-- 10 new places a day (proposed, Tolu to confirm): each one is work for the team (open question
-- O1). Lookups: 120 an hour, for typing in the add-place screen.
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('add_place', 10, 86400)
ON CONFLICT (action) DO NOTHING;
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('find_same_place', 120, 3600)
ON CONFLICT (action) DO NOTHING;

-- When the team rejected the place, for the 30-day erasure. Set by the trigger below, whoever
-- rejects it (DB-68), and cleared if it is ever reopened. The same trigger drops the link to who
-- added a place once it stops being pending for anything but a rejection (approved, closed or
-- merged): the link exists only while the team is checking it (decision 0011 point 6C). A
-- rejected place keeps it until the erasure, so the team can see who keeps pinning homes. DB-68
-- tells the adder about an approval before making it.
ALTER TABLE app.places ADD COLUMN rejected_at timestamptz;
UPDATE app.places SET rejected_at = updated_at WHERE status = 'rejected';
ALTER TABLE app.places ADD CONSTRAINT places_rejected_at CHECK ((status = 'rejected') = (rejected_at IS NOT NULL));
CREATE INDEX places_rejected_idx ON app.places (rejected_at) WHERE status = 'rejected';

CREATE FUNCTION private.places_rejected_at()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF NEW.status = 'rejected' AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'rejected') THEN
    NEW.rejected_at := pg_catalog.now();
  ELSIF NEW.status <> 'rejected' THEN
    NEW.rejected_at := NULL;
  ELSE
    NEW.rejected_at := OLD.rejected_at;
  END IF;
  IF NEW.status NOT IN ('pending', 'rejected') THEN
    NEW.added_by := NULL;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER places_rejected_at
BEFORE INSERT OR UPDATE OF status, rejected_at, added_by ON app.places
FOR EACH ROW EXECUTE FUNCTION private.places_rejected_at();

-- Places with a similar name within p_metres of the point that the member can already see: live
-- and closed places, and pending ones only if they added them or a friend did (decision 0011 point
-- 7). Never merged or rejected ones, nor those in p_exclude (left out before the cap, so a sixth
-- similar place is still shown once the first five are excluded; DB-36 review M2). Nearest first,
-- at most 5. Similar means the names share enough three-letter pieces (pg_trgm word similarity
-- 0.4 or more), or one contains the other.
CREATE FUNCTION private.same_place_candidates(
  p_member uuid,
  p_name text,
  p_point extensions.geometry,
  p_metres double precision,
  p_exclude uuid[] DEFAULT '{}'
)
RETURNS TABLE (id uuid, public_id text, name text, category_id text, status text, metres double precision)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT place.id, place.public_id, place.name, place.category_id, place.status,
         extensions.ST_Distance(place.geom::extensions.geography, p_point::extensions.geography) AS metres
  FROM app.places AS place
  WHERE place.status IN ('live', 'closed', 'pending')
    -- A box in degrees first, so the pin index is used, then the true distance in metres.
    AND extensions.ST_DWithin(
      place.geom, p_point,
      p_metres / 111320.0 / GREATEST(pg_catalog.cos(pg_catalog.radians(extensions.ST_Y(p_point))), 0.05)
    )
    AND extensions.ST_DWithin(place.geom::extensions.geography, p_point::extensions.geography, p_metres)
    AND (
      extensions.word_similarity(pg_catalog.lower(p_name), pg_catalog.lower(place.name)) >= 0.4
      OR extensions.word_similarity(pg_catalog.lower(place.name), pg_catalog.lower(p_name)) >= 0.4
      OR pg_catalog.strpos(pg_catalog.lower(place.name), pg_catalog.lower(p_name)) > 0
      OR pg_catalog.strpos(pg_catalog.lower(p_name), pg_catalog.lower(place.name)) > 0
    )
    AND (place.status <> 'pending' OR private.place_visible(place.id, p_member))
    AND place.id <> ALL (COALESCE(p_exclude, '{}'))
  ORDER BY metres, place.id
  LIMIT 5;
$function$;

-- A trimmed name of 1 to 120 characters with nothing that could fake a label, or null.
CREATE FUNCTION private.clean_place_name(p_name text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT CASE
    WHEN trimmed IS NOT NULL AND pg_catalog.length(trimmed) BETWEEN 1 AND 120 AND private.is_clean_text(trimmed, false)
    THEN trimmed
  END
  FROM (
    SELECT CASE WHEN pg_catalog.length(p_name) <= 500
      THEN pg_catalog.regexp_replace(pg_catalog.btrim(p_name), '\s+', ' ', 'g')
    END AS trimmed
  ) AS cleaned;
$function$;

-- A pin on Earth, as a point, or null.
CREATE FUNCTION private.pin_point(p_lat double precision, p_lng double precision)
RETURNS extensions.geometry
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT CASE
    WHEN p_lat BETWEEN -90 AND 90 AND p_lng BETWEEN -180 AND 180
    THEN extensions.ST_SetSRID(extensions.ST_MakePoint(p_lng, p_lat), 4326)
  END;
$function$;

-- "Is this the same place?" (FR-PLC-11) while the member types a new place's name at the pin.
-- {"places": [{id, public_id, name, category, pending, metres}]}: metres rounded to 10, pending true
-- for a place the team hasn't checked (theirs or a friend's; never who added it). A name that
-- isn't a clean one or a pin that isn't on Earth is a bad request.
CREATE FUNCTION api.find_same_place(p_name text, p_lat double precision, p_lng double precision)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_name text := private.clean_place_name(p_name);
  v_point extensions.geometry := private.pin_point(p_lat, p_lng);
BEGIN
  IF v_name IS NULL OR v_point IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  PERFORM private.check_rate(v_member::text, 'find_same_place');
  RETURN pg_catalog.jsonb_build_object('places', COALESCE((
    SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
      'id', candidate.id, 'public_id', candidate.public_id, 'name', candidate.name,
      'category', candidate.category_id, 'pending', candidate.status = 'pending',
      'metres', (pg_catalog.round(candidate.metres / 10) * 10)::integer
    ) ORDER BY candidate.metres, candidate.id)
    FROM private.same_place_candidates(v_member, v_name, v_point, 100) AS candidate
  ), '[]'::jsonb));
END;
$function$;

-- Adds a missing place (FR-PLC-07): pending, visible only to the member and their friends until
-- the team checks it. p_lat and p_lng are the pin the member confirmed (NFR-PRIV-02 use C); no time
-- or reading of theirs is kept. p_not_same lists the places the member said were not this one: if
-- a similar place within 100 m that they can see isn't on it, nothing is made and those places come
-- back, as from find_same_place, so the member is always asked (FR-PLC-11). The same member adding
-- the same name within 50 m in the last hour gets that place back (a retry from the phone).
-- {"status": "added", "place": {id, public_id, name, category, pending: true}}, or check_same with
-- places, name_invalid, too_many_pending (20 waiting, proposed), too_many_rejected (3 of theirs
-- rejected in 30 days, proposed; DB-36 review M3), posting_paused (with posting_paused_until, a
-- date) or read_only. An unknown category or a pin not on Earth is a bad request. Each call counts
-- as a lookup; only a place actually made counts against the 10 a day (review L1).
CREATE FUNCTION api.add_place(
  p_name text,
  p_category text,
  p_lat double precision,
  p_lng double precision,
  p_not_same uuid[] DEFAULT '{}'
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_name text := private.clean_place_name(p_name);
  v_point extensions.geometry := private.pin_point(p_lat, p_lng);
  v_paused_until timestamptz;
  v_candidates jsonb;
  v_place app.places%ROWTYPE;
BEGIN
  IF v_point IS NULL OR p_category IS NULL
    OR NOT EXISTS (SELECT 1 FROM app.categories AS category WHERE category.id = p_category)
    OR p_not_same IS NULL OR pg_catalog.cardinality(p_not_same) > 20 OR pg_catalog.array_position(p_not_same, NULL) IS NOT NULL
  THEN
    PERFORM private.bad_request();
  END IF;
  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  IF v_name IS NULL THEN
    RETURN pg_catalog.jsonb_build_object('status', 'name_invalid');
  END IF;
  -- One add at a time per member, so two taps can't both pass the checks below.
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('add_place:' || v_member::text, 0));

  -- A retry of the same add.
  SELECT * INTO v_place
  FROM app.places AS place
  WHERE place.added_by = v_member AND place.status = 'pending'
    AND pg_catalog.lower(place.name) = pg_catalog.lower(v_name)
    AND place.created_at > pg_catalog.now() - interval '1 hour'
    AND extensions.ST_DWithin(place.geom::extensions.geography, v_point::extensions.geography, 50)
  ORDER BY place.created_at DESC
  LIMIT 1;
  IF v_place.id IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('status', 'added', 'place', pg_catalog.jsonb_build_object(
      'id', v_place.id, 'public_id', v_place.public_id, 'name', v_place.name, 'category', v_place.category_id, 'pending', true
    ));
  END IF;

  PERFORM private.check_rate(v_member::text, 'find_same_place');
  SELECT details.posting_paused_until INTO v_paused_until
  FROM app.member_private AS details WHERE details.member_id = v_member;
  IF v_paused_until > pg_catalog.now() THEN
    RETURN pg_catalog.jsonb_build_object(
      'status', 'posting_paused', 'posting_paused_until', private.lagos_date(v_paused_until)
    );
  END IF;
  IF (SELECT pg_catalog.count(*) FROM app.places AS place WHERE place.added_by = v_member AND place.status = 'pending') >= 20 THEN
    RETURN pg_catalog.jsonb_build_object('status', 'too_many_pending');
  END IF;
  IF (
    SELECT pg_catalog.count(*) FROM app.places AS place
    WHERE place.added_by = v_member AND place.status = 'rejected' AND place.rejected_at > pg_catalog.now() - interval '30 days'
  ) >= 3 THEN
    RETURN pg_catalog.jsonb_build_object('status', 'too_many_rejected');
  END IF;

  SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object(
           'id', candidate.id, 'public_id', candidate.public_id, 'name', candidate.name,
           'category', candidate.category_id, 'pending', candidate.status = 'pending',
           'metres', (pg_catalog.round(candidate.metres / 10) * 10)::integer
         ) ORDER BY candidate.metres, candidate.id)
  INTO v_candidates
  FROM private.same_place_candidates(v_member, v_name, v_point, 100, p_not_same) AS candidate;
  IF v_candidates IS NOT NULL THEN
    RETURN pg_catalog.jsonb_build_object('status', 'check_same', 'places', v_candidates);
  END IF;

  PERFORM private.check_rate(v_member::text, 'add_place');

  INSERT INTO app.places (name, category_id, geom, area_id, source, status, added_by)
  VALUES (
    v_name, p_category, v_point,
    (SELECT area.id FROM app.areas AS area WHERE extensions.ST_Contains(area.polygon, v_point)
     ORDER BY extensions.ST_Area(area.polygon), area.id LIMIT 1),
    'member', 'pending', v_member
  )
  RETURNING * INTO v_place;
  RETURN pg_catalog.jsonb_build_object('status', 'added', 'place', pg_catalog.jsonb_build_object(
    'id', v_place.id, 'public_id', v_place.public_id, 'name', v_place.name, 'category', v_place.category_id, 'pending', true
  ));
END;
$function$;

-- For the daily clean-up: places rejected 29 days ago or more lose their name, pin, area and the
-- link to who added it, so no list of homes pinned by mistake builds up (decision 0011 point 10).
-- The IDs stay, so the revocation log and old links still resolve to "not found". Returns how many.
CREATE FUNCTION private.erase_rejected_places()
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_count integer;
BEGIN
  UPDATE app.places AS place
  SET name = NULL, geom = NULL, area_id = NULL, added_by = NULL, updated_at = pg_catalog.now()
  WHERE place.status = 'rejected'
    AND place.rejected_at <= pg_catalog.now() - interval '29 days'
    AND (place.name IS NOT NULL OR place.geom IS NOT NULL OR place.added_by IS NOT NULL OR place.area_id IS NOT NULL);
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$function$;

-- DB-57's health facts (as DB-44 left them), with the place checks added (BE-11).
CREATE OR REPLACE FUNCTION private.health_facts()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.jsonb_build_object(
    'posts_overdue', (
      SELECT pg_catalog.count(*) FROM app.posts AS post
      WHERE post.status = 'scheduled' AND post.publish_at < pg_catalog.now() - interval '5 minutes'
    ),
    'oldest_overdue_minutes', (
      SELECT pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now() - pg_catalog.min(post.publish_at)) / 60)::integer
      FROM app.posts AS post WHERE post.status = 'scheduled' AND post.publish_at < pg_catalog.now()
    ),
    'posts_publish_failed', (SELECT pg_catalog.count(*) FROM app.posts AS post WHERE post.held_reason = 'publish_failed'),
    'cron_failures_last_hour', (
      SELECT pg_catalog.count(*) FROM cron.job_run_details AS run
      WHERE run.status = 'failed' AND run.start_time > pg_catalog.now() - interval '1 hour'
    ),
    'minutes_since_publish_job', (
      SELECT pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now() - pg_catalog.max(run.end_time)) / 60)::integer
      FROM cron.job_run_details AS run
      JOIN cron.job AS job ON job.jobid = run.jobid
      WHERE job.jobname = 'publish_due_posts' AND run.status = 'succeeded'
    ),
    'minutes_since_stats_refresh', (
      SELECT pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now() - pg_catalog.max(run.end_time)) / 60)::integer
      FROM cron.job_run_details AS run
      JOIN cron.job AS job ON job.jobid = run.jobid
      WHERE job.jobname = 'refresh_place_stats' AND run.status = 'succeeded'
    ),
    -- DB-44: the push and founder-alert queues (§4.8: alert when the oldest message is over 10
    -- minutes old or one has been read over 5 times).
    'queue_oldest_minutes', (
      SELECT pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now() - pg_catalog.min(message.enqueued_at)) / 60)::integer
      FROM (
        SELECT queued.enqueued_at FROM pgmq.q_push AS queued
        UNION ALL SELECT queued.enqueued_at FROM pgmq.q_founder_alerts AS queued
      ) AS message
    ),
    'queue_messages_read_over_5', (
      SELECT pg_catalog.count(*)
      FROM (
        SELECT queued.read_ct FROM pgmq.q_push AS queued
        UNION ALL SELECT queued.read_ct FROM pgmq.q_founder_alerts AS queued
      ) AS message
      WHERE message.read_ct > 5
    ),
    'pushes_given_up_last_day', (
      SELECT pg_catalog.count(*) FROM pgmq.a_push AS archived WHERE archived.archived_at > pg_catalog.now() - interval '1 day'
    ),
    'founder_alerts_unsent', (
      SELECT pg_catalog.count(*) FROM app.founder_alerts AS alert
      WHERE alert.queued AND alert.sent_at IS NULL AND alert.created_at < pg_catalog.now() - interval '5 minutes'
    ),
    'founder_alerts_held_back_last_day', (
      SELECT pg_catalog.count(*) FROM app.founder_alerts AS alert
      WHERE NOT alert.queued AND alert.created_at > pg_catalog.now() - interval '1 day'
    ),
    -- DB-36: a rejected place still holding a name, pin, area or adder 30 days on means the
    -- erasure is failing (decision 0011 point 10; review M1); waiting places show a backlog (M3).
    'rejected_places_overdue', (
      SELECT pg_catalog.count(*) FROM app.places AS place
      WHERE place.status = 'rejected' AND place.rejected_at < pg_catalog.now() - interval '30 days'
        AND (place.name IS NOT NULL OR place.geom IS NOT NULL OR place.area_id IS NOT NULL OR place.added_by IS NOT NULL)
    ),
    'places_pending', (SELECT pg_catalog.count(*) FROM app.places AS place WHERE place.status = 'pending'),
    'oldest_pending_place_days', (
      SELECT pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now() - pg_catalog.min(place.created_at)) / 86400)::integer
      FROM app.places AS place WHERE place.status = 'pending'
    ),
    'accounts_overdue_for_purge', NULL::integer,
    'database_bytes', pg_catalog.pg_database_size(pg_catalog.current_database())
  );
$function$;

-- The daily clean-up (DB-15, DB-44), with the erasure added at the end.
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
      FOR UPDATE OF candidate SKIP LOCKED
    )
      AND NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = login.id);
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

  RETURN v_result || pg_catalog.jsonb_build_object('failed', pg_catalog.to_jsonb(v_failed));
END;
$function$;

REVOKE ALL ON FUNCTION
  private.places_rejected_at(),
  private.same_place_candidates(uuid, text, extensions.geometry, double precision, uuid[]),
  private.clean_place_name(text),
  private.pin_point(double precision, double precision),
  api.find_same_place(text, double precision, double precision),
  api.add_place(text, text, double precision, double precision, uuid[]),
  private.erase_rejected_places()
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
  api.find_same_place(text, double precision, double precision),
  api.add_place(text, text, double precision, double precision, uuid[])
TO authenticated;

COMMIT;
