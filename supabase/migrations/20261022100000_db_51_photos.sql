-- DB-51: photo records and upload tickets (system architecture §4.5; contracts.md §2, §4, §6).
-- The app asks for upload tickets, sends each photo with its ticket to the `img` function (BE-20),
-- gets back a signed receipt, and hands the receipts to create_post (DB-32), which checks them
-- with private.verify_receipt. The `img` function never touches the database: tickets and
-- receipts are the only link, each signed with its own key (HMAC-SHA256).
-- One table, not two: the function can't write here, so a separate upload_tickets table could
-- never learn a ticket was used. A photo row's status carries the whole life of the photo.
-- Drafted by Junior for Isaac, 2026-10-22.
BEGIN;

-- A photo, from the moment its ticket is issued.
--   ticketed  a ticket was issued; the file may or may not have arrived
--   attached  a receipt was used for it (once, by its owner)
--   deleting  waiting for its files to be deleted from S3 (BE-26 drains these and deletes the row)
-- owner_id has no cascade: a member can't be purged while photo rows remain, so a purge that
-- forgot the photos (DB-65) fails loudly instead of leaving the member's files in S3.
-- created_at is an exact time for internal use (the clean-up); the API never returns it.
CREATE TABLE app.photos (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES app.members (id),
  status text NOT NULL DEFAULT 'ticketed' CHECK (status IN ('ticketed', 'attached', 'deleting')),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);
CREATE INDEX photos_owner_idx ON app.photos (owner_id, status);
CREATE INDEX photos_ticketed_idx ON app.photos (created_at) WHERE status = 'ticketed';

ALTER TABLE app.photos ENABLE ROW LEVEL SECURITY;
CREATE POLICY photos_no_direct_api_access
  ON app.photos
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.photos FROM PUBLIC, anon, authenticated, service_role;

-- Keys are Vault secrets named 'photo_ticket_key:<YYYYMMDDHHMM>' and
-- 'photo_receipt_key:<YYYYMMDDHHMM>', 64 to 256 characters; other names and lengths are ignored.
-- The newest ticket key signs tickets; any listed receipt key verifies receipts, so deleting a key
-- retires it (RV3-15). Both are copied into the `img` function's Parameter Store entry (BE-20).
-- Rotate in this order, because a new ticket key signs the moment it is in Vault, while a receipt
-- key is only trusted here once it is in Vault:
--   ticket key   give it to the function first, then add it to Vault; delete the old one 10 minutes later
--   receipt key  add it to Vault first, then give it to the function; delete the old one 1 hour later
-- Copy keys without echoing them (FND-11 runbook), never by pasting.
CREATE FUNCTION private.photo_keys(p_family text)
RETURNS TABLE (tag text, secret text)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.substr(vault_secret.name, pg_catalog.length(p_family) + 2), vault_secret.decrypted_secret
  FROM vault.decrypted_secrets AS vault_secret
  WHERE p_family IN ('photo_ticket_key', 'photo_receipt_key')
    AND vault_secret.name ~ ('^' || p_family || ':[0-9]{12}$')
    AND vault_secret.decrypted_secret IS NOT NULL
    AND pg_catalog.length(vault_secret.decrypted_secret) BETWEEN 64 AND 256;
$function$;

