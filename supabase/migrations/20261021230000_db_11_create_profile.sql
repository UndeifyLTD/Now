-- DB-11: api.create_profile and api.accept_rules (F-02 step 2; contracts.md §2 and §4).
-- Drafted by Junior for Tolu, 2026-10-21; security review findings folded in.
BEGIN;

-- The keyed hash of a phone number, for age_refusals and the tester list (DB-16): HMAC-SHA256
-- with one key kept in Vault as 'identity_key', over 'phone:' and the number in E.164 digits
-- (Supabase Auth stores it without the '+'), so it can't be reversed by trying every number.
-- Anything that isn't a canonical number is refused, never quietly changed. The key never
-- rotates: rotating it means recomputing every stored hash with the new key in one transaction
-- (a founder runbook step, not a routine rotation). Callers pass numbers as parameters, never
-- inline, so pgaudit's statement log can't capture them.
CREATE FUNCTION private.identity_hmac(p_phone text)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_key text;
  v_digits text := pg_catalog.ltrim(COALESCE(p_phone, ''), '+');
BEGIN
  IF v_digits !~ '^[1-9][0-9]{7,14}$' THEN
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

  RETURN pg_catalog.encode(extensions.hmac('phone:' || v_digits, v_key, 'sha256'), 'hex');
END;
$function$;

-- Reserved names (FR-PROF-10, accepted by Tolu 2026-10-21). Names are compared by their
-- "skeleton": lower case, dots and underscores removed, look-alike digits folded
-- (0→o 1→l 2→z 3→e 4→a 5→s 6→g 7→t 8→b 9→g, i→l), then vv→w, rn→m and cl→d.
-- 'exact' terms block a name whose skeleton equals them; 'contains' terms (brand stems) block
-- any name or display name that contains them. Staff add terms later through the admin console.
CREATE FUNCTION private.username_skeleton(p_name text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.replace(pg_catalog.replace(pg_catalog.replace(
    pg_catalog.translate(
      pg_catalog.translate(pg_catalog.lower(p_name), '._ ', ''),
      '0123456789i',
      'olzeasgtbgl'
    ),
    'vv', 'w'), 'rn', 'm'), 'cl', 'd');
$function$;

CREATE TABLE app.reserved_usernames (
  term text PRIMARY KEY CHECK (term ~ '^[a-z]{2,30}$'),
  match text NOT NULL DEFAULT 'exact' CHECK (match IN ('exact', 'contains'))
);
ALTER TABLE app.reserved_usernames ENABLE ROW LEVEL SECURITY;
CREATE POLICY reserved_usernames_no_direct_api_access
  ON app.reserved_usernames
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.reserved_usernames FROM PUBLIC, anon, authenticated, service_role;

INSERT INTO app.reserved_usernames (term, match)
SELECT private.username_skeleton(term), 'exact'
FROM unnest(ARRAY[
  'now', 'nowapp', 'nowlagos', 'admin', 'administrator', 'support', 'help', 'helpdesk', 'staff',
  'team', 'mod', 'mods', 'official', 'security', 'safety', 'system', 'root', 'api', 'null',
  'undefined', 'founder', 'founders'
]) AS reserved(term)
UNION
SELECT private.username_skeleton(term), 'contains'
FROM unnest(ARRAY[
  'undeify', 'nowteam', 'teamnow', 'nowstaff', 'nowsupport', 'nowhelp', 'nowofficial',
  'officialnow', 'nowadmin', 'nowmod', 'nowsafety', 'nowhq', 'moderator'
]) AS reserved(term)
ON CONFLICT (term) DO NOTHING;

-- True when a username or display name is reserved, or could pass for the NOW team.
CREATE FUNCTION private.is_reserved_name(p_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT EXISTS (
    SELECT 1
    FROM app.reserved_usernames AS reserved
    WHERE (reserved.match = 'exact' AND reserved.term = private.username_skeleton(p_name))
       OR (reserved.match = 'contains' AND pg_catalog.strpos(private.username_skeleton(p_name), reserved.term) > 0)
  )
  -- Check marks and similar badges in a name pretend to be verification.
  OR p_name ~ '[☑✅✓✔✖™®\U0001F5F8]';
$function$;

-- Each attempt counts against this limit, including failed ones: create_profile answers
-- invite, username and age problems with a status instead of an error, so the count commits.
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('create_profile', 10, 3600)
ON CONFLICT (action) DO NOTHING;

-- F-02 step 2. The caller has a live session but no profile yet. Returns
--   {"status": "created", "member_id": ...}
-- or one of these, without raising, so the attempt is still counted:
--   "exists", "under_18", "rules_changed", "invite_invalid", "username_invalid",
--   "username_not_allowed", "username_taken", "display_name_invalid", "display_name_not_allowed".
-- Before anything is counted: "signups_closed" while sign-ups are off or the app is read-only.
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
  v_config jsonb;
  v_today date := private.lagos_date();
  v_username text := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_username, '')));
  v_display_name text := NULLIF(pg_catalog.btrim(COALESCE(p_display_name, '')), '');
  v_interests text[];
  v_current_rules integer;
  v_invite_id uuid;
  v_constraint text;
