-- DB-48: merging duplicate places (system architecture §4.14 step 4, EC-37; FR-PLC-01, FR-PLC-19).
-- One procedure for the team's merges (DB-61) and the import's duplicates: posts move to the
-- surviving place; per member, two current ratings become one (the newer, keeping the earlier
-- creation time so the 30-day rule isn't reset), and two saves or "Been here" rows become the
-- newer one; the old place points at the survivor, so old links and share pages still find it;
-- and everything moved or dropped is recorded, so the merge can be undone (FR-PLC-19). Drafted by
-- Claude for Tolu, 2026-10-23.
BEGIN;

-- Each merge, with enough to undo it. Staff-only data (DB-61 shows it); member IDs appear only in
-- the dropped saves and "Been here" rows, which the account purge (DB-14) scrubs with the rest.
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
  v_newer uuid;
  v_older uuid;
  v_newer_created timestamptz;
  v_earliest timestamptz;
BEGIN
  IF p_from IS NULL OR p_into IS NULL OR p_from = p_into THEN
    PERFORM private.bad_request();
  END IF;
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

  -- Ratings: a member with a current rating at both keeps the newer one, which takes the earlier
  -- creation time; the older is superseded first, since one member may hold one current rating
  -- at a place (DB-33 review M3). Each member's two places take turns as in take_rating.
  FOR v_pair IN
    SELECT a.member_id, a.id AS a_id, a.created_at AS a_created, b.id AS b_id, b.created_at AS b_created
    FROM app.ratings AS a
    JOIN app.ratings AS b ON b.member_id = a.member_id AND b.place_id = p_into AND b.status IN ('pending', 'active', 'held')
    WHERE a.place_id = p_from AND a.status IN ('pending', 'active', 'held')
    ORDER BY a.member_id
  LOOP
    PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('rating:' || v_pair.member_id::text || ':' || p_from::text, 0));
    PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('rating:' || v_pair.member_id::text || ':' || p_into::text, 0));
    IF (v_pair.a_created, v_pair.a_id) > (v_pair.b_created, v_pair.b_id) THEN
      v_newer := v_pair.a_id; v_older := v_pair.b_id; v_newer_created := v_pair.a_created; v_earliest := v_pair.b_created;
    ELSE
      v_newer := v_pair.b_id; v_older := v_pair.a_id; v_newer_created := v_pair.b_created; v_earliest := v_pair.a_created;
    END IF;
    UPDATE app.ratings SET status = 'superseded' WHERE id = v_older;
    UPDATE app.ratings SET created_at = v_earliest WHERE id = v_newer;
    v_merge.ratings_superseded := v_merge.ratings_superseded || v_older;
    v_merge.rating_times := v_merge.rating_times || pg_catalog.jsonb_build_array(
      pg_catalog.jsonb_build_object('rating', v_newer, 'created_at', v_newer_created)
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
  SET candidate_place_ids = pg_catalog.array_replace(candidate_place_ids, p_from, p_into)
  WHERE resolved_at IS NULL AND p_from = ANY (candidate_place_ids);

  -- "Did you go?" notifications about the old place now name the survivor.
  UPDATE app.notifications SET ref = p_into WHERE type = 'did_you_go' AND ref = p_from;

  -- Places merged into p_from before now point straight at the survivor.
  WITH moved AS (
    UPDATE app.places SET merged_into = p_into, updated_at = pg_catalog.now() WHERE merged_into = p_from RETURNING id
  )
  SELECT COALESCE(pg_catalog.array_agg(moved.id), '{}') INTO v_merge.earlier_merges FROM moved;

  DELETE FROM app.place_stats WHERE place_id = p_from;
  UPDATE app.places SET status = 'merged', merged_into = p_into, updated_at = pg_catalog.now() WHERE id = p_from;

  UPDATE app.place_merges SET
    posts = v_merge.posts, ratings = v_merge.ratings, ratings_superseded = v_merge.ratings_superseded,
    rating_times = v_merge.rating_times, saves = v_merge.saves, saves_dropped = v_merge.saves_dropped,
    been_here = v_merge.been_here, been_here_dropped = v_merge.been_here_dropped,
    overture_links = v_merge.overture_links, earlier_merges = v_merge.earlier_merges
  WHERE id = v_merge.id;
  PERFORM pg_catalog.set_config('now.system_change', '', true);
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
-- A merge already undone, or whose old place has since changed, is not found.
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
BEGIN
  SELECT * INTO v_merge FROM app.place_merges AS merge WHERE merge.id = p_merge FOR UPDATE;
  IF v_merge.id IS NULL OR v_merge.undone_at IS NOT NULL THEN
    PERFORM private.not_found();
  END IF;
  PERFORM 1 FROM app.places AS place WHERE place.id IN (v_merge.from_place, v_merge.into_place) ORDER BY place.id FOR UPDATE;
  IF NOT EXISTS (
    SELECT 1 FROM app.places AS place
    WHERE place.id = v_merge.from_place AND place.status = 'merged' AND place.merged_into = v_merge.into_place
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
  ON CONFLICT DO NOTHING;
  UPDATE app.been_here SET place_id = v_merge.from_place
  WHERE member_id = ANY (v_merge.been_here) AND place_id = v_merge.into_place;
  INSERT INTO app.been_here
  SELECT (pg_catalog.jsonb_populate_record(NULL::app.been_here, dropped.value)).*
  FROM pg_catalog.jsonb_array_elements(v_merge.been_here_dropped) AS dropped
  ON CONFLICT DO NOTHING;
  FOR v_link IN SELECT value FROM pg_catalog.jsonb_array_elements(v_merge.overture_links) LOOP
    UPDATE app.overture_links SET place_id = v_merge.from_place, how = v_link ->> 'how', updated_at = pg_catalog.now()
    WHERE overture_id = v_link ->> 'overture_id' AND place_id = v_merge.into_place;
  END LOOP;
  UPDATE app.places SET merged_into = v_merge.from_place, updated_at = pg_catalog.now()
  WHERE id = ANY (v_merge.earlier_merges) AND merged_into = v_merge.into_place;

  UPDATE app.place_merges SET undone_at = pg_catalog.now() WHERE id = v_merge.id;
  PERFORM pg_catalog.set_config('now.system_change', '', true);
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
  private.resolve_place(uuid),
  private.resolve_public_id(text),
  private.merge_places(uuid, uuid),
  private.unmerge_places(uuid)
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
