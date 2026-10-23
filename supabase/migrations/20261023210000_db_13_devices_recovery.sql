-- DB-13: devices and recovery (system architecture F-02 steps 5 and 6, accepted with A.10;
-- FR-AUTH-08, FR-AUTH-09, FR-AUTH-18, FR-AUTH-19, NFR-SEC-12, RV3-07). After sign-in the app
-- registers its install with the session, and every member call refuses a session that hasn't, so
-- the step can't be skipped; a sign-in from an install the member hasn't used before is a security
-- message to their other phones and their recovery email. A member can log out of every device. A
-- recovery email is added through our own function, which answers the same whether or not another
-- account holds the address and tells that account's owner instead, and is kept encrypted. A phone
-- number changes only through the sign-in-code functions, once both codes are checked. Emails wait
-- in a queue the `jobs` function drains. Drafted by Claude for Tolu, 2026-10-23.
BEGIN;

-- 30 device registrations an hour; 5 recovery-email requests a day per member and 3 per address
-- (so nobody can flood an inbox through many accounts; DB-13 review M1); 20 link confirmations a
-- day (M3); 3 phone changes a day (M2) (proposed, Tolu to confirm).
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES
  ('register_device', 30, 3600),
  ('recovery_email', 5, 86400),
  ('recovery_email_target', 3, 86400),
  ('recovery_email_confirm', 20, 86400),
  ('change_phone', 3, 86400)
ON CONFLICT (action) DO NOTHING;

-- Two keys, made inside the database so their values never appear in Git or the migration
-- history: one for keyed hashes of install IDs and email addresses, one to encrypt the addresses.
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM vault.secrets AS secret WHERE secret.name = 'account_key') THEN
    PERFORM vault.create_secret(
      pg_catalog.encode(extensions.gen_random_bytes(32), 'hex'), 'account_key',
      'NOW keyed hash of install IDs and recovery email addresses (DB-13)'
    );
  END IF;
  IF NOT EXISTS (SELECT 1 FROM vault.secrets AS secret WHERE secret.name = 'recovery_email_key') THEN
    PERFORM vault.create_secret(
      pg_catalog.encode(extensions.gen_random_bytes(32), 'hex'), 'recovery_email_key',
      'NOW encryption of recovery email addresses at rest (DB-13)'
    );
  END IF;
END;
$do$;

-- A keyed hash under account_key, with a prefix saying what it is ('install:', 'email:').
CREATE FUNCTION private.account_hmac(p_value text)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_key text;
BEGIN
  SELECT secret.decrypted_secret INTO v_key
  FROM vault.decrypted_secrets AS secret
  WHERE secret.name = 'account_key' AND pg_catalog.length(secret.decrypted_secret) BETWEEN 64 AND 256;
  IF v_key IS NULL OR p_value IS NULL THEN
    RAISE LOG 'account_hmac: no usable account_key in Vault, or nothing to hash';
    RAISE EXCEPTION 'server error';
  END IF;
  RETURN pg_catalog.encode(extensions.hmac(p_value, v_key, 'sha256'), 'hex');
END;
$function$;

CREATE FUNCTION private.recovery_email_key()
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_key text;
BEGIN
  SELECT secret.decrypted_secret INTO v_key
  FROM vault.decrypted_secrets AS secret
  WHERE secret.name = 'recovery_email_key' AND pg_catalog.length(secret.decrypted_secret) BETWEEN 64 AND 256;
  IF v_key IS NULL THEN
    RAISE LOG 'recovery_email_key: no usable key in Vault';
    RAISE EXCEPTION 'server error';
  END IF;
  RETURN v_key;
END;
$function$;

