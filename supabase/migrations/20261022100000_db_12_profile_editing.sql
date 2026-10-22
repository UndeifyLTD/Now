-- DB-12: profile editing and settings (FR-PROF-02, FR-PROF-03, FR-SET-01; contracts.md §4).
-- api.update_profile changes the member's own profile; api.get_settings returns their own profile
-- and settings. The photo comes with the photo tables (DB-50, DB-51); the other settings in
-- FR-SET-01 arrive with their own tasks (private account DB-24, saved lists DB-25, blocks DB-23,
-- notifications DB-44). Drafted by Claude for Tolu, 2026-10-22.
BEGIN;

-- Refused edits count too: update_profile answers username and text problems with a status, so
-- the count commits. Malformed calls are errors and roll back, as in create_profile.
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('update_profile', 20, 3600)
ON CONFLICT (action) DO NOTHING;

-- The member's own profile and settings, as get_settings and update_profile return them. Dates,
-- never times (contracts.md §1 rule 4). Strikes and restrictions are the member's own to see;
-- legal_hold is staff only and never returned (NFR-PRIV-04).
CREATE FUNCTION private.own_settings(p_member uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.jsonb_build_object(
    'username', member.username,
    'display_name', member.display_name,
    'bio', member.bio,
    'home_city', member.home_city,
    'account_type', CASE WHEN member.is_private THEN 'private' ELSE 'public' END,
    'interests', pg_catalog.to_jsonb(details.interests),
    'time_zone', details.time_zone,
    'username_next_change_on', CASE
      WHEN private.lagos_date() < private.lagos_date(member.username_changed_at + interval '30 days')
      THEN private.lagos_date(member.username_changed_at + interval '30 days')
    END,
    'strikes', details.strikes,
    'posting_paused_until', CASE
      WHEN details.posting_paused_until > pg_catalog.now() THEN private.lagos_date(details.posting_paused_until)
    END,
    'rating_restricted_until', CASE
      WHEN details.rating_restricted_until > pg_catalog.now() THEN private.lagos_date(details.rating_restricted_until)
    END
  )
  FROM app.members AS member
  JOIN app.member_private AS details ON details.member_id = member.id
  WHERE member.id = p_member;
$function$;

-- FR-PROF-02, FR-PROF-03. Each argument left null keeps its value; an empty display name, bio or
-- home city clears it. The username is checked as at sign-up (FR-PROF-01, FR-PROF-10) and may
-- change at most once every 30 days, counted in Lagos dates so it is allowed all day on the date
-- shown. An unchanged display name is not checked again, so a reserved word added later doesn't
-- block other edits. The old username is free at once (holding it is open question E17). Returns {"status": "updated", "profile": {...}} or one of
-- read_only, username_invalid, username_not_allowed, username_taken, username_too_soon (with
-- username_next_change_on), display_name_invalid, display_name_not_allowed, bio_invalid,
-- home_city_invalid. Interests outside FR-PROF-09's six are a bad request.
CREATE FUNCTION api.update_profile(
  p_username text,
  p_display_name text,
  p_bio text,
  p_home_city text,
  p_interests text[]
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid;
  v_current app.members%ROWTYPE;
  v_username text := pg_catalog.lower(pg_catalog.btrim(p_username));
  v_display_name text := pg_catalog.btrim(p_display_name);
  v_bio text := pg_catalog.btrim(p_bio);
  v_home_city text := pg_catalog.btrim(p_home_city);
  v_interests text[];
  v_username_changed boolean;
BEGIN
  v_member := private.require_member();

  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;

  PERFORM private.check_rate(v_member::text, 'update_profile');

  -- Malformed input: the app never sends these, so they are errors, not answers.
  IF pg_catalog.cardinality(COALESCE(p_interests, '{}')) > 6
    OR pg_catalog.array_position(COALESCE(p_interests, '{}'), NULL) IS NOT NULL
    OR NOT COALESCE(p_interests, '{}') <@ ARRAY['eat', 'drinks', 'cafes', 'go_out', 'outdoors', 'free_or_cheap']
  THEN
    PERFORM private.bad_request();
  END IF;

  SELECT * INTO v_current FROM app.members WHERE id = v_member FOR UPDATE;
  v_username_changed := v_username IS NOT NULL AND v_username IS DISTINCT FROM v_current.username;

  IF v_username_changed THEN
    IF pg_catalog.length(v_username) NOT BETWEEN 2 AND 30
      OR v_username !~ '^[a-z0-9_](?:[a-z0-9_]|\.(?!\.))*[a-z0-9_]$'
    THEN
      RETURN pg_catalog.jsonb_build_object('status', 'username_invalid');
    END IF;
    IF private.is_reserved_name(v_username) THEN
      RETURN pg_catalog.jsonb_build_object('status', 'username_not_allowed');
    END IF;
    IF private.lagos_date() < private.lagos_date(v_current.username_changed_at + interval '30 days') THEN
      RETURN pg_catalog.jsonb_build_object(
        'status', 'username_too_soon',
        'username_next_change_on', private.lagos_date(v_current.username_changed_at + interval '30 days')
      );
    END IF;
    IF EXISTS (SELECT 1 FROM app.members AS member WHERE member.username = v_username) THEN
      RETURN pg_catalog.jsonb_build_object('status', 'username_taken');
    END IF;
  END IF;

  IF v_display_name <> '' AND v_display_name IS DISTINCT FROM v_current.display_name THEN
    IF pg_catalog.length(v_display_name) > 80 OR NOT private.is_clean_text(v_display_name, false) THEN
      RETURN pg_catalog.jsonb_build_object('status', 'display_name_invalid');
    END IF;
    IF private.is_reserved_name(v_display_name) THEN
      RETURN pg_catalog.jsonb_build_object('status', 'display_name_not_allowed');
    END IF;
  END IF;

  IF v_bio <> '' AND (pg_catalog.length(v_bio) > 160 OR NOT private.is_clean_text(v_bio, true)) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'bio_invalid');
  END IF;

  IF v_home_city <> '' AND (pg_catalog.length(v_home_city) > 60 OR NOT private.is_clean_text(v_home_city, false)) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'home_city_invalid');
  END IF;

  BEGIN
    UPDATE app.members
    SET username = CASE WHEN v_username_changed THEN v_username ELSE username END,
        username_changed_at = CASE WHEN v_username_changed THEN pg_catalog.now() ELSE username_changed_at END,
        display_name = CASE WHEN p_display_name IS NULL THEN display_name ELSE NULLIF(v_display_name, '') END,
        bio = CASE WHEN p_bio IS NULL THEN bio ELSE NULLIF(v_bio, '') END,
        home_city = CASE WHEN p_home_city IS NULL THEN home_city ELSE NULLIF(v_home_city, '') END
    WHERE id = v_member;
  EXCEPTION
    -- Another member took the name between the check and the update.
    WHEN unique_violation THEN
      RETURN pg_catalog.jsonb_build_object('status', 'username_taken');
  END;

  IF p_interests IS NOT NULL THEN
    SELECT COALESCE(pg_catalog.array_agg(DISTINCT interest ORDER BY interest), '{}') INTO v_interests
    FROM unnest(p_interests) AS interest;
    UPDATE app.member_private SET interests = v_interests WHERE member_id = v_member;
  END IF;

  PERFORM private.log_event('profile_updated', pg_catalog.jsonb_build_object('username_changed', v_username_changed));

  RETURN pg_catalog.jsonb_build_object('status', 'updated', 'profile', private.own_settings(v_member));
END;
$function$;

-- FR-SET-01: the member's own profile and settings (see private.own_settings).
CREATE FUNCTION api.get_settings()
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid;
BEGIN
  v_member := private.require_member();
  RETURN private.own_settings(v_member);
END;
$function$;

REVOKE ALL ON FUNCTION
  private.own_settings(uuid),
  api.update_profile(text, text, text, text, text[]),
  api.get_settings()
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
  api.update_profile(text, text, text, text, text[]),
  api.get_settings()
TO authenticated;

COMMIT;
