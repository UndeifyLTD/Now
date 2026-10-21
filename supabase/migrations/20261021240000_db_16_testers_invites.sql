-- DB-16: the beta tester list and member invites (EC-125, EC-80, FR-PROF-08, FR-TEAM-04).
-- Drafted by Junior for Tolu, 2026-10-21.
BEGIN;

-- DB-01 took every schema right away from service_role. The founder script and the SMS hook
-- use the service key to reach the three admin_api functions below, so service_role may now
-- use the admin_api schema; it can still run only the functions granted to it by name.
GRANT USAGE ON SCHEMA admin_api TO service_role;

-- Founder-only, through scripts/beta-testers.mjs with the service key, which the app never has.
-- Numbers arrive as parameters in E.164 digits and are stored only as private.identity_hmac
-- hashes (DB-11), so the tester list never holds a number. Returns how many were added.
CREATE FUNCTION admin_api.add_beta_testers(p_phones text[])
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_added integer;
BEGIN
  IF p_phones IS NULL OR pg_catalog.cardinality(p_phones) NOT BETWEEN 1 AND 500 THEN
    PERFORM private.bad_request();
  END IF;

  INSERT INTO app.beta_testers (phone_hmac)
  SELECT DISTINCT private.identity_hmac(phone) FROM unnest(p_phones) AS phone
  ON CONFLICT (phone_hmac) DO NOTHING;
  GET DIAGNOSTICS v_added = ROW_COUNT;
  RETURN v_added;
END;
$function$;

CREATE FUNCTION admin_api.remove_beta_testers(p_phones text[])
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_removed integer;
BEGIN
  IF p_phones IS NULL OR pg_catalog.cardinality(p_phones) NOT BETWEEN 1 AND 500 THEN
    PERFORM private.bad_request();
  END IF;

  DELETE FROM app.beta_testers AS tester
  WHERE tester.phone_hmac IN (SELECT private.identity_hmac(phone) FROM unnest(p_phones) AS phone);
  GET DIAGNOSTICS v_removed = ROW_COUNT;
  RETURN v_removed;
END;
$function$;

-- For the SMS hook (send-sms, service key only): may a code go to this number? In the beta,
-- only to testers (EC-125). The answer stays on the server: the person asking always sees the
-- same "invite-only beta" response whether or not a code is sent (EC-80), and anything that
-- isn't a canonical number is simply "no". Limits per number and per country are send-sms's,
-- through check_rate.
CREATE FUNCTION admin_api.sms_allowed(p_phone text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_hash text;
BEGIN
  BEGIN
    v_hash := private.identity_hmac(p_phone);
  EXCEPTION
    WHEN OTHERS THEN
      RETURN false;
  END;
  RETURN EXISTS (SELECT 1 FROM app.beta_testers AS tester WHERE tester.phone_hmac = v_hash);
END;
$function$;

-- Invite codes: 16 characters from an alphabet without look-alikes (no 0, O, 1, I, l), drawn
-- from random bytes with rejection sampling so every character is equally likely (about 93 bits).
CREATE FUNCTION private.new_invite_code()
RETURNS text
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_alphabet constant text := '23456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
  v_size constant integer := 57;
  v_limit constant integer := 228; -- the largest multiple of 57 below 256
  v_code text := '';
  v_bytes bytea;
  v_byte integer;
  v_index integer;
BEGIN
  WHILE pg_catalog.length(v_code) < 16 LOOP
    v_bytes := extensions.gen_random_bytes(32);
    FOR v_index IN 0 .. 31 LOOP
      v_byte := pg_catalog.get_byte(v_bytes, v_index);
      IF v_byte < v_limit AND pg_catalog.length(v_code) < 16 THEN
        v_code := v_code || pg_catalog.substr(v_alphabet, (v_byte % v_size) + 1, 1);
      END IF;
    END LOOP;
  END LOOP;
  RETURN v_code;
END;
$function$;

-- Proposed limits for Tolu to confirm: 5 invites a day per member, each valid 14 days.
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('create_invite', 5, 86400)
ON CONFLICT (action) DO NOTHING;

-- A member's invite link and QR code (FR-PROF-08; the app draws the QR code from the link).
-- The member is the invite group moderators see (FR-TEAM-04). Returns the code and the date it
-- expires.
CREATE FUNCTION api.create_invite()
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid;
  v_code text;
  v_expires timestamptz := pg_catalog.now() + interval '14 days';
BEGIN
  v_member := private.require_member();
  PERFORM private.check_rate(v_member::text, 'create_invite');

  LOOP
    v_code := private.new_invite_code();
    BEGIN
      INSERT INTO app.invites (code, inviter_id, expires_at) VALUES (v_code, v_member, v_expires);
      EXIT;
    EXCEPTION
      WHEN unique_violation THEN
        NULL; -- astronomically unlikely; draw another
    END;
  END LOOP;

  RETURN pg_catalog.jsonb_build_object('code', v_code, 'expires_on', private.lagos_date(v_expires));
END;
$function$;

REVOKE ALL ON FUNCTION
  admin_api.add_beta_testers(text[]),
  admin_api.remove_beta_testers(text[]),
  admin_api.sms_allowed(text),
  private.new_invite_code(),
  api.create_invite()
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
  admin_api.add_beta_testers(text[]),
  admin_api.remove_beta_testers(text[]),
  admin_api.sms_allowed(text)
TO service_role;
GRANT EXECUTE ON FUNCTION api.create_invite() TO authenticated;

COMMIT;
