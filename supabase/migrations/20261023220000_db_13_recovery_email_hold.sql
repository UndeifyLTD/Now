-- DB-13 follow-up: replacing a recovery email waits 24 hours, unless a fresh code to the member's
-- current phone confirms it (decided by Tolu, 2026-10-23; DB-13 review M4, NOW-SF-141). A stolen
-- session could otherwise swap the address that account recovery trusts (FR-AUTH-19) in one step.
-- The current address is told as soon as a replacement is asked for (DB-13), and during the wait
-- the member can cancel it, as does "log out of all devices", so the real owner can shut a thief
-- out and stop the swap at once. A first recovery email applies at once from a phone the member
-- has used for more than a day; from a phone first signed in within the last day it waits 24 hours
-- too, so a stolen session on an account with no recovery email can't plant one and later use it to
-- take the account back (decided by Tolu, 2026-10-23; hold review L1). Drafted by Claude for Tolu,
-- 2026-10-23.
BEGIN;

-- The replacement waiting, if any: verified (the new address's owner opened the link) and due at
-- change_after. While a first address waits, there is no address in force (email_* null).
ALTER TABLE app.recovery_emails ALTER COLUMN email_cipher DROP NOT NULL;
ALTER TABLE app.recovery_emails ALTER COLUMN email_hmac DROP NOT NULL;
ALTER TABLE app.recovery_emails ALTER COLUMN verified_on DROP NOT NULL;
ALTER TABLE app.recovery_emails ADD CONSTRAINT recovery_emails_address_whole CHECK (
  (email_cipher IS NULL) = (email_hmac IS NULL) AND (email_hmac IS NULL) = (verified_on IS NULL)
);
ALTER TABLE app.recovery_emails
  ADD COLUMN pending_cipher bytea,
  ADD COLUMN pending_hmac text CHECK (pending_hmac ~ '^[0-9a-f]{64}$'),
  ADD COLUMN change_after timestamptz,
  ADD COLUMN change_id uuid,
  ADD CONSTRAINT recovery_emails_pending_whole CHECK (
    (pending_cipher IS NULL) = (pending_hmac IS NULL) AND (pending_hmac IS NULL) = (change_after IS NULL)
    AND (change_after IS NULL) = (change_id IS NULL)
  );
CREATE INDEX recovery_emails_due_idx ON app.recovery_emails (change_after) WHERE change_after IS NOT NULL;

-- A security message that a replacement is waiting (DB-13 hold review M4): never switched off,
-- pushed in quiet hours, like the other security messages.
ALTER TABLE app.notifications DROP CONSTRAINT notifications_type_check;
ALTER TABLE app.notifications ADD CONSTRAINT notifications_type_check CHECK (type IN (
  'new_follower', 'follow_request', 'follow_back', 'like', 'comment', 'posted_near_you', 'did_you_go',
  'post_held', 'new_sign_in', 'phone_changed', 'recovery_email_changed', 'recovery_email_change_pending'
));

-- Puts a member's waiting replacement in place: logged recovery_email_changed, a security message
-- to their phones and a notice to the old address. Dropped if another account has verified the
-- same address meanwhile. p_change, when given, must name the waiting change (the one the owner's
-- fresh code confirmed); otherwise the change must be due and the member active (the job), checked
-- under the row lock, so a change cancelled and replaced while the job ran never skips its wait
-- (DB-13 hold review M1, M3). Returns whether it changed.
CREATE FUNCTION private.apply_recovery_email_change(p_member uuid, p_change uuid DEFAULT NULL)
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
  IF v_row.member_id IS NULL
    OR (p_change IS NOT NULL AND v_row.change_id IS DISTINCT FROM p_change)
    OR (p_change IS NULL AND (
      v_row.change_after > pg_catalog.now()
      OR NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = p_member AND member.status = 'active')
    ))
  THEN
    RETURN false;
  END IF;
  IF EXISTS (SELECT 1 FROM app.recovery_emails AS other WHERE other.email_hmac = v_row.pending_hmac AND other.member_id <> p_member) THEN
    RAISE LOG 'apply_recovery_email_change: the waiting address was verified by another account; dropped';
    UPDATE app.recovery_emails SET pending_cipher = NULL, pending_hmac = NULL, change_after = NULL, change_id = NULL WHERE member_id = p_member;
    RETURN false;
  END IF;
  BEGIN
    UPDATE app.recovery_emails
    SET email_cipher = v_row.pending_cipher, email_hmac = v_row.pending_hmac, verified_on = private.lagos_date(),
        pending_cipher = NULL, pending_hmac = NULL, change_after = NULL, change_id = NULL
    WHERE member_id = p_member;
  EXCEPTION
    WHEN unique_violation THEN
      UPDATE app.recovery_emails SET pending_cipher = NULL, pending_hmac = NULL, change_after = NULL, change_id = NULL WHERE member_id = p_member;
      RETURN false;
  END;
  PERFORM private.notify(p_member, 'recovery_email_changed', NULL);
  IF v_row.email_cipher IS NOT NULL THEN
    PERFORM private.log_revocation('recovery_email_changed', ARRAY[p_member]);
    PERFORM private.queue_email('recovery_email_changed', p_member, NULL, v_row.email_cipher);
  END IF;
  RETURN true;
