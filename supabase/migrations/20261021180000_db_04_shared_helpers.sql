-- DB-04: shared helpers (system architecture §4.3, AD-21, AD-28; contracts.md §2).
-- The standard errors, the session check, rate limits, the Lagos date and encrypted cursors.
-- The member half of private.require_member() (member active, rules accepted) waits for the
-- members table (DB-10); until then private.require_session() is the session check it will use.
BEGIN;

-- Standard errors. PostgREST turns SQLSTATE PTxyz into HTTP status xyz, so the app gets a real
-- status code. Every function uses these, never its own wording, so answers can't differ:
-- a block, an inactive member and a missing row all give exactly the same "not found".
CREATE FUNCTION private.signed_out()
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RAISE SQLSTATE 'PT401' USING MESSAGE = 'signed out';
END;
$function$;

CREATE FUNCTION private.not_found()
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RAISE SQLSTATE 'PT404' USING MESSAGE = 'not found';
END;
$function$;

CREATE FUNCTION private.too_many()
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RAISE SQLSTATE 'PT429' USING MESSAGE = 'too many';
END;
$function$;

CREATE FUNCTION private.bad_request()
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RAISE SQLSTATE 'PT400' USING MESSAGE = 'bad request';
END;
$function$;

-- The session check (AD-21): a signed-in caller whose session still exists. Sign-out, "log out
-- of all devices", a ban or the 30/180-day limits delete or end the session, and the next call
-- is refused even though the access token hasn't expired yet. Returns the caller's user ID.
CREATE FUNCTION private.require_session()
RETURNS uuid
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_user uuid;
  v_session uuid;
BEGIN
  BEGIN
    v_user := auth.uid();
    v_session := NULLIF(auth.jwt() ->> 'session_id', '')::uuid;
  EXCEPTION
    WHEN invalid_text_representation THEN
      v_user := NULL;
  END;

  -- Also refused here, not left to Supabase Auth alone: sessions past the 180-day limit (AD-21;
  -- the free plan can't set Auth's own time limit), and banned, deleted or anonymous logins.
  IF v_user IS NULL
    OR v_session IS NULL
    OR NOT EXISTS (
      SELECT 1
      FROM auth.sessions AS session
      JOIN auth.users AS login ON login.id = session.user_id
      WHERE session.id = v_session
        AND session.user_id = v_user
        AND (session.not_after IS NULL OR session.not_after > pg_catalog.now())
        AND session.created_at > pg_catalog.now() - interval '180 days'
        AND login.deleted_at IS NULL
        AND (login.banned_until IS NULL OR login.banned_until <= pg_catalog.now())
        AND NOT COALESCE(login.is_anonymous, false)
    )
  THEN
    PERFORM private.signed_out();
  END IF;

  RETURN v_user;
END;
$function$;

-- Rate limits. Each limited action has one row here, added by the task that adds the action.
CREATE TABLE app.rate_limits (
  action text PRIMARY KEY CHECK (action ~ '^[a-z][a-z0-9_]*$'),
  max_count integer NOT NULL CHECK (max_count > 0),
  window_seconds integer NOT NULL CHECK (window_seconds BETWEEN 1 AND 2592000)
);

-- One counter per key, action and fixed window. The key is a member ID or a keyed hash (for
-- example of a phone number or a country), never the raw value, so no number is stored here.
CREATE TABLE app.rate_buckets (
  key text NOT NULL CHECK (
    key ~ '^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|[0-9a-f]{64})$'
  ),
  action text NOT NULL REFERENCES app.rate_limits (action) ON DELETE CASCADE,
  window_start timestamptz NOT NULL,
  count integer NOT NULL CHECK (count > 0),
  PRIMARY KEY (key, action, window_start)
);

ALTER TABLE app.rate_limits ENABLE ROW LEVEL SECURITY;
CREATE POLICY rate_limits_no_direct_api_access
  ON app.rate_limits
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.rate_limits FROM PUBLIC, anon, authenticated, service_role;

ALTER TABLE app.rate_buckets ENABLE ROW LEVEL SECURITY;
CREATE POLICY rate_buckets_no_direct_api_access
  ON app.rate_buckets
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.rate_buckets FROM PUBLIC, anon, authenticated, service_role;

-- Counts one use of an action by a key and raises "too many" past the limit. The count is part
-- of the caller's transaction: if the caller raises any error afterwards, the use isn't counted.
-- So a function whose failed attempts must count (guesses, lookups, code sending, AI search)
-- must not raise after check_rate: it returns a uniform failure result instead, so the count
-- commits (contracts.md §2). An action with no limit row is a programming error and fails
-- closed. Error details go to the database log only; the caller gets "server error".
CREATE FUNCTION private.check_rate(p_key text, p_action text)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_key text := pg_catalog.lower(p_key);
  v_limit app.rate_limits%ROWTYPE;
  v_window timestamptz;
  v_count integer;