BEGIN
  v_user := private.require_session();

  -- The incident switches (NOW's sign-up and read-only switches; sign-ups also stay off until
  -- the SMS cap is set, as get_app_config reports them). Answered before counting.
  v_config := api.get_app_config();
  IF (v_config ->> 'signups_enabled') IS DISTINCT FROM 'true'
    OR (v_config ->> 'read_only') IS DISTINCT FROM 'false'
  THEN
    RETURN pg_catalog.jsonb_build_object('status', 'signups_closed');
  END IF;

  -- The beta is phone-only: a login without a number can't be checked against refusals.
  -- Locking the login's row also puts two simultaneous calls from one login in order.
  SELECT login.phone INTO v_phone FROM auth.users AS login WHERE login.id = v_user FOR UPDATE;
  IF v_phone IS NULL OR v_phone = '' THEN
    PERFORM private.signed_out();
  END IF;

  PERFORM private.check_rate(v_user::text, 'create_profile');

  -- Malformed input: the app never sends these, so they are errors, not answers.
  IF p_dob IS NULL OR p_dob < DATE '1900-01-01' OR p_dob > v_today
    OR p_account_type IS NULL OR p_account_type NOT IN ('public', 'private')
    OR p_rules_version IS NULL
    OR pg_catalog.cardinality(COALESCE(p_interests, '{}')) > 6
    OR pg_catalog.array_position(COALESCE(p_interests, '{}'), NULL) IS NOT NULL
    OR NOT COALESCE(p_interests, '{}') <@ ARRAY['eat', 'drinks', 'cafes', 'go_out', 'outdoors', 'free_or_cheap']
  THEN
    PERFORM private.bad_request();
  END IF;
  SELECT COALESCE(pg_catalog.array_agg(DISTINCT interest), '{}') INTO v_interests
  FROM unnest(COALESCE(p_interests, '{}')) AS interest;

  IF EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = v_user) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'exists');
  END IF;

  -- Under 18: refused, and remembered for 30 days against the phone number, because the
  -- login itself is deleted by the 7-day clean-up (EC-62, RV3-18). The date is never stored.
  v_identity := private.identity_hmac(v_phone);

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
  IF private.is_reserved_name(v_username) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'username_not_allowed');
  END IF;
  IF EXISTS (SELECT 1 FROM app.members AS member WHERE member.username = v_username) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'username_taken');
  END IF;

  IF v_display_name IS NOT NULL THEN
    IF pg_catalog.length(v_display_name) > 80 OR NOT private.is_clean_text(v_display_name, false) THEN
      RETURN pg_catalog.jsonb_build_object('status', 'display_name_invalid');
    END IF;
    IF private.is_reserved_name(v_display_name) THEN
      RETURN pg_catalog.jsonb_build_object('status', 'display_name_not_allowed');
    END IF;
  END IF;

  -- Invite code while app_config.require_invite is on (the beta): unused, not revoked, not
  -- expired, from an inviter who is still active (or a staff invite with no inviter). The
  -- inviter is the invite group moderators see (FR-TEAM-04).
  IF (v_config ->> 'require_invite') IS DISTINCT FROM 'false' THEN
    SELECT invite.id INTO v_invite_id
    FROM app.invites AS invite
    LEFT JOIN app.members AS inviter ON inviter.id = invite.inviter_id
    WHERE invite.code = p_invite_code
      AND invite.used_at IS NULL
      AND NOT invite.revoked
      AND invite.expires_at > pg_catalog.now()
      AND (invite.inviter_id IS NULL OR inviter.status = 'active')
    FOR UPDATE OF invite;
    IF v_invite_id IS NULL THEN
      RETURN pg_catalog.jsonb_build_object('status', 'invite_invalid');
    END IF;
  END IF;

  BEGIN
    INSERT INTO app.members (id, username, display_name, is_private)
    VALUES (v_user, v_username, v_display_name, p_account_type = 'private');
  EXCEPTION
    WHEN unique_violation THEN
      GET STACKED DIAGNOSTICS v_constraint = CONSTRAINT_NAME;
      IF v_constraint = 'members_pkey' THEN
        RETURN pg_catalog.jsonb_build_object('status', 'exists');
      END IF;
      -- Another sign-up took the name between the check and the insert.
      RETURN pg_catalog.jsonb_build_object('status', 'username_taken');
  END;

  INSERT INTO app.member_private (member_id, is_18_plus, rules_version, interests)
  VALUES (v_user, true, v_current_rules, v_interests);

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

-- A member whose accepted rules are older than the current version accepts the new ones.
-- require_member answers a member on old rules with "rules"; this function skips that check
-- (as do the own-account exits DB-14 adds, such as deleting the account). Returns
-- {"status": "accepted"} or {"status": "rules_changed", "rules_version": n} when the rules moved
-- on while they were reading. The same answers as require_member for a missing profile or a
-- banned or deleting member.
CREATE FUNCTION api.accept_rules(p_rules_version integer)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user uuid;
  v_status text;
  v_current_rules integer;
BEGIN
  v_user := private.require_session();

  SELECT member.status INTO v_status
  FROM app.members AS member
  JOIN app.member_private AS details ON details.member_id = member.id
  WHERE member.id = v_user;
  IF NOT FOUND THEN
    RAISE SQLSTATE 'PT403' USING MESSAGE = 'profile required';
  END IF;
  IF v_status IS DISTINCT FROM 'active' THEN
    PERFORM private.signed_out();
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

  UPDATE app.member_private
  SET rules_version = v_current_rules
  WHERE member_id = v_user AND rules_version IS DISTINCT FROM v_current_rules;
  RETURN pg_catalog.jsonb_build_object('status', 'accepted');
END;
$function$;

REVOKE ALL ON FUNCTION
  private.identity_hmac(text),
  private.username_skeleton(text),
  private.is_reserved_name(text),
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
      'NOW keyed hash of phone numbers (DB-11, age_refusals; DB-16, beta_testers)'
    );
  END IF;
END;
$do$;

COMMIT;
