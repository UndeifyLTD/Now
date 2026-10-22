-- DB-33: ratings (AD-13; system architecture F-03 step 4, F-17; FR-POST-02, FR-POST-11). A rating
-- is a member's verdict on a place, kept apart from the post that gave it, so the one-rating-per-
-- place-every-30-days rule (FR-POST-11) can live with a verdict on every post (FR-POST-02), and
-- "Did you go?" (DB-40) can rate without a post. Closed to the API roles: create_post (DB-32),
-- the publish step (DB-34), totals (DB-37) and answer_did_you_go (DB-40) use the helpers below.
-- Drafted by Claude for Tolu, 2026-10-22.
BEGIN;

-- Status:
--   pending     made with a post that isn't live yet; counts nothing (AD-12, EC-08)
--   active      counts in totals (DB-37), while its source exists (rating_counts)
--   held        held for review by rating integrity (DB-63); counts nothing (FR-POST-16)
--   superseded  replaced by the member's newer rating of the place; final
--   removed     taken out by staff; final, and still blocks a new rating for its 30 days
-- source_id is the post that made the rating (source 'post') or, for "Did you go?", DB-40's row.
-- Every later post by the member at the place within 30 days shares the rating, so a rating
-- outlives its first post and the 30-day clock keeps running after a post is deleted (EC-09). created_at and
-- active_from are exact times, never returned (NFR-PRIV-11): totals need the hour (AD-12).
CREATE TABLE app.ratings (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  -- A place merge (DB-48) moves ratings to the surviving place.
  place_id uuid NOT NULL REFERENCES app.places (id),
  verdict text NOT NULL CHECK (verdict IN ('worth_it', 'mid', 'no')),
  price_bucket text CHECK (price_bucket IN ('under_10k', '10k_20k', '20k_35k', '35k_plus')),
  source text NOT NULL CHECK (source IN ('post', 'did_you_go')),
  source_id uuid NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'active', 'held', 'superseded', 'removed')),
  active_from timestamptz,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT ratings_active_has_start CHECK (status <> 'active' OR active_from IS NOT NULL)
);
-- One pending or active rating per member per place, so two posts made at the same moment can't
-- both create one (pass 3).
CREATE UNIQUE INDEX ratings_one_current_idx ON app.ratings (member_id, place_id) WHERE status IN ('pending', 'active');
CREATE INDEX ratings_member_place_idx ON app.ratings (member_id, place_id, created_at DESC);
CREATE INDEX ratings_place_idx ON app.ratings (place_id) WHERE status = 'active';
CREATE INDEX ratings_source_idx ON app.ratings (source, source_id);

-- Superseded and removed are final; a rating's member never changes.
CREATE FUNCTION private.ratings_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF OLD.status IN ('superseded', 'removed') AND NEW.status IS DISTINCT FROM OLD.status THEN
    RAISE EXCEPTION 'a superseded or removed rating stays that way' USING ERRCODE = '23514';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.member_id IS DISTINCT FROM OLD.member_id THEN
    RAISE EXCEPTION 'a rating''s ID and member never change' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER ratings_guard
BEFORE UPDATE ON app.ratings
FOR EACH ROW EXECUTE FUNCTION private.ratings_guard();

-- True while a rating's source exists, so the rating may count (F-17, pass 1): for a post rating,
-- while the member has a live post at the place (the first post or a later one sharing the
-- rating); a hidden, removed or deleted post counts for nothing. How long a post must have been
-- live before it counts (AD-12) is DB-37's. "Did you go?" ratings count nothing until DB-40
-- defines their source here (fails closed).
CREATE FUNCTION private.rating_counts(p_member uuid, p_place uuid, p_source text, p_source_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT CASE p_source
    WHEN 'post' THEN EXISTS (
      SELECT 1 FROM app.posts AS post
      WHERE post.author_id = p_member AND post.place_id = p_place AND post.status = 'live'
    )
    ELSE false
  END;
$function$;

-- The rating for a new post or "Did you go?" answer (F-03 step 4; FR-POST-11). For the caller's
-- transaction, one at a time per member and place:
-- * a rating made in the last 30 days is reused and its verdict is locked: the caller's verdict
--   and price are ignored. Pending, held and staff-removed ones count too, so deleting a post or a
--   removal never opens a second rating within the 30 days (EC-09);
-- * otherwise a new pending rating is made, and an older pending, active or held one is
--   superseded, so a held rating released later (DB-63) can never become a second current one.
-- Returns {rating, reused, verdict, price_bucket, rated_on (a Lagos date, never a time)}.
-- A verdict or price outside the lists is a bad request.
CREATE FUNCTION private.take_rating(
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

-- The publish step (DB-34): as a post goes live, its author's pending rating of the place becomes
-- active, whichever of their posts made it (a first post may still be held when a later one goes
-- live). An active, held or removed rating stays as it is. Returns whether one changed.
CREATE FUNCTION private.activate_post_rating(p_post uuid)
RETURNS boolean
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_count integer;
BEGIN
  UPDATE app.ratings AS rating
  SET status = 'active', active_from = pg_catalog.now()
  FROM app.posts AS post
  WHERE post.id = p_post
    AND rating.member_id = post.author_id
    AND rating.place_id = post.place_id
    AND rating.status = 'pending';
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count > 0;
END;
$function$;

ALTER TABLE app.ratings ENABLE ROW LEVEL SECURITY;
CREATE POLICY ratings_no_direct_api_access
  ON app.ratings
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.ratings FROM PUBLIC, anon, authenticated, service_role;

REVOKE ALL ON FUNCTION
  private.ratings_guard(),
  private.rating_counts(uuid, uuid, text, uuid),
  private.take_rating(uuid, uuid, text, text, text, uuid),
  private.activate_post_rating(uuid)
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