BEGIN
  SELECT * INTO v_limit FROM app.rate_limits AS rate_limit WHERE rate_limit.action = p_action;
  IF NOT FOUND THEN
    RAISE LOG 'check_rate: no limit is set for action %', p_action;
    RAISE EXCEPTION 'server error';
  END IF;

  IF v_key IS NULL
    OR v_key !~ '^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|[0-9a-f]{64})$'
  THEN
    -- The key itself is never logged: a wrong caller might have passed a raw phone number.
    RAISE LOG 'check_rate: the key for action % is not a member ID or a keyed hash', p_action;
    RAISE EXCEPTION 'server error';
  END IF;

  v_window := pg_catalog.to_timestamp(
    pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now()) / v_limit.window_seconds)
      * v_limit.window_seconds
  );

  INSERT INTO app.rate_buckets AS bucket (key, action, window_start, count)
  VALUES (v_key, p_action, v_window, 1)
  ON CONFLICT (key, action, window_start) DO UPDATE SET count = bucket.count + 1
  RETURNING bucket.count INTO v_count;

  IF v_count > v_limit.max_count THEN
    PERFORM private.too_many();
  END IF;
END;
$function$;

-- For the daily clean-up job (DB-15): deletes windows that have ended. Returns how many.
CREATE FUNCTION private.purge_rate_buckets()
RETURNS integer
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_deleted integer;
BEGIN
  DELETE FROM app.rate_buckets AS bucket
  USING app.rate_limits AS rate_limit
  WHERE rate_limit.action = bucket.action
    AND bucket.window_start + pg_catalog.make_interval(secs => rate_limit.window_seconds)
      <= pg_catalog.now();
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  RETURN v_deleted;
END;
$function$;

-- The Lagos date (posts carry dates, never times; AD-28). Lagos is UTC+1 all year.
CREATE FUNCTION private.lagos_date(p_at timestamptz DEFAULT pg_catalog.now())
RETURNS date
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT (p_at AT TIME ZONE 'Africa/Lagos')::date;
$function$;

-- URL-safe base64 without padding, for cursors in addresses and request bodies.
CREATE FUNCTION private.b64url_encode(p_data bytea)
RETURNS text
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.translate(pg_catalog.encode(p_data, 'base64'), E'+/=\n', '-_');
$function$;

CREATE FUNCTION private.b64url_decode(p_text text)
RETURNS bytea
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.decode(
    pg_catalog.rpad(
      pg_catalog.translate(p_text, '-_', '+/'),
      ((pg_catalog.length(p_text) + 3) / 4) * 4,
      '='
    ),
    'base64'
  );
$function$;

-- Encrypted cursors (AD-28). A cursor is base64url(tag || ciphertext || mac):
--   tag        the key's 12-digit ID, so decoding picks the key without trying each one;
--   ciphertext OpenPGP symmetric encryption (random session key, AES-256) of the kind, the viewer
--              and the position, so a cursor reveals nothing;
--   mac        HMAC-SHA256 over tag and ciphertext with a key derived from the cursor key, checked
--              before anything is decrypted, so a changed or crafted cursor is refused cheaply and
--              never reaches the decryption settings an attacker could write (security review M2).
-- Keys are Vault secrets named 'cursor_key:<YYYYMMDDHHMM>' holding at least 64 characters; other
-- names and short values are ignored. The newest key (highest name) makes cursors; any key still in
-- Vault reads them, so a rotation doesn't break open lists. Rotate: add a new key; after a day,
-- delete the old one. A deleted key reads nothing.
-- A cursor is bound to its kind and to its viewer: p_kind names the list and what it lists
-- ('place_posts:' || place ID), and a cursor made for one viewer is refused for another.
CREATE FUNCTION private.cursor_keys()
RETURNS TABLE (tag text, secret text)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.substr(vault_secret.name, 12), vault_secret.decrypted_secret
  FROM vault.decrypted_secrets AS vault_secret
  WHERE vault_secret.name ~ '^cursor_key:[0-9]{12}$'
    AND vault_secret.decrypted_secret IS NOT NULL
    AND pg_catalog.length(vault_secret.decrypted_secret) >= 64;
$function$;

CREATE FUNCTION private.encode_cursor(p_kind text, p_position jsonb)
RETURNS text
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_key record;
  v_body bytea;
