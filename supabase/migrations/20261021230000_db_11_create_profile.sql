-- DB-11: api.create_profile and api.accept_rules (F-02 step 2; contracts.md §2 and §4).
-- Draft by Junior for Tolu, 2026-10-21.
BEGIN;

-- The keyed hash of a sign-in identity (the phone number in the beta), for age_refusals and the
-- tester list (DB-16): HMAC-SHA256 with one key kept in Vault as 'identity_key', over the digits
-- of the number, so it can't be reversed by trying every Nigerian number. The key can't simply
-- be rotated: every stored hash would have to be recomputed with the new key at the same time.
CREATE FUNCTION private.identity_hmac(p_identity text)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_key text;
  v_normalised text := pg_catalog.regexp_replace(COALESCE(p_identity, ''), '[^0-9]', '', 'g');
BEGIN
  IF pg_catalog.length(v_normalised) < 7 THEN
    RAISE EXCEPTION 'server error';
  END IF;

  SELECT secret.decrypted_secret INTO v_key
  FROM vault.decrypted_secrets AS secret
  WHERE secret.name = 'identity_key'
    AND pg_catalog.length(secret.decrypted_secret) BETWEEN 64 AND 256;
  IF v_key IS NULL THEN
    RAISE LOG 'identity_hmac: no usable identity_key in Vault';
    RAISE EXCEPTION 'server error';
  END IF;

  RETURN pg_catalog.encode(extensions.hmac(v_normalised, v_key, 'sha256'), 'hex');
END;
$function$;

-- Reserved usernames (FR-PROF-10, proposed): compared after removing dots and underscores and
-- folding look-alike digits (0 to o, 1 to l, 3 to e, 5 to s) and i to l, so 'n0w_team' and
-- 'now.team' are caught too. Staff add terms later through the admin console.
CREATE TABLE app.reserved_usernames (
  term text PRIMARY KEY CHECK (term ~ '^[a-z]{2,30}$')
);
ALTER TABLE app.reserved_usernames ENABLE ROW LEVEL SECURITY;
CREATE POLICY reserved_usernames_no_direct_api_access
  ON app.reserved_usernames
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.reserved_usernames FROM PUBLIC, anon, authenticated, service_role;

-- The first translate drops dots and underscores (no target characters); the second folds
-- 0→o, 1→l, 3→e, 5→s and i→l.
CREATE FUNCTION private.username_skeleton(p_username text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.translate(
    pg_catalog.translate(pg_catalog.lower(p_username), '._', ''),
    '0135i',
    'olesl'
  );
$function$;

INSERT INTO app.reserved_usernames (term)
SELECT private.username_skeleton(term)
FROM unnest(ARRAY[
  'now', 'nowteam', 'teamnow', 'nowapp', 'nowhq', 'nowofficial', 'officialnow', 'nowsupport',
  'nowhelp', 'nowadmin', 'nowstaff', 'nowmod', 'nowmods', 'nowsafety', 'nowlagos',
  'undeify', 'undeifyteam', 'undeifyhq', 'undeifyofficial',
  'admin', 'administrator', 'support', 'help', 'helpdesk', 'staff', 'team', 'moderator', 'mod',
  'mods', 'official', 'security', 'safety', 'system', 'root', 'api', 'null', 'undefined',
  'founder', 'founders'
]) AS reserved(term)
ON CONFLICT (term) DO NOTHING;

-- Each attempt counts against this limit, including failed ones: create_profile answers
-- invite, username and age problems with a result instead of an error, so the count commits.
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('create_profile', 10, 3600)
ON CONFLICT (action) DO NOTHING;

-- F-02 step 2. The caller has a live session but no profile yet. Returns
--   {"status": "created", "member_id": ...}
-- or one of these, without raising, so the attempt is still counted:
--   "exists", "under_18", "rules_changed", "invite_invalid", "username_invalid",
--   "username_not_allowed", "username_taken", "display_name_invalid".
-- Malformed input (dates, account type, interests) is "bad request".
CREATE FUNCTION api.create_profile(
  p_username text,
  p_display_name text,
  p_dob date,
  p_invite_code text,
  p_rules_version integer,
  p_account_type text,
  p_interests text[]
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user uuid;
  v_phone text;
  v_identity text;
  v_today date := private.lagos_date();
  v_username text := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_username, '')));
  v_display_name text := NULLIF(pg_catalog.btrim(COALESCE(p_display_name, '')), '');
  v_current_rules integer;
  v_require_invite boolean;
  v_invite_id uuid;
