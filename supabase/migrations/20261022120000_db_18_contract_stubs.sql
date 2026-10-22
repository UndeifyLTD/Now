-- DB-18: Isaac's contract stubs (contracts.md §2), so Tolu's posting and totals code can call
-- them from M1. Each stub has the final signature AND the final properties the real function
-- needs (volatility, strictness, security, search_path), so DB-26, DB-62 and DB-63 replace the
-- body only. supabase/tests/db_18_contract_stubs.sql is the contract both versions must pass.
--
-- Every stub is tagged with a comment starting "contract stub:". No tagged function may remain
-- at the pre-beta sign-off (SEC-33): a stub answering in production lets every risky post through.
BEGIN;

-- Real version (DB-26) writes post_audience, so it must be VOLATILE.
CREATE FUNCTION private.take_audience_snapshot(p_post uuid)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  -- Public, Friends and Only me need no snapshot; lists and picks arrive with DB-25 to DB-27.
  RETURN;
END;
$function$;

-- Real version (DB-63) reads accounts and abuse signals: STABLE, not IMMUTABLE. Not STRICT, so a
-- null input never turns into a null weight inside a total.
CREATE FUNCTION private.signal_weight(p_member uuid, p_place uuid)
RETURNS numeric
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RETURN 1;
END;
$function$;

-- Real version (DB-62) reads the word list from app_config: STABLE, not IMMUTABLE. Not STRICT:
-- empty text is never risky, and a null answer would break "IF NOT check_risky_text(...)".
CREATE FUNCTION private.check_risky_text(p_text text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RETURN false;
END;
$function$;

REVOKE ALL ON FUNCTION private.take_audience_snapshot(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.signal_weight(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.check_risky_text(text) FROM PUBLIC, anon, authenticated, service_role;

COMMENT ON FUNCTION private.take_audience_snapshot(uuid) IS 'contract stub: replaced by DB-26';
COMMENT ON FUNCTION private.signal_weight(uuid, uuid) IS 'contract stub: replaced by DB-63';
COMMENT ON FUNCTION private.check_risky_text(text) IS 'contract stub: replaced by DB-62';

-- Tolu's DB-17 stubs get the same tag, so the sign-off check sees every stub.
COMMENT ON FUNCTION private.notify(uuid, text, uuid) IS 'contract stub: replaced by DB-44';
COMMENT ON FUNCTION private.log_event(text, jsonb) IS 'contract stub: replaced by DB-46';
COMMENT ON FUNCTION private.seed_inbox(uuid, uuid) IS 'contract stub: replaced by DB-41';
COMMENT ON FUNCTION private.drop_from_inbox(uuid, uuid) IS 'contract stub: replaced by DB-41';

COMMIT;
