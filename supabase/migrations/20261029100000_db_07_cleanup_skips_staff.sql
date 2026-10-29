-- DB-07 follow-up (NOW-SF-112): the daily clean-up never deletes a staff login. Until now staff
-- logins were safe only because two other rules held: add_staff refuses a login with a phone, and
-- the clean-up skips any login with a second sign-in factor. If a staff login ever gained a phone
-- (for example through Supabase Auth's own phone change) and lost its authenticator, the clean-up
-- would delete it, and app.staff's ON DELETE CASCADE would drop the staff row with no audit entry.
-- The clean-up now checks app.staff itself. The rest of the function is DB-59's version, unchanged.
-- Drafted by Claude for Tolu, 2026-10-29.
BEGIN;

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
        AND NOT EXISTS (SELECT 1 FROM app.staff AS staff WHERE staff.login_id = candidate.id)
      FOR UPDATE OF candidate SKIP LOCKED
    )
      AND NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = login.id)
      AND NOT EXISTS (SELECT 1 FROM app.staff AS staff WHERE staff.login_id = login.id);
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

REVOKE ALL ON FUNCTION private.cleanup() FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
