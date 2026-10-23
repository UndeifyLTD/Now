-- DB-48: merging duplicate places (system architecture §4.14 step 4, EC-37; FR-PLC-01, FR-PLC-19).
-- One procedure for the team's merges (DB-61) and the import's duplicates: posts move to the
-- surviving place; per member, two current ratings become one (the newer, keeping the earlier
-- creation time so the 30-day rule isn't reset), and two saves or "Been here" rows become the
-- newer one; the old place points at the survivor, so old links and share pages still find it;
-- and everything moved or dropped is recorded, so the merge can be undone (FR-PLC-19). Drafted by
-- Claude for Tolu, 2026-10-23.
BEGIN;

-- Each merge, with enough to undo it for 90 days (proposed, Tolu to confirm). Staff-only data
-- (DB-61 shows it). Member IDs appear in the saves and "Been here" lists, which the daily clean-up
-- empties once a merge is undone or 90 days old (purged_at; DB-48 review M3); the account purge
-- (DB-14) must also scrub a deleted member from merges still within their 90 days.
CREATE TABLE app.place_merges (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  from_place uuid NOT NULL REFERENCES app.places (id),
  into_place uuid NOT NULL REFERENCES app.places (id),
  from_status text NOT NULL CHECK (from_status IN ('live', 'pending', 'closed')),
  posts uuid[] NOT NULL DEFAULT '{}',
  ratings uuid[] NOT NULL DEFAULT '{}',
  ratings_superseded uuid[] NOT NULL DEFAULT '{}',
  rating_times jsonb NOT NULL DEFAULT '[]',
  saves uuid[] NOT NULL DEFAULT '{}',
  saves_dropped jsonb NOT NULL DEFAULT '[]',
  been_here uuid[] NOT NULL DEFAULT '{}',
  been_here_dropped jsonb NOT NULL DEFAULT '[]',
  overture_links jsonb NOT NULL DEFAULT '[]',
  earlier_merges uuid[] NOT NULL DEFAULT '{}',
  merged_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  undone_at timestamptz,
  purged_at timestamptz,
  CONSTRAINT place_merges_two_places CHECK (from_place <> into_place)
);
CREATE INDEX place_merges_from_idx ON app.place_merges (from_place);
CREATE INDEX place_merges_into_idx ON app.place_merges (into_place);

ALTER TABLE app.place_merges ENABLE ROW LEVEL SECURITY;
CREATE POLICY place_merges_no_direct_api_access ON app.place_merges
  FOR ALL TO anon, authenticated, service_role USING (false) WITH CHECK (false);
REVOKE ALL ON TABLE app.place_merges FROM PUBLIC, anon, authenticated, service_role;

-- The place an ID now stands for: itself, or the place it was merged into (one hop, since a merge
-- re-points earlier merges at the survivor). Null for an unknown ID. DB-38's reads and share pages
-- resolve old IDs through these before checking what the viewer may see.
CREATE FUNCTION private.resolve_place(p_place uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT COALESCE(place.merged_into, place.id) FROM app.places AS place WHERE place.id = p_place;
$function$;

CREATE FUNCTION private.resolve_public_id(p_public_id text)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT COALESCE(place.merged_into, place.id) FROM app.places AS place WHERE place.public_id = p_public_id;
$function$;

-- A save, "Been here" row or rating being written at a place waits for any merge of that place,
-- then follows it: a save or "Been here" moves to the survivor (the caller's ON CONFLICT then
-- treats it as the member's existing one there); a rating is "not found", so the member tries again
-- at the survivor (DB-48 review H1). The merge and its undo write their own rows directly.
CREATE FUNCTION private.place_not_merged()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_status text;
  v_into uuid;
BEGIN
  IF COALESCE(pg_catalog.current_setting('now.system_change', true), '') = 'on' THEN
    RETURN NEW;
  END IF;
  SELECT place.status, place.merged_into INTO v_status, v_into
  FROM app.places AS place WHERE place.id = NEW.place_id FOR SHARE;
  IF v_status = 'merged' THEN
    IF TG_TABLE_NAME = 'ratings' THEN
      PERFORM private.not_found();
    END IF;
    NEW.place_id := v_into;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER place_not_merged BEFORE INSERT ON app.saves
FOR EACH ROW EXECUTE FUNCTION private.place_not_merged();
CREATE TRIGGER place_not_merged BEFORE INSERT ON app.been_here
FOR EACH ROW EXECUTE FUNCTION private.place_not_merged();
CREATE TRIGGER place_not_merged BEFORE INSERT ON app.ratings
FOR EACH ROW EXECUTE FUNCTION private.place_not_merged();

-- Merges p_from into p_into (contracts §2). p_into must be live or closed: merging into a place the
-- team hasn't checked would hide the posts moved there. p_from may be live, closed or pending (a
-- member's new place that turned out to exist). Two different places that exist are needed, or
-- it's a bad request; a place already merged or rejected is not found. For a pending p_from, its
-- posts become visible to their audiences as the survivor's, as an approval would make them
-- (the poster was told "only your friends until NOW checks the place"). Returns the merge's ID.
CREATE FUNCTION private.merge_places(p_from uuid, p_into uuid)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_from app.places%ROWTYPE;
  v_into app.places%ROWTYPE;
  v_merge app.place_merges%ROWTYPE;
  v_pair record;
  v_keep uuid;
  v_drop uuid;
  v_keep_created timestamptz;
  v_earliest timestamptz;
  v_flag text := COALESCE(pg_catalog.current_setting('now.system_change', true), '');
BEGIN
  IF p_from IS NULL OR p_into IS NULL OR p_from = p_into THEN
    PERFORM private.bad_request();
  END IF;
  -- The rating locks take_rating takes ('rating:member:place'), for every member with a rating
  -- that isn't final at either place, in one sorted order, before the place locks. take_rating
  -- takes its rating lock first and the place's second (through the foreign key), so the same
  -- order here means the two can't deadlock (DB-48 review H2). Anyone rating after this list was
  -- read waits on the place lock, then finds the place merged (place_not_merged).
  PERFORM pg_catalog.pg_advisory_xact_lock(keys.lock_key)
  FROM (
    SELECT DISTINCT pg_catalog.hashtextextended('rating:' || rating.member_id::text || ':' || rating.place_id::text, 0) AS lock_key
    FROM app.ratings AS rating
    WHERE rating.place_id IN (p_from, p_into) AND rating.status IN ('pending', 'active', 'held')
    ORDER BY 1
  ) AS keys;
  -- Both places locked in ID order, so two merges can't deadlock, and posting at either waits.
  PERFORM 1 FROM app.places AS place WHERE place.id IN (p_from, p_into) ORDER BY place.id FOR UPDATE;
  SELECT * INTO v_from FROM app.places AS place WHERE place.id = p_from;
  SELECT * INTO v_into FROM app.places AS place WHERE place.id = p_into;
  IF v_from.id IS NULL OR v_into.id IS NULL
    OR v_from.status NOT IN ('live', 'pending', 'closed') OR v_into.status NOT IN ('live', 'closed')
  THEN
    PERFORM private.not_found();
  END IF;
  -- Nothing the merge moves is a member's own act: no analytics event for it (DB-46).
  PERFORM pg_catalog.set_config('now.system_change', 'on', true);

  INSERT INTO app.place_merges (from_place, into_place, from_status)
  VALUES (p_from, p_into, v_from.status)
  RETURNING * INTO v_merge;

  -- Ratings: a member with a current rating at both keeps one, the other superseded first, since a
  -- member may hold one current rating at a place (DB-33 review M3). The one kept is the one that
  -- counts or will count: a post's over a "Did you go?" one (which never counts), then active over
  -- pending over held, then the newer (DB-48 review M1); it takes the earlier creation time, so the
  -- 30-day rule isn't reset. Each place's best rating per member is compared once (review L2).
  FOR v_pair IN
    SELECT here.member_id, here.id AS from_id, here.created_at AS from_created, here.rank AS from_rank,
           there.id AS into_id, there.created_at AS into_created, there.rank AS into_rank
    FROM (
      SELECT DISTINCT ON (rating.member_id) rating.member_id, rating.id, rating.created_at,
             (rating.source = 'post')::integer * 10 + CASE rating.status WHEN 'active' THEN 3 WHEN 'pending' THEN 2 ELSE 1 END AS rank
      FROM app.ratings AS rating
      WHERE rating.place_id = p_from AND rating.status IN ('pending', 'active', 'held')
      ORDER BY rating.member_id, 4 DESC, rating.created_at DESC, rating.id DESC
    ) AS here
    JOIN (
      SELECT DISTINCT ON (rating.member_id) rating.member_id, rating.id, rating.created_at,
             (rating.source = 'post')::integer * 10 + CASE rating.status WHEN 'active' THEN 3 WHEN 'pending' THEN 2 ELSE 1 END AS rank
      FROM app.ratings AS rating
      WHERE rating.place_id = p_into AND rating.status IN ('pending', 'active', 'held')
      ORDER BY rating.member_id, 4 DESC, rating.created_at DESC, rating.id DESC
    ) AS there ON there.member_id = here.member_id
    ORDER BY here.member_id
  LOOP
    IF (v_pair.from_rank, v_pair.from_created, v_pair.from_id) > (v_pair.into_rank, v_pair.into_created, v_pair.into_id) THEN
      v_keep := v_pair.from_id; v_drop := v_pair.into_id; v_keep_created := v_pair.from_created;
    ELSE
      v_keep := v_pair.into_id; v_drop := v_pair.from_id; v_keep_created := v_pair.into_created;
    END IF;
    v_earliest := LEAST(v_pair.from_created, v_pair.into_created);
    UPDATE app.ratings SET status = 'superseded' WHERE id = v_drop;
    UPDATE app.ratings SET created_at = v_earliest WHERE id = v_keep;
    v_merge.ratings_superseded := v_merge.ratings_superseded || v_drop;
    v_merge.rating_times := v_merge.rating_times || pg_catalog.jsonb_build_array(
      pg_catalog.jsonb_build_object('rating', v_keep, 'created_at', v_keep_created)
    );
  END LOOP;
  WITH moved AS (
    UPDATE app.ratings SET place_id = p_into WHERE place_id = p_from RETURNING id
  )
  SELECT COALESCE(pg_catalog.array_agg(moved.id), '{}') INTO v_merge.ratings FROM moved;

  -- Posts, whatever their state (posts_guard lets a removed or deleted post's place change).
  WITH moved AS (
    UPDATE app.posts SET place_id = p_into WHERE place_id = p_from RETURNING id
  )
  SELECT COALESCE(pg_catalog.array_agg(moved.id), '{}') INTO v_merge.posts FROM moved;

  -- Saves and "Been here": one row per member and place, so the older of two is dropped (kept in
  -- the record), then the rest move.
  WITH dropped AS (
    DELETE FROM app.saves AS save
    USING app.saves AS other
    WHERE other.member_id = save.member_id
      AND ((save.place_id = p_from AND other.place_id = p_into) OR (save.place_id = p_into AND other.place_id = p_from))
      AND (save.created_at < other.created_at OR (save.created_at = other.created_at AND save.place_id = p_from))
    RETURNING save.*
  )
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(dropped)), '[]') INTO v_merge.saves_dropped FROM dropped;
  WITH moved AS (
    UPDATE app.saves SET place_id = p_into WHERE place_id = p_from RETURNING id
  )
  SELECT COALESCE(pg_catalog.array_agg(moved.id), '{}') INTO v_merge.saves FROM moved;

  WITH dropped AS (
    DELETE FROM app.been_here AS been
    USING app.been_here AS other
    WHERE other.member_id = been.member_id
      AND ((been.place_id = p_from AND other.place_id = p_into) OR (been.place_id = p_into AND other.place_id = p_from))
      AND (been.created_at < other.created_at OR (been.created_at = other.created_at AND been.place_id = p_from))
    RETURNING been.*
  )
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.to_jsonb(dropped)), '[]') INTO v_merge.been_here_dropped FROM dropped;
  WITH moved AS (
    UPDATE app.been_here SET place_id = p_into WHERE place_id = p_from RETURNING member_id
  )
  SELECT COALESCE(pg_catalog.array_agg(moved.member_id), '{}') INTO v_merge.been_here FROM moved;

  -- The import's links follow the survivor as the team's match, so a re-import neither brings the
  -- old place back nor rewrites the survivor (contracts §2); open reviews name the survivor.
  WITH moved AS (
    UPDATE app.overture_links AS link SET place_id = p_into, how = 'team_match', updated_at = pg_catalog.now()
    FROM app.overture_links AS before
    WHERE link.overture_id = before.overture_id AND link.place_id = p_from
    RETURNING link.overture_id, before.how
  )
  SELECT COALESCE(pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('overture_id', moved.overture_id, 'how', moved.how)), '[]')
  INTO v_merge.overture_links FROM moved;
  UPDATE app.place_import_reviews
  SET candidate_place_ids = ARRAY(
    SELECT DISTINCT candidate FROM pg_catalog.unnest(pg_catalog.array_replace(candidate_place_ids, p_from, p_into)) AS candidate
  )
  WHERE resolved_at IS NULL AND p_from = ANY (candidate_place_ids);

  -- "Did you go?" notifications about the old place now name the survivor.
  UPDATE app.notifications SET ref = p_into WHERE type = 'did_you_go' AND ref = p_from;

  -- Places merged into p_from before now point straight at the survivor.
  WITH moved AS (
    UPDATE app.places SET merged_into = p_into, updated_at = pg_catalog.now() WHERE merged_into = p_from RETURNING id
  )
  SELECT COALESCE(pg_catalog.array_agg(moved.id), '{}') INTO v_merge.earlier_merges FROM moved;

  -- The old totals go; the survivor gets a row if it had none, so the hourly refresh counts it
  -- (DB-48 review M4). Readers of pins and totals show only live and closed places.
  DELETE FROM app.place_stats WHERE place_id = p_from;
  INSERT INTO app.place_stats (place_id) VALUES (p_into) ON CONFLICT (place_id) DO NOTHING;
  UPDATE app.places SET status = 'merged', merged_into = p_into, updated_at = pg_catalog.now() WHERE id = p_from;

  UPDATE app.place_merges SET
    posts = v_merge.posts, ratings = v_merge.ratings, ratings_superseded = v_merge.ratings_superseded,
    rating_times = v_merge.rating_times, saves = v_merge.saves, saves_dropped = v_merge.saves_dropped,
    been_here = v_merge.been_here, been_here_dropped = v_merge.been_here_dropped,
    overture_links = v_merge.overture_links, earlier_merges = v_merge.earlier_merges
  WHERE id = v_merge.id;
  PERFORM pg_catalog.set_config('now.system_change', v_flag, true);
  RETURN v_merge.id;
