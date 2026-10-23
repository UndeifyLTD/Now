-- DB-59: recycled phone numbers (open question E14, EC-126; FR-AUTH-18, FR-AUTH-19). Nigerian
-- networks reissue numbers that go dormant, so a number's new holder could receive an old member's
-- sign-in codes. A code sign-in to an account unused for 90 days or more, from a phone the account
-- has never used, therefore also needs a code sent to the account's recovery email; with no
-- recovery email it waits for the founders' logged support check (DB-61), or the person starts a
-- new account. A phone the account already knows passes, since the new holder of a number has their
-- own phone. Built on Tolu's word, 2026-10-23, as Junior's E14 proposal. Drafted by Claude for Tolu,
-- 2026-10-23.
BEGIN;

-- Recovery-email sign-in codes: 3 a day per account and phone, 10 a day per account, so a number's
-- new holder can't use up the real owner's tries from their own phone (DB-59 review M3; proposed,
-- Tolu to confirm).
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES
  ('sign_in_email_code', 3, 86400),
  ('sign_in_email_code_account', 10, 86400)
ON CONFLICT (action) DO NOTHING;

-- A sign-in waiting for its recovery-email code: the code is made when the email is sent, and
-- only a keyed hash of it is kept (account_key, so a copy of the table can't be tried offline);
-- 10 minutes and 5 tries. Bound to the phone that asked (install_hash), so only that phone can
-- complete it (DB-59 review M2).
CREATE TABLE app.sign_in_email_checks (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  install_hash text NOT NULL CHECK (install_hash ~ '^[0-9a-f]{64}$'),
  code_hash text CHECK (code_hash ~ '^[0-9a-f]{64}$'),
  tries integer NOT NULL DEFAULT 0 CHECK (tries BETWEEN 0 AND 5),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  expires_at timestamptz NOT NULL DEFAULT pg_catalog.now() + interval '10 minutes',
  verified_at timestamptz
);
CREATE INDEX sign_in_email_checks_member_idx ON app.sign_in_email_checks (member_id, created_at);
ALTER TABLE app.sign_in_email_checks ENABLE ROW LEVEL SECURITY;
CREATE POLICY sign_in_email_checks_no_direct_api_access ON app.sign_in_email_checks
  FOR ALL TO anon, authenticated, service_role USING (false) WITH CHECK (false);
REVOKE ALL ON TABLE app.sign_in_email_checks FROM PUBLIC, anon, authenticated, service_role;

-- The email carrying the code.
ALTER TABLE app.email_jobs DROP CONSTRAINT email_jobs_kind_check;
ALTER TABLE app.email_jobs ADD CONSTRAINT email_jobs_kind_check CHECK (kind IN (
  'verify_recovery_email', 'recovery_email_in_use', 'new_sign_in', 'phone_changed', 'recovery_email_changed',
  'recovery_email_change_started', 'sign_in_code'
));
ALTER TABLE app.email_jobs ADD COLUMN check_id uuid REFERENCES app.sign_in_email_checks (id) ON DELETE CASCADE;

-- When the account was last used: its last sign-in, or the last time any of its sessions was
-- refreshed (an open app refreshes about hourly), or its creation.
CREATE FUNCTION private.last_used_at(p_member uuid)
RETURNS timestamptz
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT GREATEST(
    login.created_at, login.last_sign_in_at,
    (SELECT pg_catalog.max(GREATEST(
       session.created_at, session.updated_at,
       -- Newer Supabase Auth records refreshes in refreshed_at (UTC, no time zone); read through
       -- the row so this works whether the column exists or not (DB-59 review L1).
       ((pg_catalog.to_jsonb(session) ->> 'refreshed_at')::timestamp AT TIME ZONE 'UTC')
     )) FROM auth.sessions AS session WHERE session.user_id = login.id)
  )
  FROM auth.users AS login WHERE login.id = p_member;
$function$;

-- For check-code (decision 0012), with the service key, after the SMS code is checked and before
-- a session is made for an existing account: may this sign-in go ahead? p_install_id is the
-- attempt's own install ID. {"status": "allowed"} for an account used within 90 days or a phone it
-- knows; otherwise, with a recovery email, {"status": "email_code_sent", "check": id} (verify with
-- verify_sign_in_email_code, then sign in); without one, {"status": "support_check"}: the person is
-- told to contact support or start a new account, and nothing about the account is shown. The
-- caller takes p_member and p_install_id from the checked code's own attempt, never from the
-- request; calls this before making or exchanging any sign-in token (which would make the account
-- look used); treats any error, a limit included, as a refusal, never as allowed; and shows the
-- same neutral screen for email_code_sent and support_check (DB-59 review M1, M4; BE-03 tests).
CREATE FUNCTION admin_api.sign_in_gate(p_member uuid, p_install_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_check uuid;
  v_install text;
BEGIN
  IF p_member IS NULL OR p_install_id IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  IF NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = p_member) THEN
    -- No profile yet: a new account, nothing to protect.
    RETURN pg_catalog.jsonb_build_object('status', 'allowed');
  END IF;
  v_install := private.account_hmac('install:' || p_install_id::text);
  -- A phone seen within the last year counts as known (DB-59 review L2).
  IF private.last_used_at(p_member) > pg_catalog.now() - interval '90 days'
    OR EXISTS (
      SELECT 1 FROM app.known_installs AS install
      WHERE install.member_id = p_member AND install.install_hash = v_install
        AND install.last_seen_on >= private.lagos_date() - 365
    )
  THEN
    RETURN pg_catalog.jsonb_build_object('status', 'allowed');
  END IF;
  IF NOT EXISTS (SELECT 1 FROM app.recovery_emails AS email WHERE email.member_id = p_member AND email.email_hmac IS NOT NULL) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'support_check');
  END IF;
  PERFORM private.check_rate(private.account_hmac('sign_in:' || p_member::text || ':' || v_install), 'sign_in_email_code');
  PERFORM private.check_rate(p_member::text, 'sign_in_email_code_account');
  INSERT INTO app.sign_in_email_checks (member_id, install_hash) VALUES (p_member, v_install) RETURNING id INTO v_check;
  INSERT INTO app.email_jobs (kind, member_id, check_id) VALUES ('sign_in_code', p_member, v_check);
  PERFORM pgmq.send('email', pg_catalog.jsonb_build_object('email', (
    SELECT job.id FROM app.email_jobs AS job WHERE job.check_id = v_check
  )), 0);
  RETURN pg_catalog.jsonb_build_object('status', 'email_code_sent', 'check', v_check);