BEGIN
  IF p_kind IS NULL THEN
    RAISE EXCEPTION 'server error';
  END IF;

  SELECT * INTO v_key FROM private.cursor_keys() AS cursor_key ORDER BY cursor_key.tag DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE LOG 'encode_cursor: no usable cursor key in Vault';
    RAISE EXCEPTION 'server error';
  END IF;

  v_body := pg_catalog.convert_to(v_key.tag, 'UTF8')
    || extensions.pgp_sym_encrypt(
      pg_catalog.jsonb_build_object('k', p_kind, 'v', auth.uid(), 'p', p_position)::text,
      v_key.secret,
      'cipher-algo=aes256, s2k-mode=1'
    );

  RETURN private.b64url_encode(
    v_body
    || extensions.hmac(v_body, extensions.hmac('cursor-mac', v_key.secret, 'sha256'), 'sha256')
  );
END;
$function$;

-- Returns the position for a cursor made by encode_cursor with the same kind for the same viewer;
-- null for no cursor (the first page); "bad request" for anything else. Callers still check the
-- type of every field in the returned position.
CREATE FUNCTION private.decode_cursor(p_kind text, p_cursor text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_data bytea;
  v_tag text;
  v_secret text;
  v_body bytea;
  v_mac_key bytea;
  v_payload jsonb;
BEGIN
  IF p_cursor IS NULL THEN
    RETURN NULL;
  END IF;

  IF pg_catalog.length(p_cursor) > 2000 OR p_cursor !~ '^[A-Za-z0-9_-]+$' THEN
    PERFORM private.bad_request();
  END IF;

  BEGIN
    v_data := private.b64url_decode(p_cursor);
    v_tag := pg_catalog.convert_from(pg_catalog.substr(v_data, 1, 12), 'UTF8');
  EXCEPTION
    WHEN OTHERS THEN
      PERFORM private.bad_request();
  END;

  IF pg_catalog.length(v_data) < 12 + 32 + 1 OR v_tag !~ '^[0-9]{12}$' THEN
    PERFORM private.bad_request();
  END IF;

  SELECT cursor_key.secret INTO v_secret FROM private.cursor_keys() AS cursor_key WHERE cursor_key.tag = v_tag;
  IF NOT FOUND THEN
    PERFORM private.bad_request();
  END IF;

  -- Compare MACs by comparing their HMACs, so the time taken says nothing about where they differ.
  v_body := pg_catalog.substr(v_data, 1, pg_catalog.length(v_data) - 32);
  v_mac_key := extensions.hmac('cursor-mac', v_secret, 'sha256');
  IF extensions.hmac(pg_catalog.substr(v_data, pg_catalog.length(v_data) - 31), v_mac_key, 'sha256')
    IS DISTINCT FROM extensions.hmac(extensions.hmac(v_body, v_mac_key, 'sha256'), v_mac_key, 'sha256')
  THEN
    PERFORM private.bad_request();
  END IF;

  BEGIN
    v_payload := extensions.pgp_sym_decrypt(pg_catalog.substr(v_body, 13), v_secret)::jsonb;
  EXCEPTION
    WHEN OTHERS THEN
      PERFORM private.bad_request();
  END;

  IF v_payload IS NULL
    OR pg_catalog.jsonb_typeof(v_payload) IS DISTINCT FROM 'object'
    OR (v_payload ->> 'k') IS DISTINCT FROM p_kind
    OR (v_payload ->> 'v') IS DISTINCT FROM auth.uid()::text
  THEN
    PERFORM private.bad_request();
  END IF;

  RETURN v_payload -> 'p';
END;
$function$;

REVOKE ALL ON FUNCTION
  private.signed_out(),
  private.not_found(),
  private.too_many(),
  private.bad_request(),
  private.require_session(),
  private.check_rate(text, text),
  private.purge_rate_buckets(),
  private.lagos_date(timestamptz),
  private.b64url_encode(bytea),
  private.b64url_decode(text),
  private.cursor_keys(),
  private.encode_cursor(text, jsonb),
  private.decode_cursor(text, text)
FROM PUBLIC, anon, authenticated, service_role;

-- The first cursor key, made inside the database so its value never appears in Git or the
-- migration history. Each environment gets its own; an environment that has one keeps it.
DO $do$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM vault.secrets AS secret WHERE pg_catalog.starts_with(secret.name, 'cursor_key:')
  ) THEN
    PERFORM vault.create_secret(
      pg_catalog.encode(extensions.gen_random_bytes(32), 'hex'),
      'cursor_key:' || pg_catalog.to_char(pg_catalog.now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MI'),
      'NOW cursor key (DB-04, AD-28)'
    );
  END IF;
END;
$do$;

COMMIT;
