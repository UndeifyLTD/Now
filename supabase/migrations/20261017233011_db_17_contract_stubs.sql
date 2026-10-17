BEGIN;

CREATE FUNCTION private.notify(p_member uuid, p_type text, p_ref uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RETURN;
END;
$function$;

CREATE FUNCTION private.log_event(p_name text, p_props jsonb)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RETURN;
END;
$function$;

CREATE FUNCTION private.seed_inbox(p_follower uuid, p_author uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RETURN;
END;
$function$;

CREATE FUNCTION private.drop_from_inbox(p_member uuid, p_author uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RETURN;
END;
$function$;

REVOKE ALL ON FUNCTION private.notify(uuid, text, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.log_event(text, jsonb) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.seed_inbox(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.drop_from_inbox(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;

COMMIT;