END;
$function$;

-- The member opened the link in the verification email (the app passes its token). A first
-- recovery email is theirs at once; a replacement waits 24 hours (change_after), unless check-code
-- confirms it with a fresh code (admin_api.confirm_recovery_email_change); so does a first address
-- added from a phone first signed in within the last day (hold review L1). The current address is
-- emailed and the member's phones told when the wait starts. While one change waits, another is
-- refused ({"status": "change_waiting"}: cancel it first), so the change a fresh code confirms is
-- always the one the owner saw. Re-confirming the current address keeps it and cancels a waiting
-- change. A token that is wrong, used, older than 24 hours or someone else's, or an address another
-- account verified meanwhile, gets {"status": "invalid"}; otherwise {"status": "verified"} or
-- {"status": "pending", "takes_effect_on": a date}.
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
  v_new_phone boolean;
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
  SELECT * INTO v_old FROM app.recovery_emails AS email WHERE email.member_id = v_member FOR UPDATE;
  IF v_old.pending_hmac IS NOT NULL AND v_old.email_hmac IS DISTINCT FROM v_request.email_hmac THEN
    RETURN pg_catalog.jsonb_build_object('status', 'change_waiting');
  END IF;
  UPDATE app.recovery_email_requests SET used_at = pg_catalog.now() WHERE id = v_request.id;

  IF v_old.email_hmac IS NULL THEN
    -- A first address. From a phone this member first signed in on within the last day it waits
    -- like a replacement (hold review L1); otherwise it applies at once.
    -- Fails closed: only a session positively tied to this member's phone, first used before
    -- yesterday, applies at once; anything else waits.
    v_new_phone := NOT EXISTS (
      SELECT 1 FROM app.devices AS device
      JOIN app.known_installs AS install ON install.member_id = device.member_id AND install.install_hash = device.install_hash
      WHERE device.member_id = v_member
        AND device.session_id = NULLIF(auth.jwt() ->> 'session_id', '')::uuid
        AND install.first_seen_on < private.lagos_date() - 1
    );
    BEGIN
      IF v_new_phone THEN
        INSERT INTO app.recovery_emails (member_id, pending_cipher, pending_hmac, change_after, change_id)
        VALUES (v_member, v_request.email_cipher, v_request.email_hmac, v_after, extensions.gen_random_uuid())
        ON CONFLICT (member_id) DO UPDATE
        SET pending_cipher = EXCLUDED.pending_cipher, pending_hmac = EXCLUDED.pending_hmac,
            change_after = EXCLUDED.change_after, change_id = EXCLUDED.change_id;
      ELSE
        INSERT INTO app.recovery_emails (member_id, email_cipher, email_hmac, verified_on)
        VALUES (v_member, v_request.email_cipher, v_request.email_hmac, private.lagos_date())
        ON CONFLICT (member_id) DO UPDATE
        SET email_cipher = EXCLUDED.email_cipher, email_hmac = EXCLUDED.email_hmac, verified_on = EXCLUDED.verified_on;
      END IF;
    EXCEPTION
      WHEN unique_violation THEN
        -- Another account verified the same address at the same moment (DB-13 review L5).
        RETURN pg_catalog.jsonb_build_object('status', 'invalid');
    END;
    IF v_new_phone THEN
      PERFORM private.notify(v_member, 'recovery_email_change_pending', NULL);
      RETURN pg_catalog.jsonb_build_object('status', 'pending', 'takes_effect_on', private.lagos_date(v_after));
    END IF;
    RETURN pg_catalog.jsonb_build_object('status', 'verified');
  END IF;
  IF v_old.email_hmac = v_request.email_hmac THEN
    UPDATE app.recovery_emails SET pending_cipher = NULL, pending_hmac = NULL, change_after = NULL, change_id = NULL
    WHERE member_id = v_member AND pending_hmac IS NOT NULL;
    RETURN pg_catalog.jsonb_build_object('status', 'verified');
  END IF;
  UPDATE app.recovery_emails
  SET pending_cipher = v_request.email_cipher, pending_hmac = v_request.email_hmac, change_after = v_after,
      change_id = extensions.gen_random_uuid()
  WHERE member_id = v_member;
  PERFORM private.notify(v_member, 'recovery_email_change_pending', NULL);
  PERFORM private.queue_email('recovery_email_change_started', v_member);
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
  UPDATE app.recovery_emails SET pending_cipher = NULL, pending_hmac = NULL, change_after = NULL, change_id = NULL
  WHERE member_id = v_member AND pending_hmac IS NOT NULL;
  RETURN pg_catalog.jsonb_build_object('status', 'cancelled');
