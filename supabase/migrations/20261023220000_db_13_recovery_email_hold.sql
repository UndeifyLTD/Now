-- DB-13 follow-up: replacing a recovery email waits 24 hours, unless a fresh code to the member's
-- current phone confirms it (decided by Tolu, 2026-10-23; DB-13 review M4, NOW-SF-141). A stolen
-- session could otherwise swap the address that account recovery trusts (FR-AUTH-19) in one step.
-- The current address is told as soon as a replacement is asked for (DB-13), and during the wait
-- the member can cancel it, as does "log out of all devices", so the real owner can shut a thief
-- out and stop the swap at once. A first recovery email, which replaces nothing, applies at once.
-- Drafted by Claude for Tolu, 2026-10-23.
BEGIN;

-- The replacement waiting, if any: verified (the new address's owner opened the link) and due at
-- change_after.
ALTER TABLE app.recovery_emails
  ADD COLUMN pending_cipher bytea,
  ADD COLUMN pending_hmac text CHECK (pending_hmac ~ '^[0-9a-f]{64}$'),
  ADD COLUMN change_after timestamptz,
  ADD CONSTRAINT recovery_emails_pending_whole CHECK (
    (pending_cipher IS NULL) = (pending_hmac IS NULL) AND (pending_hmac IS NULL) = (change_after IS NULL)
  );
CREATE INDEX recovery_emails_due_idx ON app.recovery_emails (change_after) WHERE change_after IS NOT NULL;

-- Puts a member's waiting replacement in place: logged recovery_email_changed, a security message
-- to their phones and a notice to the old address. Dropped if another account has verified the
-- same address meanwhile. Returns whether it changed.
CREATE FUNCTION private.apply_recovery_email_change(p_member uuid)
RETURNS boolean
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_row app.recovery_emails%ROWTYPE;
BEGIN
  SELECT * INTO v_row FROM app.recovery_emails AS email WHERE email.member_id = p_member AND email.pending_hmac IS NOT NULL FOR UPDATE;
  IF v_row.member_id IS NULL THEN
    RETURN false;
  END IF;
  IF EXISTS (SELECT 1 FROM app.recovery_emails AS other WHERE other.email_hmac = v_row.pending_hmac AND other.member_id <> p_member) THEN
    UPDATE app.recovery_emails SET pending_cipher = NULL, pending_hmac = NULL, change_after = NULL WHERE member_id = p_member;
    RETURN false;
  END IF;
  BEGIN
    UPDATE app.recovery_emails
    SET email_cipher = v_row.pending_cipher, email_hmac = v_row.pending_hmac, verified_on = private.lagos_date(),
        pending_cipher = NULL, pending_hmac = NULL, change_after = NULL
    WHERE member_id = p_member;
  EXCEPTION
    WHEN unique_violation THEN
      UPDATE app.recovery_emails SET pending_cipher = NULL, pending_hmac = NULL, change_after = NULL WHERE member_id = p_member;
      RETURN false;
  END;
  PERFORM private.log_revocation('recovery_email_changed', ARRAY[p_member]);
  PERFORM private.notify(p_member, 'recovery_email_changed', NULL);
  PERFORM private.queue_email('recovery_email_changed', p_member, NULL, v_row.email_cipher);
  RETURN true;
END;
$function$;

-- The member opened the link in the verification email (the app passes its token). A first
-- recovery email is theirs at once; a replacement waits 24 hours (change_after), unless check-code
-- confirms it with a fresh code (admin_api.confirm_recovery_email_change). A token that is wrong,
-- used, older than 24 hours or someone else's, or an address another account verified meanwhile,
-- gets {"status": "invalid"}; otherwise {"status": "verified"} or {"status": "pending",
-- "takes_effect_on": a date}. Re-confirming the member's current address changes nothing.
CREATE OR REPLACE FUNCTION api.confirm_recovery_email(p_token text)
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
  v_after timestamptz := pg_catalog.now() + interval '24 hours';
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

  IF v_old.member_id IS NULL THEN
    BEGIN
      INSERT INTO app.recovery_emails (member_id, email_cipher, email_hmac, verified_on)
      VALUES (v_member, v_request.email_cipher, v_request.email_hmac, private.lagos_date());
    EXCEPTION
      WHEN unique_violation THEN
        -- Another account verified the same address at the same moment (DB-13 review L5).
        RETURN pg_catalog.jsonb_build_object('status', 'invalid');
    END;
    RETURN pg_catalog.jsonb_build_object('status', 'verified');
  END IF;
  IF v_old.email_hmac = v_request.email_hmac THEN
    RETURN pg_catalog.jsonb_build_object('status', 'verified');
  END IF;
  UPDATE app.recovery_emails
  SET pending_cipher = v_request.email_cipher, pending_hmac = v_request.email_hmac, change_after = v_after
  WHERE member_id = v_member;
  PERFORM private.notify(v_member, 'recovery_email_changed', NULL);
  RETURN pg_catalog.jsonb_build_object('status', 'pending', 'takes_effect_on', private.lagos_date(v_after));
END;
$function$;

-- The member stops a waiting replacement (from any of their sessions). {"status": "cancelled"},
-- the same whether or not one was waiting.
CREATE FUNCTION api.cancel_recovery_email_change()
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
BEGIN
  UPDATE app.recovery_emails SET pending_cipher = NULL, pending_hmac = NULL, change_after = NULL
  WHERE member_id = v_member AND pending_hmac IS NOT NULL;
  RETURN pg_catalog.jsonb_build_object('status', 'cancelled');
END;
$function$;

-- For check-code (decision 0012), with the service key, after it has checked a fresh code to the
-- member's current number for this purpose: the waiting replacement applies at once. As with
-- change_phone, the caller takes p_member from the checked code's own attempt, never from the
-- request (BE-03 tests this). {"status": "changed"} or {"status": "nothing_waiting"}.
CREATE FUNCTION admin_api.confirm_recovery_email_change(p_member uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF p_member IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  IF NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = p_member AND member.status = 'active') THEN
    RETURN pg_catalog.jsonb_build_object('status', 'nothing_waiting');
  END IF;
  RETURN pg_catalog.jsonb_build_object(
    'status', CASE WHEN private.apply_recovery_email_change(p_member) THEN 'changed' ELSE 'nothing_waiting' END
  );
END;
$function$;

-- Every 10 minutes: replacements whose 24 hours are up, for active members. Returns how many.
CREATE FUNCTION private.apply_due_recovery_email_changes()
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid;
  v_count integer := 0;
BEGIN
  FOR v_member IN
    SELECT email.member_id FROM app.recovery_emails AS email
    JOIN app.members AS member ON member.id = email.member_id AND member.status = 'active'
    WHERE email.change_after <= pg_catalog.now()
    ORDER BY email.change_after
    LIMIT 500
  LOOP
    IF private.apply_recovery_email_change(v_member) THEN
      v_count := v_count + 1;
    END IF;
  END LOOP;
  RETURN v_count;
END;
$function$;

SELECT cron.schedule('apply_recovery_email_changes', '*/10 * * * *', $cron$SELECT private.apply_due_recovery_email_changes()$cron$);

-- DB-13's end_all_sessions, now also cancelling a waiting replacement.
CREATE OR REPLACE FUNCTION private.end_all_sessions(p_member uuid)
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
  -- A recovery-email replacement waiting is cancelled too: the owner shutting a thief out stops
  -- the swap in the same step (NOW-SF-141).
  UPDATE app.recovery_emails SET pending_cipher = NULL, pending_hmac = NULL, change_after = NULL
  WHERE member_id = p_member AND pending_hmac IS NOT NULL;
  PERFORM private.log_revocation('all_sessions_revoked', ARRAY[p_member]);
  RETURN v_count;
END;
$function$;

-- Settings also show the day a waiting replacement takes effect (never either address).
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
    'has_recovery_email', EXISTS (SELECT 1 FROM app.recovery_emails AS email WHERE email.member_id = member.id),
    'recovery_email_change_on', (
      SELECT private.lagos_date(email.change_after) FROM app.recovery_emails AS email WHERE email.member_id = member.id
    )
  )
  FROM app.members AS member
  JOIN app.member_private AS details ON details.member_id = member.id
  WHERE member.id = p_member;
$function$;

REVOKE ALL ON FUNCTION
  private.apply_recovery_email_change(uuid),
  api.cancel_recovery_email_change(),
  admin_api.confirm_recovery_email_change(uuid),
  private.apply_due_recovery_email_changes()
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION api.cancel_recovery_email_change() TO authenticated;
GRANT EXECUTE ON FUNCTION admin_api.confirm_recovery_email_change(uuid) TO service_role;

COMMIT;