-- The install each session registered (F-02 step 5): gone with the session.
CREATE TABLE app.devices (
  session_id uuid PRIMARY KEY REFERENCES auth.sessions (id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  install_hash text NOT NULL CHECK (install_hash ~ '^[0-9a-f]{64}$'),
  registered_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);
CREATE INDEX devices_member_idx ON app.devices (member_id);

-- Installs a member has signed in from, to tell a new one from a known one (FR-AUTH-18).
CREATE TABLE app.known_installs (
  member_id uuid NOT NULL REFERENCES auth.users (id) ON DELETE CASCADE,
  install_hash text NOT NULL CHECK (install_hash ~ '^[0-9a-f]{64}$'),
  first_seen_on date NOT NULL,
  last_seen_on date NOT NULL,
  PRIMARY KEY (member_id, install_hash)
);

-- A member's verified recovery email (FR-AUTH-19), encrypted; email_hmac finds an address without
-- decrypting anything, and one address belongs to one account.
CREATE TABLE app.recovery_emails (
  member_id uuid PRIMARY KEY REFERENCES app.members (id) ON DELETE CASCADE,
  email_cipher bytea NOT NULL,
  email_hmac text NOT NULL UNIQUE CHECK (email_hmac ~ '^[0-9a-f]{64}$'),
  verified_on date NOT NULL
);

-- An address waiting to be verified. The token is made when the email is sent, and only its hash
-- is kept; a request lasts 24 hours.
CREATE TABLE app.recovery_email_requests (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  email_cipher bytea NOT NULL,
  email_hmac text NOT NULL CHECK (email_hmac ~ '^[0-9a-f]{64}$'),
  token_hash text CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  expires_at timestamptz NOT NULL DEFAULT pg_catalog.now() + interval '24 hours',
  used_at timestamptz
);
CREATE INDEX recovery_email_requests_member_idx ON app.recovery_email_requests (member_id, created_at);

-- Emails to send, a row first like notifications. Kinds:
--   verify_recovery_email   to the address being added, with the verification link
--   recovery_email_in_use   to the owner of an address someone else tried to add (RV3-07)
--   new_sign_in, phone_changed, recovery_email_changed   to the member's recovery email (security)
--   recovery_email_change_started   to the current address as soon as a new one is asked for, so
--                           its owner can act before the swap (DB-13 review M4)
-- ref is the request for the first, otherwise nothing. Kept 30 days.
CREATE TABLE app.email_jobs (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  kind text NOT NULL CHECK (kind IN (
    'verify_recovery_email', 'recovery_email_in_use', 'new_sign_in', 'phone_changed', 'recovery_email_changed',
    'recovery_email_change_started'
  )),
  member_id uuid REFERENCES app.members (id) ON DELETE CASCADE,
  request_id uuid REFERENCES app.recovery_email_requests (id) ON DELETE CASCADE,
  -- For recovery_email_changed: the old address, which is told too.
  to_cipher bytea,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  sent_at timestamptz
);

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['devices', 'known_installs', 'recovery_emails', 'recovery_email_requests', 'email_jobs'] LOOP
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

SELECT pgmq.create('email');
ALTER TABLE pgmq.q_email ENABLE ROW LEVEL SECURITY;
ALTER TABLE pgmq.a_email ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA pgmq FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA pgmq FROM PUBLIC, anon, authenticated, service_role;

-- Queues an email; a security notice only for a member with a recovery email.
CREATE FUNCTION private.queue_email(p_kind text, p_member uuid, p_request uuid DEFAULT NULL, p_to_cipher bytea DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_id uuid;
BEGIN
  IF p_kind IN ('new_sign_in', 'phone_changed', 'recovery_email_change_started')
    AND NOT EXISTS (SELECT 1 FROM app.recovery_emails AS email WHERE email.member_id = p_member)
  THEN
    RETURN;
  END IF;
  INSERT INTO app.email_jobs (kind, member_id, request_id, to_cipher) VALUES (p_kind, p_member, p_request, p_to_cipher)
  RETURNING id INTO v_id;
  PERFORM pgmq.send('email', pg_catalog.jsonb_build_object('email', v_id), 0);
END;
$function$;

-- "device required" (PT403): the app registers its install, then retries.
CREATE FUNCTION private.device_required()
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RAISE SQLSTATE 'PT403' USING MESSAGE = 'device required';
END;
$function$;

-- DB-04's require_member, with one more check at the end (DB-13, A.10): the session must have
-- registered its install. Unchanged otherwise.
CREATE OR REPLACE FUNCTION private.require_member()
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid;
  v_status text;
  v_accepted integer;
  v_current integer;
BEGIN
  v_member := private.require_session();

  SELECT member.status, details.rules_version
  INTO v_status, v_accepted
  FROM app.members AS member
  JOIN app.member_private AS details ON details.member_id = member.id
  WHERE member.id = v_member;

  IF NOT FOUND THEN
    PERFORM private.profile_required();
  END IF;

  IF v_status IS DISTINCT FROM 'active' THEN
    PERFORM private.signed_out();
  END IF;

  SELECT (config.value #>> '{}')::integer
  INTO v_current
  FROM app.app_config AS config
  WHERE config.key = 'rules_version';

  IF v_current IS NULL THEN
    RAISE LOG 'require_member: app_config.rules_version is missing';
    RAISE EXCEPTION 'server error';
  END IF;

  IF v_accepted IS DISTINCT FROM v_current THEN
    PERFORM private.rules_required();
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM app.devices AS device
    WHERE device.session_id = NULLIF(auth.jwt() ->> 'session_id', '')::uuid AND device.member_id = v_member
  ) THEN
    PERFORM private.device_required();
  END IF;

  RETURN v_member;
END;
$function$;

-- Registers this phone's install with the session, right after sign-in (F-02 step 5). p_install_id
-- is the app's own random ID for the install, kept only as a keyed hash. A session belongs to one
-- install: registering it again with another is a bad request. The first sign-in from an install
-- the member hasn't used before, when they have used another, is a security message to their
-- phones and recovery email (FR-AUTH-18). Needs a live session and an active profile, but not the
-- registration it makes. {"status": "registered", "new_device": true | false}.
CREATE FUNCTION api.register_device(p_install_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_session();
  v_session uuid := NULLIF(auth.jwt() ->> 'session_id', '')::uuid;
  v_status text;
  v_hash text;
  v_existing text;
  v_new boolean := false;
BEGIN
  SELECT member.status INTO v_status FROM app.members AS member WHERE member.id = v_member;
  IF NOT FOUND THEN
    PERFORM private.profile_required();
  END IF;
  IF v_status IS DISTINCT FROM 'active' THEN
    PERFORM private.signed_out();
  END IF;
  IF p_install_id IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  PERFORM private.check_rate(v_member::text, 'register_device');
  v_hash := private.account_hmac('install:' || p_install_id::text);

  SELECT device.install_hash INTO v_existing FROM app.devices AS device WHERE device.session_id = v_session;
  IF v_existing IS NOT NULL THEN
    IF v_existing <> v_hash THEN
      PERFORM private.bad_request();
    END IF;
    RETURN pg_catalog.jsonb_build_object('status', 'registered', 'new_device', false);
  END IF;
  INSERT INTO app.devices (session_id, member_id, install_hash) VALUES (v_session, v_member, v_hash)
  ON CONFLICT (session_id) DO NOTHING;
  IF NOT FOUND THEN
    -- Registered by a call at the same moment (DB-13 review L6).
    IF (SELECT device.install_hash FROM app.devices AS device WHERE device.session_id = v_session) <> v_hash THEN
      PERFORM private.bad_request();
    END IF;
    RETURN pg_catalog.jsonb_build_object('status', 'registered', 'new_device', false);
  END IF;

  -- One registration at a time per member, so two sign-ins at once agree on what is new.
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('known_installs:' || v_member::text, 0));
  IF NOT EXISTS (SELECT 1 FROM app.known_installs AS install WHERE install.member_id = v_member AND install.install_hash = v_hash) THEN
    v_new := EXISTS (SELECT 1 FROM app.known_installs AS install WHERE install.member_id = v_member);
    INSERT INTO app.known_installs (member_id, install_hash, first_seen_on, last_seen_on)
    VALUES (v_member, v_hash, private.lagos_date(), private.lagos_date());
    IF v_new THEN
      PERFORM private.notify(v_member, 'new_sign_in', NULL);
      PERFORM private.queue_email('new_sign_in', v_member);
    END IF;
  ELSE
    UPDATE app.known_installs SET last_seen_on = private.lagos_date()
    WHERE member_id = v_member AND install_hash = v_hash;
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'registered', 'new_device', v_new);
END;
$function$;

-- "Log out of all devices" (FR-AUTH-08): every session of the member ends at once, this one too,
-- because each API call checks the session (AD-21); their phones' push tokens go too, so no phone
-- keeps getting their pushes (DB-44 review L1). Logged all_sessions_revoked, and each token
-- push_token_removed. It takes access away, so it needs only a live session: it works while the
-- app is read-only, before the install is registered and before new rules are accepted (DB-13
-- review L1). {"status": "signed_out"}.
CREATE FUNCTION api.log_out_all_devices()
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_session();
BEGIN
  PERFORM private.end_all_sessions(v_member);
  RETURN pg_catalog.jsonb_build_object('status', 'signed_out');
END;
$function$;

-- Ends every session of a member and removes their push tokens, logged. For log_out_all_devices,
-- and for staff, a ban and an account deletion (DB-14, DB-61). Returns how many sessions ended.
CREATE FUNCTION private.end_all_sessions(p_member uuid)
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_count integer;
  v_device record;
BEGIN
  DELETE FROM auth.sessions AS session WHERE session.user_id = p_member;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  FOR v_device IN DELETE FROM app.push_tokens WHERE member_id = p_member RETURNING id LOOP
    PERFORM private.log_revocation('push_token_removed', ARRAY[p_member, v_device.id]);
  END LOOP;
  PERFORM private.log_revocation('all_sessions_revoked', ARRAY[p_member]);
  RETURN v_count;
END;
$function$;

-- A plausible email address, lower-cased and trimmed, or null.
CREATE FUNCTION private.clean_email(p_email text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT CASE
    WHEN pg_catalog.length(p_email) <= 254
      AND pg_catalog.lower(pg_catalog.btrim(p_email)) ~ '^[a-z0-9._%+-]{1,64}@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,24}$'
    THEN pg_catalog.lower(pg_catalog.btrim(p_email))
  END;
$function$;

-- Adds a recovery email (FR-AUTH-19, F-02 step 6). The answer is the same whatever happens, so no
-- one can learn whether an address uses NOW (RV3-07, NFR-SEC-12): if the address is another
-- account's recovery email, that account's owner is told someone tried to add it; if it's
-- already the member's own, nothing is sent; otherwise a verification link goes to it, and the
-- address becomes theirs only once they open it (confirm_recovery_email). Never Supabase's own
-- email change, which would answer "email exists". {"status": "check_your_email"} or read_only;
-- an address that isn't one is a bad request.
CREATE FUNCTION api.add_recovery_email(p_email text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_email text := private.clean_email(p_email);
  v_hash text;
  v_owner uuid;
  v_request uuid;
BEGIN
  IF v_email IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  PERFORM private.check_rate(v_member::text, 'recovery_email');
  v_hash := private.account_hmac('email:' || v_email);
  -- Counted for the address whatever happens next, so the answer stays the same (review M1).
  PERFORM private.check_rate(v_hash, 'recovery_email_target');
  SELECT email.member_id INTO v_owner FROM app.recovery_emails AS email WHERE email.email_hmac = v_hash;
  IF v_owner IS NOT NULL AND v_owner <> v_member THEN
    PERFORM private.queue_email('recovery_email_in_use', v_owner);
  ELSIF v_owner IS NULL THEN
    -- A newer request replaces the member's open ones.
    UPDATE app.recovery_email_requests SET used_at = pg_catalog.now()
    WHERE member_id = v_member AND used_at IS NULL;
    INSERT INTO app.recovery_email_requests (member_id, email_cipher, email_hmac)
    VALUES (v_member, extensions.pgp_sym_encrypt(v_email, private.recovery_email_key()), v_hash)
    RETURNING id INTO v_request;
    PERFORM private.queue_email('verify_recovery_email', v_member, v_request);
    -- The current address hears of it now, before any swap (review M4).
    PERFORM private.queue_email('recovery_email_change_started', v_member);
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'check_your_email');
END;
$function$;

-- The member opened the link in the verification email (the app passes its token). The address
-- becomes their recovery email, replacing any earlier one; the old address is told, and their
-- phones get a security message (logged recovery_email_changed). A token that is wrong, used,
-- older than 24 hours or someone else's, or an address that another account verified meanwhile,
-- gets {"status": "invalid"}; otherwise {"status": "verified"}.
CREATE FUNCTION api.confirm_recovery_email(p_token text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_request app.recovery_email_requests%ROWTYPE;
  v_old app.recovery_emails%ROWTYPE;
BEGIN
  IF p_token IS NULL OR p_token !~ '^[0-9a-f]{64}$' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'invalid');
  END IF;
  PERFORM private.check_rate(v_member::text, 'recovery_email_confirm');
  SELECT * INTO v_request FROM app.recovery_email_requests AS request
  WHERE request.token_hash = pg_catalog.encode(extensions.digest(p_token, 'sha256'), 'hex')
  FOR UPDATE;
  IF v_request.id IS NULL OR v_request.member_id <> v_member OR v_request.used_at IS NOT NULL
    OR v_request.expires_at < pg_catalog.now()
    OR EXISTS (SELECT 1 FROM app.recovery_emails AS email WHERE email.email_hmac = v_request.email_hmac AND email.member_id <> v_member)
  THEN
    RETURN pg_catalog.jsonb_build_object('status', 'invalid');
  END IF;
  UPDATE app.recovery_email_requests SET used_at = pg_catalog.now() WHERE id = v_request.id;
  SELECT * INTO v_old FROM app.recovery_emails AS email WHERE email.member_id = v_member FOR UPDATE;
  BEGIN
    INSERT INTO app.recovery_emails (member_id, email_cipher, email_hmac, verified_on)
    VALUES (v_member, v_request.email_cipher, v_request.email_hmac, private.lagos_date())
    ON CONFLICT (member_id) DO UPDATE
    SET email_cipher = EXCLUDED.email_cipher, email_hmac = EXCLUDED.email_hmac, verified_on = EXCLUDED.verified_on;
  EXCEPTION
    WHEN unique_violation THEN
      -- Another account verified the same address at the same moment (review L5).
      RETURN pg_catalog.jsonb_build_object('status', 'invalid');
  END;
  IF v_old.member_id IS NOT NULL AND v_old.email_hmac <> v_request.email_hmac THEN
    PERFORM private.log_revocation('recovery_email_changed', ARRAY[v_member]);
    PERFORM private.notify(v_member, 'recovery_email_changed', NULL);
    PERFORM private.queue_email('recovery_email_changed', v_member, NULL, v_old.email_cipher);
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'verified');
END;
$function$;

-- For the sign-in-code functions (decision 0012), with the service key, only after they have
-- checked a fresh code to the member's current number and then one to the new number (FR-AUTH-18).
-- The database can't see the codes, so the caller must take p_member from the checked code's own
-- attempt, never from the request (BE-03 tests this; DB-13 review M2). 3 a day.
-- The new number must be a canonical E.164 number no other login holds; otherwise
-- {"status": "unavailable"}, and the caller tells the person the same as for any other failure
-- (NFR-SEC-12). Changed: logged phone_changed, a security message to the member's phones and
-- recovery email; sessions stay. {"status": "changed"}.
CREATE FUNCTION admin_api.change_phone(p_member uuid, p_new_phone text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_phone text := pg_catalog.ltrim(COALESCE(p_new_phone, ''), '+');
BEGIN
  IF p_member IS NULL OR v_phone !~ '^[1-9][0-9]{7,14}$' THEN
    PERFORM private.bad_request();
  END IF;
  PERFORM private.check_rate(p_member::text, 'change_phone');
  PERFORM 1 FROM auth.users AS login WHERE login.id = p_member FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = p_member AND member.status = 'active') THEN
    RETURN pg_catalog.jsonb_build_object('status', 'unavailable');
  END IF;
  IF EXISTS (SELECT 1 FROM auth.users AS login WHERE login.phone = v_phone AND login.id <> p_member) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'unavailable');
  END IF;
  UPDATE auth.users SET phone = v_phone, phone_confirmed_at = pg_catalog.now(), updated_at = pg_catalog.now()
  WHERE id = p_member;
  -- Supabase Auth's phone identity carries the number too (DB-13 review M2).
  UPDATE auth.identities
  SET identity_data = identity_data || pg_catalog.jsonb_build_object('phone', v_phone), updated_at = pg_catalog.now()
  WHERE user_id = p_member AND provider = 'phone';
  PERFORM private.log_revocation('phone_changed', ARRAY[p_member]);
  PERFORM private.notify(p_member, 'phone_changed', NULL);
  PERFORM private.queue_email('phone_changed', p_member);
  RETURN pg_catalog.jsonb_build_object('status', 'changed');
