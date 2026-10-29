-- DB-40: saves, "Been here" and "Did you go?" (system architecture F-11; FR-SAVE-01 to 03,
-- NFR-PRIV-03, P16). Owner-only rows: nobody but the member ever sees their saves or "Been here"
-- taps, and neither ever changes a public summary, ranking or search (refresh_place_stats never
-- reads them, FR-PLC-08). A "Did you go?" verdict is the member's own rating, which counts for
-- nothing in public (rating_counts and the refresh count only eligible public posts, DB-33,
-- DB-37). Drafted by Claude for Tolu, 2026-10-23.
BEGIN;

-- 60 save, unsave and "Been here" taps an hour (proposed, Tolu to confirm).
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('saves', 60, 3600)
ON CONFLICT (action) DO NOTHING;

-- A member's saved places (FR-SAVE-01). asked_on is the day "Did you go?" was asked, answered_on
-- the day it was answered: asked once per save (FR-SAVE-03). created_at orders the list and picks
-- the saves to ask about; it is never returned (dates only).
CREATE TABLE app.saves (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  place_id uuid NOT NULL REFERENCES app.places (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  asked_on date,
  answered_on date,
  CONSTRAINT saves_once UNIQUE (member_id, place_id),
  CONSTRAINT saves_answered_after_asked CHECK (answered_on IS NULL OR asked_on IS NOT NULL)
);
CREATE INDEX saves_member_idx ON app.saves (member_id, created_at DESC, id DESC);
CREATE INDEX saves_to_ask_idx ON app.saves (created_at) WHERE asked_on IS NULL;

-- "Been here" (FR-SAVE-02): one private row per member and place, from a tap or a "Did you go?" yes.
CREATE TABLE app.been_here (
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  place_id uuid NOT NULL REFERENCES app.places (id) ON DELETE CASCADE,
  source text NOT NULL CHECK (source IN ('tap', 'did_you_go')),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  PRIMARY KEY (member_id, place_id)
);

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['saves', 'been_here'] LOOP
    EXECUTE pg_catalog.format('ALTER TABLE app.%I ENABLE ROW LEVEL SECURITY', v_table);
    EXECUTE pg_catalog.format(
      'CREATE POLICY %I ON app.%I FOR ALL TO anon, authenticated, service_role USING (false) WITH CHECK (false)',
      v_table || '_no_direct_api_access',
      v_table
    );
    EXECUTE pg_catalog.format('REVOKE ALL ON TABLE app.%I FROM PUBLIC, anon, authenticated, service_role', v_table);
  END LOOP;
END;
$do$;

-- The checks every saving call shares once it has its member (each calls require_member itself,
-- so the DB-03 member-check guard sees it): false while the app is read-only (the caller answers
-- read_only), otherwise the rate limit is counted and it is true.
CREATE FUNCTION private.saves_open(p_member uuid)
RETURNS boolean
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN false;
  END IF;
  PERFORM private.check_rate(p_member::text, 'saves');
  RETURN true;
END;
$function$;

-- Saves a place the member can see (a pending place only for its adder and their friends,
-- FR-PLC-07). Saving twice is the same as once; at most 2,000 saves a member (proposed).
-- {"status": "saved" | "too_many_saves" | "read_only"}.
CREATE FUNCTION api.save_place(p_place uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
BEGIN
  IF NOT private.saves_open(v_member) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  IF p_place IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  IF NOT private.place_visible(p_place, v_member) THEN
    PERFORM private.not_found();
  END IF;
  IF NOT EXISTS (SELECT 1 FROM app.saves WHERE member_id = v_member AND place_id = p_place)
    AND (SELECT pg_catalog.count(*) FROM app.saves WHERE member_id = v_member) >= 2000
  THEN
    RETURN pg_catalog.jsonb_build_object('status', 'too_many_saves');
  END IF;
  INSERT INTO app.saves (member_id, place_id) VALUES (v_member, p_place) ON CONFLICT (member_id, place_id) DO NOTHING;
  RETURN pg_catalog.jsonb_build_object('status', 'saved');
END;
$function$;

-- Unsaves a place; unsaving one not saved is the same. {"status": "unsaved" | "read_only"}.
CREATE FUNCTION api.unsave_place(p_place uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
BEGIN
  IF NOT private.saves_open(v_member) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  IF p_place IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  DELETE FROM app.saves WHERE member_id = v_member AND place_id = p_place;
  RETURN pg_catalog.jsonb_build_object('status', 'unsaved');
END;
$function$;

-- The one-tap "Been here" (FR-SAVE-02), on or off. On needs a place the member can see.
-- {"status": "been_here" | "not_been_here" | "read_only"}.
CREATE FUNCTION api.mark_been_here(p_place uuid, p_been boolean)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
BEGIN
  IF NOT private.saves_open(v_member) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  IF p_place IS NULL OR p_been IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  IF p_been THEN
    IF NOT private.place_visible(p_place, v_member) THEN
      PERFORM private.not_found();
    END IF;
    INSERT INTO app.been_here (member_id, place_id, source) VALUES (v_member, p_place, 'tap')
    ON CONFLICT (member_id, place_id) DO NOTHING;
    RETURN pg_catalog.jsonb_build_object('status', 'been_here');
  END IF;
  DELETE FROM app.been_here WHERE member_id = v_member AND place_id = p_place;
  RETURN pg_catalog.jsonb_build_object('status', 'not_been_here');
END;
$function$;

-- The answer to "Did you go?" (FR-SAVE-03), once, for a save that was asked about. Yes records
-- "Been here" and, if a verdict is given, the member's rating (the 30-day rule applies, so a
-- recent rating is reused with its verdict locked; DB-33), unless they already have a current
-- rating from a post there: that one is answered back and never replaced, so a private answer
-- can't cancel a public vote (DB-40 review M2); no records only the answer. A verdict
-- with "no" is a bad request. A save not asked about, already answered, or a place the member can
-- no longer see is "not found". Returns {"status": "answered" | "read_only", "rating"}, the rating
-- as in create_post (dates only).
CREATE FUNCTION api.answer_did_you_go(p_place uuid, p_went boolean, p_verdict text, p_price_bucket text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_save app.saves%ROWTYPE;
  v_rating jsonb;
BEGIN
  IF NOT private.saves_open(v_member) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  IF p_place IS NULL OR p_went IS NULL OR (NOT p_went AND (p_verdict IS NOT NULL OR p_price_bucket IS NOT NULL)) THEN
    PERFORM private.bad_request();
  END IF;

  SELECT * INTO v_save FROM app.saves
  WHERE member_id = v_member AND place_id = p_place AND asked_on IS NOT NULL AND answered_on IS NULL
  FOR UPDATE;
  IF NOT FOUND OR NOT private.place_visible(p_place, v_member) THEN
    PERFORM private.not_found();
  END IF;

  UPDATE app.saves SET answered_on = private.lagos_date() WHERE id = v_save.id;
  IF p_went THEN
    INSERT INTO app.been_here (member_id, place_id, source) VALUES (v_member, p_place, 'did_you_go')
    ON CONFLICT (member_id, place_id) DO NOTHING;
    SELECT pg_catalog.jsonb_build_object(
             'reused', true, 'verdict', rating.verdict, 'price_bucket', rating.price_bucket,
             'rated_on', private.lagos_date(rating.created_at)
           )
    INTO v_rating
    FROM app.ratings AS rating
    WHERE rating.member_id = v_member AND rating.place_id = p_place AND rating.source = 'post'
      AND rating.status IN ('pending', 'active', 'held');
    IF p_verdict IS NOT NULL AND v_rating IS NULL THEN
      v_rating := private.take_rating(v_member, p_place, p_verdict, p_price_bucket, 'did_you_go', v_save.id);
      -- No post goes live for a "Did you go?" rating, so it is current at once; it still counts
      -- for nothing in public (rating_counts, DB-37).
      UPDATE app.ratings SET status = 'active', active_from = pg_catalog.now()
      WHERE id = (v_rating ->> 'rating')::uuid AND status = 'pending' AND source = 'did_you_go';
    END IF;
  END IF;

  RETURN pg_catalog.jsonb_build_object('status', 'answered', 'rating', v_rating - 'rating');
END;
$function$;

-- The member's saved places, newest first, 50 at a time behind an encrypted cursor bound to them
-- (DB-04). Each: the place's ID (as every other place call takes it) and public ID (for sharing),
-- name and category, whether they've been, whether a "Did you go?" waits for an answer (so a push
-- that never arrived doesn't lose the question, DB-40 review M1), and the day they saved it.
-- Places they can no longer see (rejected or merged) are left out.
-- {"places": [...], "next": cursor or null}.
CREATE FUNCTION api.get_saved(p_cursor text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_after jsonb := private.decode_cursor('saved', p_cursor);
  v_after_at timestamptz;
  v_after_id uuid;
  v_rows jsonb;
  v_last record;
  v_count integer;
BEGIN
  IF v_after IS NOT NULL THEN
    IF pg_catalog.jsonb_typeof(v_after -> 'c') <> 'string' OR pg_catalog.jsonb_typeof(v_after -> 'i') <> 'string' THEN
      PERFORM private.bad_request();
    END IF;
    v_after_at := (v_after ->> 'c')::timestamptz;
    v_after_id := (v_after ->> 'i')::uuid;
  END IF;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.saved_page (id uuid, created_at timestamptz, item jsonb, n integer) ON COMMIT DROP;
  TRUNCATE pg_temp.saved_page;
  INSERT INTO pg_temp.saved_page
  SELECT save.id, save.created_at,
         pg_catalog.jsonb_build_object(
           'id', place.id, 'public_id', place.public_id, 'name', place.name, 'category', place.category_id,
           'been_here', EXISTS (SELECT 1 FROM app.been_here AS been WHERE been.member_id = v_member AND been.place_id = place.id),
           'did_you_go_pending', save.asked_on IS NOT NULL AND save.answered_on IS NULL,
           'saved_on', private.lagos_date(save.created_at)
         ),
         pg_catalog.row_number() OVER (ORDER BY save.created_at DESC, save.id DESC)::integer
  FROM app.saves AS save
  JOIN app.places AS place ON place.id = save.place_id
  WHERE save.member_id = v_member
    AND private.place_visible(save.place_id, v_member)
    AND (v_after IS NULL OR (save.created_at, save.id) < (v_after_at, v_after_id))
  ORDER BY save.created_at DESC, save.id DESC
  LIMIT 51;

  SELECT pg_catalog.count(*)::integer INTO v_count FROM pg_temp.saved_page;
  SELECT COALESCE(pg_catalog.jsonb_agg(page.item ORDER BY page.n), '[]'::jsonb) INTO v_rows
  FROM pg_temp.saved_page AS page WHERE page.n <= 50;
  SELECT page.id, page.created_at INTO v_last FROM pg_temp.saved_page AS page WHERE page.n = 50;

  RETURN pg_catalog.jsonb_build_object(
    'places', v_rows,
    'next', CASE WHEN v_count > 50
      THEN private.encode_cursor('saved', pg_catalog.jsonb_build_object('c', v_last.created_at::text, 'i', v_last.id::text))
    END
  );
END;
$function$;

-- "Did you go?" (FR-SAVE-03), daily from 18:00 Lagos time, spread over the hour: members are split
-- into 12 slices, one every 5 minutes, so the pushes don't all land in the same second. Asks once
-- about each save made 3 to 5 days ago that hasn't been asked about, unless the member already
-- marked "Been here" there; only active members, only places they can still see. p_slice null asks
-- every slice (tests, catching up). Returns how many were asked.
CREATE FUNCTION private.ask_did_you_go(p_slice integer DEFAULT NULL)
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_save record;
  v_count integer := 0;
BEGIN
  IF p_slice IS NOT NULL AND p_slice NOT BETWEEN 0 AND 11 THEN
    PERFORM private.bad_request();
  END IF;
  FOR v_save IN
    SELECT save.id, save.member_id, save.place_id
    FROM app.saves AS save
    JOIN app.members AS member ON member.id = save.member_id AND member.status = 'active'
    WHERE save.asked_on IS NULL
      AND save.created_at BETWEEN pg_catalog.now() - interval '5 days' AND pg_catalog.now() - interval '3 days'
      AND NOT EXISTS (SELECT 1 FROM app.been_here AS been WHERE been.member_id = save.member_id AND been.place_id = save.place_id)
      AND private.place_visible(save.place_id, save.member_id)
      AND (p_slice IS NULL OR pg_catalog.abs(pg_catalog.hashtextextended(save.member_id::text, 0)) % 12 = p_slice)
    FOR UPDATE OF save SKIP LOCKED
  LOOP
    UPDATE app.saves SET asked_on = private.lagos_date() WHERE id = v_save.id;
    PERFORM private.notify(v_save.member_id, 'did_you_go', v_save.place_id);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

-- DB-33's take_rating, with one change for DB-40 (below).
-- The rating for a new post or "Did you go?" answer (F-03 step 4; FR-POST-11). For the caller's
-- transaction, one at a time per member and place:
-- * a rating made in the last 30 days is reused and its verdict is locked: the caller's verdict
--   and price are ignored. Pending, held and staff-removed ones count too, so deleting a post or a
--   removal never opens a second rating within the 30 days (EC-09);
-- * otherwise a new pending rating is made, and an older pending, active or held one is
--   superseded, so a held rating released later (DB-63) can never become a second current one.
-- * a post never reuses a "Did you go?" rating: it supersedes it with its own (DB-40).
-- Returns {rating, reused, verdict, price_bucket, rated_on (a Lagos date, never a time)}.
-- A verdict or price outside the lists is a bad request.
CREATE OR REPLACE FUNCTION private.take_rating(
  p_member uuid,
  p_place uuid,
  p_verdict text,
  p_price_bucket text,
  p_source text,
  p_source_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_rating app.ratings%ROWTYPE;
  v_reused boolean := false;
BEGIN
  IF p_member IS NULL OR p_place IS NULL OR p_source_id IS NULL
    OR p_verdict IS NULL OR p_verdict NOT IN ('worth_it', 'mid', 'no')
    OR (p_price_bucket IS NOT NULL AND p_price_bucket NOT IN ('under_10k', '10k_20k', '20k_35k', '35k_plus'))
    OR p_source IS NULL OR p_source NOT IN ('post', 'did_you_go')
  THEN
    PERFORM private.bad_request();
  END IF;

  -- Two posts by one member at one place in the same moment take turns here.
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('rating:' || p_member::text || ':' || p_place::text, 0)
  );

  SELECT * INTO v_rating
  FROM app.ratings AS rating
  WHERE rating.member_id = p_member
    AND rating.place_id = p_place
    AND rating.status IN ('pending', 'active', 'held', 'removed')
    AND rating.created_at > pg_catalog.now() - interval '30 days'
    -- A post's verdict is public; a "Did you go?" one is private and counts for nothing, so a post
    -- replaces it rather than inheriting it (DB-40 review M2).
    AND NOT (p_source = 'post' AND rating.source = 'did_you_go')
  ORDER BY rating.created_at DESC
  LIMIT 1
  FOR UPDATE;

  IF FOUND THEN
    v_reused := true;
  ELSE
    UPDATE app.ratings
    SET status = 'superseded'
    WHERE member_id = p_member AND place_id = p_place AND status IN ('pending', 'active', 'held');
    INSERT INTO app.ratings (member_id, place_id, verdict, price_bucket, source, source_id)
    VALUES (p_member, p_place, p_verdict, p_price_bucket, p_source, p_source_id)
    RETURNING * INTO v_rating;
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'rating', v_rating.id,
    'reused', v_reused,
    'verdict', v_rating.verdict,
    'price_bucket', v_rating.price_bucket,
    'rated_on', private.lagos_date(v_rating.created_at)
  );
END;
$function$;

REVOKE ALL ON FUNCTION
  private.saves_open(uuid),
  private.ask_did_you_go(integer),
  api.save_place(uuid),
  api.unsave_place(uuid),
  api.mark_been_here(uuid, boolean),
  api.answer_did_you_go(uuid, boolean, text, text),
  api.get_saved(text)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
  api.save_place(uuid),
  api.unsave_place(uuid),
  api.mark_been_here(uuid, boolean),
  api.answer_did_you_go(uuid, boolean, text, text),
  api.get_saved(text)
TO authenticated;

-- 17:00 to 17:55 UTC is 18:00 to 18:55 Lagos time; the slice is the minute over 5.
SELECT cron.schedule(
  'ask_did_you_go', '*/5 17 * * *', $cron$SELECT private.ask_did_you_go((EXTRACT(minute FROM now())::integer / 5) % 12)$cron$
);

COMMIT;