END;
$function$;

-- check-code passes the code the person typed from the recovery email, with the attempt's member
-- and install. {"status": "verified"} once, then the sign-in may go ahead in that same request;
-- "wrong" (tries left), "expired" or "locked" (5 wrong tries) otherwise. A check that isn't this
-- member's, or was asked for from another phone, is "expired", like one that doesn't exist.
CREATE FUNCTION admin_api.verify_sign_in_email_code(p_member uuid, p_check uuid, p_install_id uuid, p_code text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_row app.sign_in_email_checks%ROWTYPE;
BEGIN
  IF p_member IS NULL OR p_check IS NULL OR p_install_id IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  SELECT * INTO v_row FROM app.sign_in_email_checks AS check_row WHERE check_row.id = p_check FOR UPDATE;
  IF v_row.id IS NULL OR v_row.member_id <> p_member OR v_row.verified_at IS NOT NULL
    OR v_row.install_hash <> private.account_hmac('install:' || p_install_id::text)
    OR v_row.expires_at < pg_catalog.now() OR v_row.code_hash IS NULL
  THEN
    RETURN pg_catalog.jsonb_build_object('status', 'expired');
  END IF;
  IF v_row.tries >= 5 THEN
    RETURN pg_catalog.jsonb_build_object('status', 'locked');
  END IF;
  IF p_code IS NULL OR p_code !~ '^[0-9]{6}$'
    OR private.account_hmac('sign_in_code:' || v_row.id::text || ':' || p_code) <> v_row.code_hash
  THEN
    UPDATE app.sign_in_email_checks SET tries = tries + 1 WHERE id = v_row.id;
    RETURN pg_catalog.jsonb_build_object('status', CASE WHEN v_row.tries + 1 >= 5 THEN 'locked' ELSE 'wrong' END);
  END IF;
  UPDATE app.sign_in_email_checks SET verified_at = pg_catalog.now() WHERE id = v_row.id;
  RETURN pg_catalog.jsonb_build_object('status', 'verified');
END;
$function$;

-- DB-13's claim_emails, which now also sends sign-in codes.
CREATE OR REPLACE FUNCTION admin_api.claim_emails(p_limit integer)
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
      ELSIF v_job.kind = 'sign_in_code' THEN
        -- DB-59: a fresh 6-digit code for a sign-in still waiting, to the address in force.
        IF EXISTS (
          SELECT 1 FROM app.sign_in_email_checks AS check_row
          WHERE check_row.id = v_job.check_id AND check_row.verified_at IS NULL AND check_row.expires_at > pg_catalog.now()
        ) THEN
          SELECT email.email_cipher INTO v_to FROM app.recovery_emails AS email
          WHERE email.member_id = v_job.member_id AND email.email_hmac IS NOT NULL;
          IF v_to IS NOT NULL THEN
            v_token := pg_catalog.lpad(
              (pg_catalog.abs(('x' || pg_catalog.encode(extensions.gen_random_bytes(4), 'hex'))::bit(32)::bigint) % 1000000)::text, 6, '0'
            );
            UPDATE app.sign_in_email_checks
            SET code_hash = private.account_hmac('sign_in_code:' || id::text || ':' || v_token), tries = 0
            WHERE id = v_job.check_id;
          END IF;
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

-- The daily clean-up (DB-15, DB-44, DB-36, DB-46, DB-48, DB-13), with the sign-in checks added.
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

  BEGIN
    -- DB-59: sign-in email checks a day after they were made.
    DELETE FROM app.sign_in_email_checks AS check_row WHERE check_row.created_at < pg_catalog.now() - interval '1 day';
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('old_sign_in_checks', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: sign-in checks step failed with %', SQLSTATE;
    v_failed := v_failed || 'old_sign_in_checks';
  END;

  RETURN v_result || pg_catalog.jsonb_build_object('failed', pg_catalog.to_jsonb(v_failed));
END;
$function$;

REVOKE ALL ON FUNCTION
  private.last_used_at(uuid),
  admin_api.sign_in_gate(uuid, uuid),
  admin_api.verify_sign_in_email_code(uuid, uuid, uuid, text)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
  admin_api.sign_in_gate(uuid, uuid),
  admin_api.verify_sign_in_email_code(uuid, uuid, uuid, text)
TO service_role;

COMMIT;