BEGIN
  v_user := private.require_session();
  PERFORM private.check_rate(v_user::text, 'create_profile');

  -- Malformed input: the app never sends these, so they are errors, not answers.
  IF p_dob IS NULL OR p_dob < DATE '1900-01-01' OR p_dob > v_today
    OR p_account_type IS NULL OR p_account_type NOT IN ('public', 'private')
    OR p_rules_version IS NULL
    OR (p_interests IS NOT NULL AND (
      pg_catalog.array_position(p_interests, NULL) IS NOT NULL
      OR NOT p_interests <@ ARRAY['eat', 'drinks', 'cafes', 'go_out', 'outdoors', 'free_or_cheap']
    ))
  THEN
    PERFORM private.bad_request();
  END IF;

  IF EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = v_user) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'exists');
  END IF;

  -- Under 18: refused, and remembered for 30 days against the phone number, because the
  -- login itself is deleted by the 7-day clean-up (EC-62, RV3-18). The date is never stored.
  SELECT login.phone INTO v_phone FROM auth.users AS login WHERE login.id = v_user;
  v_identity := private.identity_hmac(COALESCE(v_phone, v_user::text));

  IF EXISTS (
    SELECT 1 FROM app.age_refusals AS refusal
    WHERE refusal.identity_hmac = v_identity AND refusal.refused_until > pg_catalog.now()
  ) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'under_18');
  END IF;

  IF p_dob > (v_today - interval '18 years')::date THEN
    INSERT INTO app.age_refusals (identity_hmac, refused_until)
    VALUES (v_identity, pg_catalog.now() + interval '30 days')
    ON CONFLICT (identity_hmac) DO UPDATE SET refused_until = EXCLUDED.refused_until;
    RETURN pg_catalog.jsonb_build_object('status', 'under_18');
  END IF;

  -- The rules the member just read must be the current ones; the server's version is stored.
  SELECT (config.value #>> '{}')::integer INTO v_current_rules
  FROM app.app_config AS config WHERE config.key = 'rules_version';
  IF v_current_rules IS NULL THEN
    RAISE LOG 'create_profile: app_config.rules_version is missing';
    RAISE EXCEPTION 'server error';
  END IF;
  IF p_rules_version IS DISTINCT FROM v_current_rules THEN
    RETURN pg_catalog.jsonb_build_object('status', 'rules_changed', 'rules_version', v_current_rules);
  END IF;

  -- Username: FR-PROF-01's shape, then reserved words and their look-alikes (FR-PROF-10).
  IF pg_catalog.length(v_username) NOT BETWEEN 2 AND 30
    OR v_username !~ '^[a-z0-9_](?:[a-z0-9_]|\.(?!\.))*[a-z0-9_]$'
  THEN
    RETURN pg_catalog.jsonb_build_object('status', 'username_invalid');
  END IF;
  IF EXISTS (
    SELECT 1 FROM app.reserved_usernames AS reserved
    WHERE reserved.term = private.username_skeleton(v_username)
  ) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'username_not_allowed');
  END IF;
  IF EXISTS (SELECT 1 FROM app.members AS member WHERE member.username = v_username) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'username_taken');
  END IF;

  IF v_display_name IS NOT NULL AND (
    pg_catalog.length(v_display_name) > 80 OR NOT private.is_clean_text(v_display_name, false)
  ) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'display_name_invalid');
  END IF;

  -- Invite code while app_config.require_invite is on (the beta). The invite records the
  -- inviter, which is the invite group moderators see (FR-TEAM-04).
  SELECT COALESCE((config.value #>> '{}')::boolean, true) INTO v_require_invite
  FROM app.app_config AS config WHERE config.key = 'require_invite';
  IF COALESCE(v_require_invite, true) THEN
    SELECT invite.id INTO v_invite_id
    FROM app.invites AS invite
    WHERE invite.code = p_invite_code
      AND invite.used_at IS NULL
      AND NOT invite.revoked
      AND invite.expires_at > pg_catalog.now()
    FOR UPDATE;
    IF v_invite_id IS NULL THEN
      RETURN pg_catalog.jsonb_build_object('status', 'invite_invalid');
    END IF;
  END IF;

  BEGIN
    INSERT INTO app.members (id, username, display_name, is_private)
    VALUES (v_user, v_username, v_display_name, p_account_type = 'private');
  EXCEPTION
    WHEN unique_violation THEN
      -- Another sign-up took the name between the check and the insert.
      RETURN pg_catalog.jsonb_build_object('status', 'username_taken');
  END;

  INSERT INTO app.member_private (member_id, is_18_plus, rules_version, interests)
  VALUES (v_user, true, v_current_rules, COALESCE(p_interests, '{}'));

  IF v_invite_id IS NOT NULL THEN
    UPDATE app.invites SET used_by = v_user, used_at = pg_catalog.now() WHERE id = v_invite_id;
  END IF;

  PERFORM private.log_event(
    'profile_created',
    pg_catalog.jsonb_build_object('invited', v_invite_id IS NOT NULL, 'private', p_account_type = 'private')
  );

  RETURN pg_catalog.jsonb_build_object('status', 'created', 'member_id', v_user);
END;
$function$;

-- A member whose accepted rules are older than the current version accepts the new ones. The
-- one api function such a member may call (require_member answers everything else with
-- "rules"). Returns {"status": "accepted"} or {"status": "rules_changed", "rules_version": n}
-- when the rules moved on while they were reading.
CREATE FUNCTION api.accept_rules(p_rules_version integer)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user uuid;
  v_current_rules integer;
BEGIN
  v_user := private.require_session();

  IF NOT EXISTS (
    SELECT 1 FROM app.members AS member
    JOIN app.member_private AS details ON details.member_id = member.id
    WHERE member.id = v_user AND member.status = 'active'
  ) THEN
    PERFORM private.not_found();
  END IF;

  SELECT (config.value #>> '{}')::integer INTO v_current_rules
  FROM app.app_config AS config WHERE config.key = 'rules_version';
  IF v_current_rules IS NULL THEN
    RAISE LOG 'accept_rules: app_config.rules_version is missing';
    RAISE EXCEPTION 'server error';
  END IF;

  IF p_rules_version IS DISTINCT FROM v_current_rules THEN
    RETURN pg_catalog.jsonb_build_object('status', 'rules_changed', 'rules_version', v_current_rules);
  END IF;

  UPDATE app.member_private SET rules_version = v_current_rules WHERE member_id = v_user;
  RETURN pg_catalog.jsonb_build_object('status', 'accepted');
END;
$function$;

REVOKE ALL ON FUNCTION
  private.identity_hmac(text),
  private.username_skeleton(text),
  api.create_profile(text, text, date, text, integer, text, text[]),
  api.accept_rules(integer)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
  api.create_profile(text, text, date, text, integer, text, text[]),
  api.accept_rules(integer)
TO authenticated;

-- The identity key, made inside the database so its value never appears in Git or the
-- migration history. DB-16's tester script hashes numbers through private.identity_hmac, so the
-- key never has to leave the database.
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM vault.secrets AS secret WHERE secret.name = 'identity_key') THEN
    PERFORM vault.create_secret(
      pg_catalog.encode(extensions.gen_random_bytes(32), 'hex'),
      'identity_key',
      'NOW keyed hash of sign-in identities (DB-11, age_refusals; DB-16, beta_testers)'
    );
  END IF;
END;
$do$;

COMMIT;