END;
$function$;

-- For check-code (decision 0012), with the service key, after it has checked a fresh code to the
-- member's current number for this purpose: the waiting replacement p_change (the
-- recovery_email_change_id the app showed when the code was asked for) applies at once; a different
-- or no waiting change is "nothing_waiting". As with change_phone, the caller takes p_member from the
-- checked code's own attempt, never from the request, and binds the code to p_change (BE-03 tests
-- both). {"status": "changed"} or {"status": "nothing_waiting"}.
CREATE FUNCTION admin_api.confirm_recovery_email_change(p_member uuid, p_change uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF p_member IS NULL OR p_change IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  IF NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = p_member AND member.status = 'active') THEN
    RETURN pg_catalog.jsonb_build_object('status', 'nothing_waiting');
  END IF;
  RETURN pg_catalog.jsonb_build_object(
    'status', CASE WHEN private.apply_recovery_email_change(p_member, p_change) THEN 'changed' ELSE 'nothing_waiting' END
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
    BEGIN
      IF private.apply_recovery_email_change(v_member) THEN
        v_count := v_count + 1;
      END IF;
    EXCEPTION
      WHEN OTHERS THEN
        -- One member's failure never holds up the rest (DB-13 hold review M2).
        RAISE LOG 'apply_due_recovery_email_changes: one change failed with %', SQLSTATE;
    END;
  END LOOP;
  RETURN v_count;
END;
$function$;

SELECT cron.schedule('apply_recovery_email_changes', '*/10 * * * *', $cron$SELECT private.apply_due_recovery_email_changes()$cron$);

-- DB-44's notify, which now knows the security message recovery_email_change_pending.
CREATE OR REPLACE FUNCTION private.notify(p_member uuid, p_type text, p_ref uuid, p_actor uuid DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_security boolean := p_type IN ('new_sign_in', 'phone_changed', 'recovery_email_changed', 'recovery_email_change_pending');
  v_actor uuid;
  v_status text;
  v_time_zone text;
  v_off text[];
  v_id uuid;
BEGIN
  IF p_member IS NULL OR p_type IS NULL OR p_type NOT IN (
    'new_follower', 'follow_request', 'follow_back', 'like', 'comment', 'posted_near_you', 'did_you_go',
    'post_held', 'new_sign_in', 'phone_changed', 'recovery_email_changed', 'recovery_email_change_pending'
  ) THEN
    RAISE EXCEPTION 'notify: unknown notification type';
  END IF;

  v_actor := CASE
    WHEN p_type IN ('new_follower', 'follow_request', 'follow_back') THEN p_ref
    WHEN p_type = 'like' THEN p_actor
    WHEN p_type = 'comment' THEN (SELECT comment.author_id FROM app.comments AS comment WHERE comment.id = p_ref)
    WHEN p_type = 'posted_near_you' THEN (SELECT post.author_id FROM app.posts AS post WHERE post.id = p_ref)
  END;
  IF v_actor IS NULL AND p_type IN ('new_follower', 'follow_request', 'follow_back', 'like', 'comment', 'posted_near_you') THEN
    RAISE EXCEPTION 'notify: % needs who did it', p_type;
  END IF;

  SELECT member.status, details.time_zone, COALESCE(prefs.off_types, '{}')
  INTO v_status, v_time_zone, v_off
  FROM app.members AS member
  LEFT JOIN app.member_private AS details ON details.member_id = member.id
  LEFT JOIN app.notification_prefs AS prefs ON prefs.member_id = member.id
  WHERE member.id = p_member;
  IF v_status IS DISTINCT FROM 'active' OR p_type = ANY (v_off) THEN
    RETURN;
  END IF;
  IF v_actor IS NOT NULL AND (
    v_actor = p_member
    OR private.is_blocked(p_member, v_actor)
    OR NOT EXISTS (SELECT 1 FROM app.members AS actor WHERE actor.id = v_actor AND actor.status = 'active')
  ) THEN
    RETURN;
  END IF;
  IF p_type = 'posted_near_you' AND (
    private.is_muted(p_member, v_actor)
    OR EXISTS (
      SELECT 1 FROM app.notifications AS earlier
      WHERE earlier.member_id = p_member AND earlier.type = 'posted_near_you'
        AND earlier.created_at > pg_catalog.now() - interval '26 hours'
        AND private.member_clock(v_time_zone, earlier.created_at)
              >= pg_catalog.date_trunc('day', private.member_clock(v_time_zone, pg_catalog.now()))
    )
  ) THEN
    RETURN;
  END IF;
  IF NOT v_security AND EXISTS (
    SELECT 1 FROM app.notifications AS earlier
    WHERE earlier.member_id = p_member AND earlier.type = p_type
      AND earlier.ref IS NOT DISTINCT FROM p_ref AND earlier.actor_id IS NOT DISTINCT FROM v_actor
      AND earlier.created_at > pg_catalog.now() - interval '24 hours'
  ) THEN
    RETURN;
  END IF;

  INSERT INTO app.notifications (member_id, type, ref, actor_id)
  VALUES (p_member, p_type, p_ref, v_actor)
  RETURNING id INTO v_id;

  IF (v_security OR NOT private.in_quiet_hours(v_time_zone, pg_catalog.now()))
    AND EXISTS (SELECT 1 FROM app.push_tokens AS device WHERE device.member_id = p_member)
  THEN
    PERFORM pgmq.send('push', pg_catalog.jsonb_build_object('notification', v_id), 0);
  END IF;
END;
$function$;

-- DB-13's queue_email: a security notice only to an address in force (none while a first one waits).
CREATE OR REPLACE FUNCTION private.queue_email(p_kind text, p_member uuid, p_request uuid DEFAULT NULL, p_to_cipher bytea DEFAULT NULL)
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
    AND NOT EXISTS (SELECT 1 FROM app.recovery_emails AS email WHERE email.member_id = p_member AND email.email_hmac IS NOT NULL)
  THEN
    RETURN;
  END IF;
  INSERT INTO app.email_jobs (kind, member_id, request_id, to_cipher) VALUES (p_kind, p_member, p_request, p_to_cipher)
  RETURNING id INTO v_id;
  PERFORM pgmq.send('email', pg_catalog.jsonb_build_object('email', v_id), 0);
END;
$function$;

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
  UPDATE app.recovery_emails SET pending_cipher = NULL, pending_hmac = NULL, change_after = NULL, change_id = NULL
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
    'has_recovery_email', EXISTS (SELECT 1 FROM app.recovery_emails AS email WHERE email.member_id = member.id AND email.email_hmac IS NOT NULL),
    'recovery_email_change_on', (
      SELECT private.lagos_date(email.change_after) FROM app.recovery_emails AS email WHERE email.member_id = member.id
    ),
    'recovery_email_change_id', (
      SELECT email.change_id FROM app.recovery_emails AS email WHERE email.member_id = member.id
    )
  )
  FROM app.members AS member
  JOIN app.member_private AS details ON details.member_id = member.id
  WHERE member.id = p_member;
$function$;

REVOKE ALL ON FUNCTION
  private.apply_recovery_email_change(uuid, uuid),
  api.cancel_recovery_email_change(),
  admin_api.confirm_recovery_email_change(uuid, uuid),
  private.apply_due_recovery_email_changes()
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION api.cancel_recovery_email_change() TO authenticated;
GRANT EXECUTE ON FUNCTION admin_api.confirm_recovery_email_change(uuid, uuid) TO service_role;

COMMIT;
