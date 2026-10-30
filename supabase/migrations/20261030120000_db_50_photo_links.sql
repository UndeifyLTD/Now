-- DB-50: photo link signing (system architecture §4.5, F-16; AD-29; NFR-SEC-16; RV1-08, RV3-15,
-- RV3-24). Replaces DB-41's stub with the same signature: private.sign_photo_url(viewer, photo,
-- size) returns a signed link only after the viewer may see the photo, and null otherwise, so a
-- feed simply leaves the photo out. private.sign_photo_export_url signs the 7-day links for a
-- member's own photos in their data export (BE-06, served through BE-26).
--
-- A link is a path the app and web put after the photo host they are built with:
--   /v1/{photo_id}/{s|l}?e={expires}&k={key tag}&s={signature}     (viewing, 30-60 minutes)
--   /x1/{photo_id}/l?e={expires}&k={key tag}&s={signature}         (export, 7 days)
-- signature = base64url(HMAC-SHA256(key, '{path without the leading slash}|{expires}|{key tag}')),
-- no padding; expires is Unix seconds. The two paths use different keys, so a viewing key can
-- never sign an export link or the other way round, and neither can pass as an upload ticket or
-- receipt (whose payloads start "t1|" and "r1|"). The CloudFront Function (BE-21) checks the
-- signature and expiry before the cache; the test vectors in supabase/tests/db_50_photo_links.sql
-- were computed with Node's crypto so it can check its code against the same strings.
-- Drafted by Junior for Isaac, 2026-10-30.
BEGIN;

-- The link families join DB-51's key families: Vault secrets 'photo_link_key:<YYYYMMDDHHMM>' and
-- 'photo_export_key:<YYYYMMDDHHMM>'. The newest key signs. CloudFront's key store holds the keys
-- it accepts, so it decides when a key is retired (a retired key verifies nothing). Rotate:
--   link key    add it to CloudFront's key store first, then to Vault; remove the old one from
--               Vault, and from the key store 1 hour later (the longest a link lives)
--   export key  the same, removing the old one from the key store 7 days later
CREATE OR REPLACE FUNCTION private.photo_keys(p_family text)
RETURNS TABLE (tag text, secret text)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.substr(vault_secret.name, pg_catalog.length(p_family) + 2), vault_secret.decrypted_secret
  FROM vault.decrypted_secrets AS vault_secret
  WHERE p_family IN ('photo_ticket_key', 'photo_receipt_key', 'photo_link_key', 'photo_export_key')
    AND vault_secret.name ~ ('^' || p_family || ':[0-9]{12}$')
    AND vault_secret.decrypted_secret IS NOT NULL
    AND pg_catalog.length(vault_secret.decrypted_secret) BETWEEN 64 AND 256;
$function$;

-- '/{path}?e=..&k=..&s=..' signed with the newest key of p_family; null (and a log line) with no
-- usable key, so a missing key drops photos from pages instead of breaking them.
CREATE FUNCTION private.sign_photo_path(p_family text, p_path text, p_expires bigint)
RETURNS text
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_key record;
BEGIN
  SELECT * INTO v_key FROM private.photo_keys(p_family) AS photo_key ORDER BY photo_key.tag DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE LOG 'sign_photo_path: no usable % in Vault', p_family;
    RETURN NULL;
  END IF;
  RETURN '/' || p_path || '?e=' || p_expires || '&k=' || v_key.tag || '&s='
    || private.b64url_encode(extensions.hmac(p_path || '|' || p_expires || '|' || v_key.tag, v_key.secret, 'sha256'));
END;
$function$;

-- The viewing link (contract unchanged: STABLE, not STRICT, SECURITY INVOKER; p_viewer null for a
-- guest). A post's photo is signed only if can_view passes for its post (AD-29); a profile photo
-- only while its member is active and not blocked either way with the viewer. Anything else,
-- including a size other than 's' or 'l' and a photo being deleted, is null. Every viewer in a
-- 30-minute window gets the same link, valid to the end of the next window (RV1-08), so caches
-- still work.
CREATE OR REPLACE FUNCTION private.sign_photo_url(p_viewer uuid, p_photo uuid, p_size text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.sign_photo_path(
    'photo_link_key',
    'v1/' || photo.id || '/' || p_size,
    (pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now()) / 1800)::bigint + 2) * 1800
  )
  FROM app.photos AS photo
  WHERE photo.id = p_photo
    AND photo.status = 'attached'
    AND p_size IN ('s', 'l')
    AND (
      EXISTS (
        SELECT 1 FROM app.post_photos AS attached
        WHERE attached.photo_id = photo.id AND private.can_view(p_viewer, attached.post_id)
      )
      OR EXISTS (
        SELECT 1 FROM app.members AS member
        WHERE member.photo_id = photo.id AND member.id = photo.owner_id AND member.status = 'active'
          AND (p_viewer IS NULL OR NOT private.is_blocked(p_viewer, member.id))
      )
    );
$function$;

COMMENT ON FUNCTION private.sign_photo_url(uuid, uuid, text) IS NULL;

-- The export link for one of the member's own photos (F-16 step 5, RV3-24): the large size,
-- valid 7 days, under the separate export key and path. Null for anyone else's photo or one being
-- deleted. Only for the data export, which lists these links in the file sent to the member.
CREATE FUNCTION private.sign_photo_export_url(p_member uuid, p_photo uuid)
RETURNS text
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT private.sign_photo_path(
    'photo_export_key',
    'x1/' || photo.id || '/l',
    pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now()))::bigint + 7 * 86400
  )
  FROM app.photos AS photo
  WHERE photo.id = p_photo AND photo.owner_id = p_member AND photo.status = 'attached';
$function$;

REVOKE ALL ON FUNCTION
  private.photo_keys(text),
  private.sign_photo_path(text, text, bigint),
  private.sign_photo_url(uuid, uuid, text),
  private.sign_photo_export_url(uuid, uuid)
FROM PUBLIC, anon, authenticated, service_role;

-- The first keys, made inside the database so their values never appear in Git or the migration
-- history. A founder copies them into CloudFront's key store when BE-21 and BE-26 are set up.
DO $do$
DECLARE
  v_family text;
BEGIN
  FOREACH v_family IN ARRAY ARRAY['photo_link_key', 'photo_export_key'] LOOP
    IF NOT EXISTS (SELECT 1 FROM private.photo_keys(v_family)) THEN
      PERFORM vault.create_secret(
        pg_catalog.encode(extensions.gen_random_bytes(32), 'hex'),
        v_family || ':' || pg_catalog.to_char(pg_catalog.now() AT TIME ZONE 'UTC', 'YYYYMMDDHH24MI'),
        'NOW photo ' || pg_catalog.split_part(v_family, '_', 2) || ' link signing key (DB-50)'
      );
    END IF;
  END LOOP;
END;
$do$;

COMMIT;