END;
$function$;

-- Undoes a merge (FR-PLC-19), as far as it can: the posts, ratings, saves, "Been here" rows,
-- import links and earlier merges it moved go back to the old place, still where the merge left
-- them; dropped saves and "Been here" rows come back unless the member made a new one there since;
-- rating creation times are restored; the old place gets its status back (a formerly pending place
-- comes back pending with nobody linked as its adder, since that link ended with the merge, so
-- only the team sees it until they decide again). A superseded rating stays superseded, because a
-- superseded rating is final (DB-33): that member keeps their one current rating at the survivor.
-- A dropped save or "Been here" row comes back only if the member still has the one the merge kept
-- (so nothing they removed since returns), and never for a member who has left (DB-48 review M2).
-- A merge already undone, purged (over 90 days), whose old place has since changed, or whose
-- survivor has itself been merged, rejected or reopened elsewhere since, is not found.
CREATE FUNCTION private.unmerge_places(p_merge uuid)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_merge app.place_merges%ROWTYPE;
  v_link jsonb;
  v_time jsonb;
  v_flag text := COALESCE(pg_catalog.current_setting('now.system_change', true), '');
BEGIN
  SELECT * INTO v_merge FROM app.place_merges AS merge WHERE merge.id = p_merge FOR UPDATE;
  IF v_merge.id IS NULL OR v_merge.undone_at IS NOT NULL OR v_merge.purged_at IS NOT NULL THEN
    PERFORM private.not_found();
  END IF;
  PERFORM 1 FROM app.places AS place WHERE place.id IN (v_merge.from_place, v_merge.into_place) ORDER BY place.id FOR UPDATE;
  IF NOT EXISTS (
    SELECT 1 FROM app.places AS place
    WHERE place.id = v_merge.from_place AND place.status = 'merged' AND place.merged_into = v_merge.into_place
  ) OR NOT EXISTS (
    SELECT 1 FROM app.places AS place WHERE place.id = v_merge.into_place AND place.status IN ('live', 'closed')
  ) OR EXISTS (
    SELECT 1 FROM app.place_merges AS later
    WHERE later.from_place = v_merge.into_place AND later.undone_at IS NULL AND later.merged_at > v_merge.merged_at
  ) THEN
    PERFORM private.not_found();
  END IF;
  PERFORM pg_catalog.set_config('now.system_change', 'on', true);

  UPDATE app.places SET status = v_merge.from_status, merged_into = NULL, updated_at = pg_catalog.now()
  WHERE id = v_merge.from_place;
  UPDATE app.posts SET place_id = v_merge.from_place WHERE id = ANY (v_merge.posts) AND place_id = v_merge.into_place;
  FOR v_time IN SELECT value FROM pg_catalog.jsonb_array_elements(v_merge.rating_times) LOOP
    UPDATE app.ratings SET created_at = (v_time ->> 'created_at')::timestamptz WHERE id = (v_time ->> 'rating')::uuid;
  END LOOP;
  UPDATE app.ratings SET place_id = v_merge.from_place WHERE id = ANY (v_merge.ratings) AND place_id = v_merge.into_place;
  UPDATE app.saves SET place_id = v_merge.from_place WHERE id = ANY (v_merge.saves) AND place_id = v_merge.into_place;
  INSERT INTO app.saves
  SELECT (pg_catalog.jsonb_populate_record(NULL::app.saves, dropped.value)).*
  FROM pg_catalog.jsonb_array_elements(v_merge.saves_dropped) AS dropped
  WHERE EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = (dropped.value ->> 'member_id')::uuid)
    AND EXISTS (
      SELECT 1 FROM app.saves AS kept
      WHERE kept.member_id = (dropped.value ->> 'member_id')::uuid
        AND kept.place_id = CASE WHEN (dropped.value ->> 'place_id')::uuid = v_merge.from_place THEN v_merge.into_place ELSE v_merge.from_place END
    )
  ON CONFLICT DO NOTHING;
  UPDATE app.been_here SET place_id = v_merge.from_place
  WHERE member_id = ANY (v_merge.been_here) AND place_id = v_merge.into_place;
  INSERT INTO app.been_here
  SELECT (pg_catalog.jsonb_populate_record(NULL::app.been_here, dropped.value)).*
  FROM pg_catalog.jsonb_array_elements(v_merge.been_here_dropped) AS dropped
  WHERE EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = (dropped.value ->> 'member_id')::uuid)
    AND EXISTS (
      SELECT 1 FROM app.been_here AS kept
      WHERE kept.member_id = (dropped.value ->> 'member_id')::uuid
        AND kept.place_id = CASE WHEN (dropped.value ->> 'place_id')::uuid = v_merge.from_place THEN v_merge.into_place ELSE v_merge.from_place END
    )
  ON CONFLICT DO NOTHING;
  FOR v_link IN SELECT value FROM pg_catalog.jsonb_array_elements(v_merge.overture_links) LOOP
    UPDATE app.overture_links SET place_id = v_merge.from_place, how = v_link ->> 'how', updated_at = pg_catalog.now()
    WHERE overture_id = v_link ->> 'overture_id' AND place_id = v_merge.into_place;
  END LOOP;
  UPDATE app.places SET merged_into = v_merge.from_place, updated_at = pg_catalog.now()
  WHERE id = ANY (v_merge.earlier_merges) AND merged_into = v_merge.into_place;

  INSERT INTO app.place_stats (place_id) VALUES (v_merge.from_place) ON CONFLICT (place_id) DO NOTHING;
  UPDATE app.place_merges SET undone_at = pg_catalog.now() WHERE id = v_merge.id;
  PERFORM pg_catalog.set_config('now.system_change', v_flag, true);
