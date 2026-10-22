-- DB-04, the member half of private.require_member() (contracts.md §2), now that members exists
-- (DB-10). Every api and admin_api function a member calls starts with it.
BEGIN;

-- Answers about the caller's own account, so the app knows which screen to show. They say
-- nothing about anyone else, so "not found" still looks the same for every hidden thing.
CREATE FUNCTION private.profile_required()
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RAISE SQLSTATE 'PT403' USING MESSAGE = 'profile required';
END;
$function$;

CREATE FUNCTION private.rules_required()
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RAISE SQLSTATE 'PT403' USING MESSAGE = 'rules';
END;
$function$;

-- The caller must have a live session (require_session), a complete profile, status active,
-- and have accepted exactly the current community rules (member_private.rules_version =
-- app_config.rules_version). Returns the member. VOLATILE so the planner can never skip it.
--   no profile, or no member_private row  -> PT403 'profile required' (sign-up profile step)
--   banned or pending_deletion           -> PT401 'signed out'
--   older rules                          -> PT403 'rules' (only api.accept_rules works then)
CREATE FUNCTION private.require_member()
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

  RETURN v_member;
END;
$function$;

-- DB-19's helper now applies the full member check on the member branch, as it promised.
CREATE OR REPLACE FUNCTION private.require_edge_or_member()
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid;
BEGIN
  BEGIN
    v_member := auth.uid();
  EXCEPTION
    WHEN OTHERS THEN
      PERFORM private.not_found();
  END;

  IF v_member IS NULL THEN
    PERFORM private.require_edge();
    RETURN NULL;
  END IF;

  RETURN private.require_member();
END;
$function$;

REVOKE ALL ON FUNCTION
  private.profile_required(),
  private.rules_required(),
  private.require_member(),
  private.require_edge_or_member()
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
