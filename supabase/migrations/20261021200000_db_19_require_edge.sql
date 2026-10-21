-- DB-19: the edge function's secret (system architecture §4.6, §6.1, EC-72; contracts.md §2).
-- Guests reach NOW only through CloudFront, AWS WAF and the `edge` function (BE-23), which calls
-- Supabase as a guest with a secret header. Every guest function starts with
-- private.require_edge(), so a direct call with the public key gets "not found": nobody can go
-- around the WAF limits, the concurrency brake or the bill protection, and visitors' addresses
-- never reach Supabase's logs.
BEGIN;

-- Keys are Vault secrets named 'edge_key:<YYYYMMDDHHMM>' of at least 64 characters; other names
-- and short values are ignored. Every listed key is accepted, so a rotation runs with two:
-- add a new key, give it to the edge function (Parameter Store), then delete the old one.
CREATE FUNCTION private.edge_keys()
RETURNS TABLE (tag text, secret text)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.substr(vault_secret.name, 10), vault_secret.decrypted_secret
  FROM vault.decrypted_secrets AS vault_secret
  WHERE vault_secret.name ~ '^edge_key:[0-9]{12}$'
    AND vault_secret.decrypted_secret IS NOT NULL
    AND pg_catalog.length(vault_secret.decrypted_secret) >= 64;
$function$;

-- Raises "not found" unless the request carries a current key in the `x-now-edge-key` header
-- and no member identity (the edge function strips tokens and never acts for a member).
-- Functions open to members as well call it only when there is no signed-in member.
-- The header is compared as SHA-256 digests, so the time taken says nothing about the key.
CREATE FUNCTION private.require_edge()
RETURNS void
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_given text;
  v_member uuid;
BEGIN
  BEGIN
    v_given := NULLIF(pg_catalog.current_setting('request.headers', true), '')::jsonb ->> 'x-now-edge-key';
    v_member := auth.uid();
  EXCEPTION
    WHEN OTHERS THEN
      v_given := NULL;
  END;

  IF v_given IS NULL
    OR v_member IS NOT NULL
    OR pg_catalog.length(v_given) NOT BETWEEN 64 AND 256
    OR NOT EXISTS (
      SELECT 1
      FROM private.edge_keys() AS edge_key
      WHERE extensions.digest(edge_key.secret, 'sha256') = extensions.digest(v_given, 'sha256')
    )
  THEN
    PERFORM private.not_found();
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION private.edge_keys(), private.require_edge()
FROM PUBLIC, anon, authenticated, service_role;

-- The first key, made inside the database so its value never appears in Git or the migration
-- history. A founder copies it from Vault into the edge function's Parameter Store entry when
-- BE-23 is set up. Each environment gets its own; an environment that has one keeps it.
DO $do$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM vault.secrets AS secret WHERE secret.name ~ '^edge_key:[0-9]{12}$'
  ) THEN
    PERFORM vault.create_secret(
      pg_catalog.encode(extensions.gen_random_bytes(32), 'hex'),
      'edge_key:' || pg_catalog.to_char(pg_catalog.now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MI'),
      'NOW edge function secret header (DB-19, EC-72)'
    );
  END IF;
END;
$do$;

COMMIT;