-- A signed token: base64url(payload) '.' base64url(HMAC-SHA256(secret, payload)), no padding.
-- The payload is '|'-separated and starts with its kind, so a ticket can never pass as a receipt:
--   ticket   t1|photo_id|owner_id|expires (Unix seconds)|max bytes|key tag
--   receipt  r1|photo_id|owner_id|expires (Unix seconds)|key tag
-- IDs are lower-case. The test vectors in supabase/tests/db_51_photos.sql were computed with
-- Node's crypto, so the `img` function (BE-20) can check its code against the same strings.
CREATE FUNCTION private.sign_photo_token(p_payload text, p_secret text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.b64url_encode(pg_catalog.convert_to(p_payload, 'UTF8'))
    || '.' || private.b64url_encode(extensions.hmac(p_payload, p_secret, 'sha256'));
$function$;

-- Limits approved by Isaac with the DB-51 plan (2026-10-22): 20 tickets an hour per member, and
-- at most 10 photos waiting for a post at a time (1 to 5 per post, FR-POST-01).
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('photo_upload', 20, 3600)
ON CONFLICT (action) DO NOTHING;

-- Upload tickets for 1 to 5 photos (system architecture §4.5). Each ticket is valid for 10 minutes,
-- for one photo, for this member, for at most 3 MB. Returns
--   {"status": "created", "uploads": [{"photo_id": ..., "ticket": ...}, ...]}
-- or {"status": "read_only"} while the app is read-only, {"status": "posting_paused"} while a
-- strike pauses the member's posting, or {"status": "too_many_open"} when the member already has
-- 10 photos waiting for a post (they are cleaned up after 24 hours).
CREATE FUNCTION api.request_photo_uploads(p_count integer)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid;
  v_key record;
  v_expires bigint := pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now()))::bigint + 600;
  v_photo uuid;
  v_uploads jsonb := '[]'::jsonb;
BEGIN
  v_member := private.require_member();

  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;

  -- A paused member can't post, so their uploads would only fill S3.
  IF EXISTS (
    SELECT 1 FROM app.member_private AS member
    WHERE member.member_id = v_member AND member.posting_paused_until > pg_catalog.now()
  ) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'posting_paused');
  END IF;

  IF p_count IS NULL OR p_count NOT BETWEEN 1 AND 5 THEN
    PERFORM private.bad_request();
  END IF;

  -- Two calls at the same moment can pass this check together; the hourly limit still bounds them.
  IF (
    SELECT pg_catalog.count(*) FROM app.photos AS photo
    WHERE photo.owner_id = v_member AND photo.status = 'ticketed'
  ) + p_count > 10 THEN
    RETURN pg_catalog.jsonb_build_object('status', 'too_many_open');
  END IF;

  FOR i IN 1 .. p_count LOOP
    PERFORM private.check_rate(v_member::text, 'photo_upload');
  END LOOP;

  SELECT * INTO v_key FROM private.photo_keys('photo_ticket_key') AS photo_key ORDER BY photo_key.tag DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE LOG 'request_photo_uploads: no usable photo_ticket_key in Vault';
    RAISE EXCEPTION 'server error';
  END IF;

  FOR i IN 1 .. p_count LOOP
    INSERT INTO app.photos (owner_id) VALUES (v_member) RETURNING id INTO v_photo;
    v_uploads := v_uploads || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
      'photo_id', v_photo,
      'ticket', private.sign_photo_token(
        pg_catalog.concat_ws('|', 't1', v_photo, v_member, v_expires, 3145728, v_key.tag),
        v_key.secret
      )
    ));
  END LOOP;

  RETURN pg_catalog.jsonb_build_object('status', 'created', 'uploads', v_uploads);
END;
$function$;

-- For create_post (DB-32; contracts.md §2): checks a receipt from the `img` function and claims
-- its photo for the member. A receipt works once, for its owner, before it expires, and only while
-- its photo is waiting for a post. Every failure is the same "bad request", so nothing about other
-- members' photos leaks. The claim is part of the caller's transaction: if create_post fails
-- afterwards, the photo stays unclaimed and the receipt can be used again. Two posts racing with
-- one receipt can't both win: the second waits on the row and then finds it already attached.
CREATE FUNCTION private.verify_receipt(p_receipt text, p_member uuid)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_uuid constant text := '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$';
  v_parts text[];
  v_payload text;
  v_fields text[];
  v_secret text;
  v_photo uuid;
