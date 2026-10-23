-- DB-15: the daily account clean-up (system architecture §4.8 `cleanup`; FR-AUTH-07). Removes
-- what NOW no longer needs: sign-ups abandoned before a profile, invites that can no longer be
-- used, ended rate-limit windows, age refusals past their 30 days, and photos never posted (to the
-- deletion queue, DB-51). Runs daily on Supabase Cron. Drafted by Claude for Tolu, 2026-10-23.
BEGIN;

-- Returns how many of each it removed. What it never touches:
--   * a login with a profile, or under 7 days old;
--   * a staff login (DB-07): staff logins are separate and carry no phone (AD-18, "no phone carries
--     staff power"), so only a login with a phone counts as an abandoned sign-up, and never one
--     with a second sign-in factor. An under-18 refusal outlives the login it came from: it is a
--     keyed hash in age_refusals, kept its 30 days (RV3-18);
--   * a used invite: it records the invite group moderators see (FR-TEAM-04).
CREATE FUNCTION private.cleanup()
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_logins integer;
  v_invites integer;
  v_refusals integer;
  v_buckets integer;
  v_photos integer;
BEGIN
  DELETE FROM auth.users AS login
  WHERE login.created_at < pg_catalog.now() - interval '7 days'
    AND COALESCE(login.phone, '') <> ''
    AND NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = login.id)
    AND NOT EXISTS (SELECT 1 FROM auth.mfa_factors AS factor WHERE factor.user_id = login.id);
  GET DIAGNOSTICS v_logins = ROW_COUNT;

  -- Unused invites a day past expiry (revoked ones included): nobody can use them any more.
  DELETE FROM app.invites AS invite
  WHERE invite.used_by IS NULL AND invite.used_at IS NULL
    AND invite.expires_at < pg_catalog.now() - interval '1 day';
  GET DIAGNOSTICS v_invites = ROW_COUNT;

  DELETE FROM app.age_refusals AS refusal WHERE refusal.refused_until < pg_catalog.now();
  GET DIAGNOSTICS v_refusals = ROW_COUNT;

  v_buckets := private.purge_rate_buckets();
  v_photos := private.expire_unattached_photos();

  RETURN pg_catalog.jsonb_build_object(
    'logins_without_profile', v_logins,
    'expired_invites', v_invites,
    'age_refusals', v_refusals,
    'rate_buckets', v_buckets,
    'unattached_photos', v_photos
  );
END;
$function$;

REVOKE ALL ON FUNCTION private.cleanup() FROM PUBLIC, anon, authenticated, service_role;

-- Daily at 02:20 UTC (03:20 Lagos time), away from the hourly refresh at :05.
SELECT cron.schedule('cleanup', '20 2 * * *', $cron$SELECT private.cleanup()$cron$);

COMMIT;