END;
$function$;

-- For the `jobs` function (BE-05 sends), with the service key: up to p_limit emails, each hidden
-- from other runs for 60 seconds. Each: the queue message, the kind, the address (decrypted here,
-- never stored in the clear) and, for a verification, a new single-use token whose hash replaces
-- any earlier one, so a link from a retried send is the only one that works. An email whose
-- member or request is gone, or whose request is used or expired, is dropped.
-- [{message, kind, to, token}].
CREATE FUNCTION admin_api.claim_emails(p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_message record;
  v_job app.email_jobs%ROWTYPE;
  v_to bytea;
  v_token text;
  v_address text;
  v_result jsonb := '[]'::jsonb;
BEGIN
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
    PERFORM private.bad_request();
  END IF;
  FOR v_message IN SELECT message.msg_id, message.read_ct, message.message FROM pgmq.read('email', 60, p_limit) AS message LOOP
    IF v_message.read_ct > 10 THEN
      PERFORM pgmq.archive('email', v_message.msg_id);
      CONTINUE;
    END IF;
    v_job := NULL;
    v_to := NULL;
    v_token := NULL;
    IF pg_catalog.jsonb_typeof(v_message.message -> 'email') = 'string'
      AND (v_message.message ->> 'email') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    THEN
      SELECT * INTO v_job FROM app.email_jobs AS job WHERE job.id = (v_message.message ->> 'email')::uuid AND job.sent_at IS NULL;
    END IF;
    IF v_job.id IS NOT NULL THEN
      IF v_job.kind = 'verify_recovery_email' THEN
        SELECT request.email_cipher INTO v_to FROM app.recovery_email_requests AS request
        WHERE request.id = v_job.request_id AND request.used_at IS NULL AND request.expires_at > pg_catalog.now();
        IF v_to IS NOT NULL THEN
          v_token := pg_catalog.encode(extensions.gen_random_bytes(32), 'hex');
          UPDATE app.recovery_email_requests SET token_hash = pg_catalog.encode(extensions.digest(v_token, 'sha256'), 'hex')
          WHERE id = v_job.request_id;
        END IF;
      ELSIF v_job.kind = 'recovery_email_changed' AND v_job.to_cipher IS NOT NULL THEN
        v_to := v_job.to_cipher;
      ELSE
        SELECT email.email_cipher INTO v_to FROM app.recovery_emails AS email WHERE email.member_id = v_job.member_id;
      END IF;
    END IF;
    IF v_to IS NULL THEN
      PERFORM pgmq.delete('email', v_message.msg_id);
      CONTINUE;
    END IF;
    BEGIN
      v_address := extensions.pgp_sym_decrypt(v_to, private.recovery_email_key());
    EXCEPTION
      WHEN OTHERS THEN
        -- An address that won't decrypt (a damaged row or a wrong key) is set aside for the health
        -- check, never left to block the queue (DB-13 review L3).
        RAISE LOG 'claim_emails: an address would not decrypt (%)', SQLSTATE;
        PERFORM pgmq.archive('email', v_message.msg_id);
        CONTINUE;
    END;
    v_result := v_result || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
      'message', v_message.msg_id, 'kind', v_job.kind, 'to', v_address, 'token', v_token
    ));
  END LOOP;
  RETURN v_result;