END;
$function$;

-- The daily clean-up (DB-15, DB-44, DB-36, DB-46), with the merge purge added at the end.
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

  RETURN v_result || pg_catalog.jsonb_build_object('failed', pg_catalog.to_jsonb(v_failed));
END;
$function$;

-- DB-46's log_event, which now also stays quiet during a merge.
CREATE OR REPLACE FUNCTION private.log_event(p_name text, p_props jsonb, p_member uuid DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_claims jsonb;
  v_member uuid;
  v_platform text;
  v_props jsonb := COALESCE(p_props, '{}'::jsonb);
BEGIN
  BEGIN
    v_claims := COALESCE(NULLIF(pg_catalog.current_setting('request.jwt.claims', true), ''), '{}')::jsonb;
    IF COALESCE(pg_catalog.current_setting('now.bulk_mode', true), '') = 'on' AND (v_claims ->> 'sub') IS NULL THEN
      RETURN;
    END IF;
    -- A merge's moves and drops are the team's or the import's, not a member's act (DB-48).
    IF COALESCE(pg_catalog.current_setting('now.system_change', true), '') = 'on' THEN
      RETURN;
    END IF;
    IF p_name IS NULL OR NOT p_name = ANY (private.analytics_event_names()) OR NOT private.analytics_props_ok(v_props) THEN
      RAISE LOG 'log_event: event dropped (unknown name or properties not allowed)';
      RETURN;
    END IF;
    v_member := COALESCE(p_member, auth.uid());
    v_platform := pg_catalog.lower(NULLIF(pg_catalog.current_setting('request.headers', true), '')::jsonb ->> 'x-now-platform');
    IF v_platform IN ('android', 'ios') AND NOT v_props ? 'platform' THEN
      v_props := v_props || pg_catalog.jsonb_build_object('platform', v_platform);
    END IF;
    INSERT INTO analytics.events (name, analytics_id, cohort, props, on_date, at)
    SELECT p_name, private.analytics_id(member.id), member.cohort, v_props, private.lagos_date(),
           CASE WHEN settings.exact_times THEN pg_catalog.now() END
    FROM analytics.settings AS settings
    LEFT JOIN app.members AS member ON member.id = v_member;
  EXCEPTION
    WHEN OTHERS THEN
      RAISE LOG 'log_event: event not stored (%)', SQLSTATE;
  END;
END;
$function$;

REVOKE ALL ON FUNCTION
  private.place_not_merged(),
  private.resolve_place(uuid),
  private.resolve_public_id(text),
  private.merge_places(uuid, uuid),
  private.unmerge_places(uuid)
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