BEGIN
  IF p_receipt IS NULL OR p_member IS NULL OR pg_catalog.length(p_receipt) > 512 THEN
    PERFORM private.bad_request();
  END IF;

  v_parts := pg_catalog.string_to_array(p_receipt, '.');
  IF pg_catalog.cardinality(v_parts) <> 2 THEN
    PERFORM private.bad_request();
  END IF;

  BEGIN
    v_payload := pg_catalog.convert_from(private.b64url_decode(v_parts[1]), 'UTF8');
  EXCEPTION
    WHEN OTHERS THEN
      v_payload := NULL;
  END;
  v_fields := pg_catalog.string_to_array(v_payload, '|');

  IF v_payload IS NULL
    OR pg_catalog.cardinality(v_fields) <> 5
    OR v_fields[1] <> 'r1'
    OR v_fields[2] !~ v_uuid
    OR v_fields[3] !~ v_uuid
    OR v_fields[4] !~ '^[0-9]{1,12}$'
    OR v_fields[5] !~ '^[0-9]{12}$'
  THEN
    PERFORM private.bad_request();
  END IF;

  SELECT photo_key.secret INTO v_secret
  FROM private.photo_keys('photo_receipt_key') AS photo_key
  WHERE photo_key.tag = v_fields[5];

  -- The whole token is rebuilt from the payload and compared as SHA-256 digests, so a
  -- re-encoded payload is refused and the time taken says nothing about the signature.
  IF v_secret IS NULL
    OR extensions.digest(p_receipt, 'sha256')
      <> extensions.digest(private.sign_photo_token(v_payload, v_secret), 'sha256')
    OR v_fields[3]::uuid <> p_member
    OR v_fields[4]::bigint <= EXTRACT(epoch FROM pg_catalog.now())
    -- Receipts last 1 hour; a later expiry means the signer is wrong (a minute's clock skew allowed).
    OR v_fields[4]::bigint > EXTRACT(epoch FROM pg_catalog.now()) + 3660
  THEN
    PERFORM private.bad_request();
  END IF;

  UPDATE app.photos AS photo
  SET status = 'attached'
  WHERE photo.id = v_fields[2]::uuid
    AND photo.owner_id = p_member
    AND photo.status = 'ticketed'
  RETURNING photo.id INTO v_photo;

  IF v_photo IS NULL THEN
    PERFORM private.bad_request();
  END IF;

  RETURN v_photo;
END;
$function$;

-- For the daily clean-up job (DB-15): photos still waiting for a post after 24 hours go to the
-- deletion queue. Their receipts (1 hour) have long expired. Returns how many.
-- shortcut: the files stay in S3 until BE-26 drains 'deleting' rows; BE-20 adds an S3 lifecycle
-- rule on incoming/ as a backstop.
CREATE FUNCTION private.expire_unattached_photos()
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_expired integer;
BEGIN
  UPDATE app.photos AS photo
  SET status = 'deleting'
  WHERE photo.status = 'ticketed'
    AND photo.created_at <= pg_catalog.now() - interval '24 hours';
  GET DIAGNOSTICS v_expired = ROW_COUNT;
  RETURN v_expired;
END;
$function$;

REVOKE ALL ON FUNCTION
  private.photo_keys(text),
  private.sign_photo_token(text, text),
  api.request_photo_uploads(integer),
  private.verify_receipt(text, uuid),
  private.expire_unattached_photos()
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION api.request_photo_uploads(integer) TO authenticated;

-- The first keys, made inside the database so their values never appear in Git or the migration
-- history. A founder copies them from Vault into the `img` function's Parameter Store entry when
-- BE-20 is set up. Each environment gets its own; an environment with usable ones keeps them.
DO $do$
DECLARE
  v_family text;
BEGIN
  FOREACH v_family IN ARRAY ARRAY['photo_ticket_key', 'photo_receipt_key'] LOOP
    IF NOT EXISTS (SELECT 1 FROM private.photo_keys(v_family)) THEN
      PERFORM vault.create_secret(
        pg_catalog.encode(extensions.gen_random_bytes(32), 'hex'),
        v_family || ':' || pg_catalog.to_char(pg_catalog.now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MI'),
        'NOW photo upload ' || pg_catalog.split_part(v_family, '_', 2) || ' signing key (DB-51)'
      );
    END IF;
  END LOOP;
END;
$do$;

COMMIT;
