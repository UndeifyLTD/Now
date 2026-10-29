-- DB-64: team accounts and founding posters (FR-TEAM-01, FR-TEAM-03, FR-PROF-11; decisions 0006
-- and 0007). A founder marks a member account as a team account (the "NOW team" badge, which
-- every feed item and comment already carries as is_team), a founding poster, or back to an
-- ordinary member, through Tolu's private.mark_cohort, so the badge and the cohort can't disagree.
-- Founders only: the badge tells people an account speaks for NOW, so a moderator's login must
-- not be able to hand it out. Every change is in the audit log with the account and a reason.
--
-- Beta measures leave out founding posters and team accounts by the cohort stamped on each
-- analytics event (DB-46). Events recorded before the marking carry the old cohort, so the
-- member's earlier events are re-stamped too; otherwise an account marked a day late stays in
-- that day's measures. Proposed contract change for Tolu (analytics.events is his table).
-- Drafted by Junior for Isaac, 2026-10-30.
BEGIN;

-- p_cohort: 'team', 'founding_poster' or 'member'. Returns {"cohort", "is_team", "events"}, where
-- events is how many of the member's analytics events were re-stamped.
CREATE FUNCTION admin_api.mark_cohort(p_member uuid, p_cohort text, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_events integer;
BEGIN
  PERFORM private.require_staff('cohort_marked', pg_catalog.array_remove(ARRAY[p_member], NULL), p_reason, true);
  IF p_member IS NULL OR p_reason IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  -- Checks the cohort (bad request) and the member (not found).
  PERFORM private.mark_cohort(p_member, p_cohort, p_cohort = 'team');
  UPDATE analytics.events AS event SET cohort = p_cohort
  WHERE event.analytics_id = private.analytics_id(p_member) AND event.cohort IS DISTINCT FROM p_cohort;
  GET DIAGNOSTICS v_events = ROW_COUNT;
  RETURN pg_catalog.jsonb_build_object('cohort', p_cohort, 'is_team', p_cohort = 'team', 'events', v_events);
END;
$function$;

REVOKE ALL ON FUNCTION admin_api.mark_cohort(uuid, text, text) FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin_api.mark_cohort(uuid, text, text) TO authenticated;

COMMIT;
