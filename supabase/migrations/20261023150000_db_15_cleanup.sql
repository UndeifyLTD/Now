-- DB-15: the daily account clean-up (system architecture §4.8 `cleanup`; FR-AUTH-07). Removes
-- what NOW no longer needs: sign-ups abandoned before a profile, invites that can no longer be
-- used, ended rate-limit windows, age refusals past their 30 days, and photos never posted (to the
-- deletion queue, DB-51). Runs daily on Supabase Cron. The other steps §4.8 lists come with their
-- own tasks: abuse signals past retention (DB-63), analytics past 13 months (DB-46), inboxes beyond
-- 300 (DB-41). Drafted by Claude for Tolu, 2026-10-23.
BEGIN;

-- Returns how many of each it removed, and the steps that failed (each step runs on its own, so
-- one failure can't undo the others; the next day's run tries again). What it never touches:
--   * a login with a profile, or one created or signed in to within the last 7 days, or one in use
--     right now (skipped while locked, e.g. by create_profile);
--   * a staff login (DB-07): staff logins are separate and carry no phone (AD-18, "no phone carries
--     staff power"), so only a login with a phone counts as an abandoned sign-up, and never one
--     with a second sign-in factor. Logins with no phone (none in the beta; Google, Apple or email
--     later, E13) are left until this rule covers them. An under-18 refusal outlives the login it
--     came from: it is a keyed hash in age_refusals, kept its 30 days (RV3-18);
--   * a used invite: it records the invite group moderators see (FR-TEAM-04). Deleting an unused
--     one past expiry takes no access away, so it isn't logged; a revocation was logged when it
--     happened (invite_revoked, by ID).
CREATE FUNCTION private.cleanup()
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

  RETURN v_result || pg_catalog.jsonb_build_object('failed', pg_catalog.to_jsonb(v_failed));
END;
$function$;

REVOKE ALL ON FUNCTION private.cleanup() FROM PUBLIC, anon, authenticated, service_role;

-- Daily at 02:20 UTC (03:20 Lagos time), away from the hourly refresh at :05.
SELECT cron.schedule('cleanup', '20 2 * * *', $cron$SELECT private.cleanup()$cron$);

COMMIT;