END;
$function$;

-- The `jobs` function confirms the emails it handed to the email service; they are marked sent
-- and their messages deleted. Returns how many.
CREATE FUNCTION admin_api.finish_emails(p_messages bigint[])
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_count integer;
BEGIN
  IF p_messages IS NULL OR pg_catalog.cardinality(p_messages) NOT BETWEEN 1 AND 100 THEN
    PERFORM private.bad_request();
  END IF;
  UPDATE app.email_jobs AS job SET sent_at = pg_catalog.now()
  FROM pgmq.q_email AS message
  WHERE message.msg_id = ANY (p_messages)
    AND pg_catalog.jsonb_typeof(message.message -> 'email') = 'string'
    AND job.id::text = message.message ->> 'email'
    AND job.sent_at IS NULL;
  SELECT pg_catalog.count(*)::integer INTO v_count FROM pgmq.delete('email', p_messages);
  RETURN v_count;
END;
$function$;

-- DB-12's own settings (as DB-44 left them), now saying whether a recovery email is set (never
-- the address).
CREATE OR REPLACE FUNCTION private.own_settings(p_member uuid)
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
    END,
    'notifications_off', pg_catalog.to_jsonb(COALESCE(
      (SELECT prefs.off_types FROM app.notification_prefs AS prefs WHERE prefs.member_id = member.id), '{}'::text[]
    )),
    'has_recovery_email', EXISTS (SELECT 1 FROM app.recovery_emails AS email WHERE email.member_id = member.id)
  )
  FROM app.members AS member
  JOIN app.member_private AS details ON details.member_id = member.id
  WHERE member.id = p_member;
