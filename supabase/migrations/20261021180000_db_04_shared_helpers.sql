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

  IF v_user IS NULL
    OR v_session IS NULL
    OR NOT EXISTS (
      SELECT 1
      FROM auth.sessions AS session
      WHERE session.id = v_session
        AND session.user_id = v_user
        AND (session.not_after IS NULL OR session.not_after > pg_catalog.now())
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

-- Counts one use of an action by a key and raises "too many" past the limit. A refused call
-- rolls back with its transaction, so refusals don't extend the wait. An action with no limit
-- row is a programming error and fails closed.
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
    RAISE EXCEPTION 'check_rate: no limit is set for action %', p_action;
  END IF;

  IF v_key IS NULL
    OR v_key !~ '^([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}|[0-9a-f]{64})$'
  THEN
    RAISE EXCEPTION 'check_rate: the key must be a member ID or a keyed hash';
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

-- Encrypted cursors (AD-28): OpenPGP symmetric encryption adds a random session key and an
-- integrity check, so a cursor reveals nothing and a changed one is refused. Keys live in Supabase
-- Vault as secrets named 'cursor_key:<YYYYMMDDHHMM>'. A cursor is made with the newest key (the
-- highest name) and read with any key still in Vault, so a rotation doesn't break open feeds.
-- Rotate: add a new key; after the longest a cursor stays useful (a day), delete the old one.
-- A deleted key reads nothing. p_kind names the list ('following_feed'), so a cursor from one
-- list can't be replayed against another.
CREATE FUNCTION private.encode_cursor(p_kind text, p_position jsonb)
RETURNS text
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_key text;
BEGIN
  SELECT secret.decrypted_secret
  INTO v_key
  FROM vault.decrypted_secrets AS secret
  WHERE pg_catalog.starts_with(secret.name, 'cursor_key:')
  ORDER BY secret.name DESC
  LIMIT 1;

  IF v_key IS NULL THEN
    RAISE EXCEPTION 'encode_cursor: no cursor key in Vault';
  END IF;

  RETURN private.b64url_encode(
    extensions.pgp_sym_encrypt(
      pg_catalog.jsonb_build_object('k', p_kind, 'p', p_position)::text,
      v_key,
      'cipher-algo=aes256'
    )
  );
END;
$function$;

-- Returns the position for a cursor made by encode_cursor with the same kind; null for no cursor
-- (the first page); "bad request" for anything changed, foreign, made with a deleted key or
-- made for another kind of list.
CREATE FUNCTION private.decode_cursor(p_kind text, p_cursor text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_data bytea;
  v_key record;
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
  EXCEPTION
    WHEN OTHERS THEN
      PERFORM private.bad_request();
  END;

  FOR v_key IN
    SELECT secret.decrypted_secret
    FROM vault.decrypted_secrets AS secret
    WHERE pg_catalog.starts_with(secret.name, 'cursor_key:')
    ORDER BY secret.name DESC
  LOOP
    BEGIN
      v_payload := extensions.pgp_sym_decrypt(v_data, v_key.decrypted_secret)::jsonb;
      EXIT;
    EXCEPTION
      WHEN OTHERS THEN
        v_payload := NULL; -- not this key: try the next one
    END;
  END LOOP;

  IF v_payload IS NULL OR (v_payload ->> 'k') IS DISTINCT FROM p_kind THEN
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