$function$;

-- The daily clean-up (DB-15, DB-44, DB-36, DB-46, DB-48), with the email retention added.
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

  RETURN v_result || pg_catalog.jsonb_build_object('failed', pg_catalog.to_jsonb(v_failed));
END;
$function$;

-- The health facts (DB-57, DB-44, DB-36), with the email queue counted too.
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
        UNION ALL SELECT queued.enqueued_at FROM pgmq.q_email AS queued
      ) AS message
    ),
    'queue_messages_read_over_5', (
      SELECT pg_catalog.count(*)
      FROM (
        SELECT queued.read_ct FROM pgmq.q_push AS queued
        UNION ALL SELECT queued.read_ct FROM pgmq.q_founder_alerts AS queued
        UNION ALL SELECT queued.read_ct FROM pgmq.q_email AS queued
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

REVOKE ALL ON FUNCTION
  private.account_hmac(text),
  private.recovery_email_key(),
  private.queue_email(text, uuid, uuid, bytea),
  private.device_required(),
  api.register_device(uuid),
  api.log_out_all_devices(),
  private.end_all_sessions(uuid),
  private.clean_email(text),
  api.add_recovery_email(text),
  api.confirm_recovery_email(text),
  admin_api.change_phone(uuid, text),
  admin_api.claim_emails(integer),
  admin_api.finish_emails(bigint[])
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
  api.register_device(uuid),
  api.log_out_all_devices(),
  api.add_recovery_email(text),
  api.confirm_recovery_email(text)
TO authenticated;
GRANT EXECUTE ON FUNCTION
  admin_api.change_phone(uuid, text),
  admin_api.claim_emails(integer),
  admin_api.finish_emails(bigint[])
TO service_role;

COMMIT;
