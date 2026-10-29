-- DB-63: rating integrity (system architecture F-17; FR-POST-12, FR-POST-13, FR-POST-16,
-- FR-POST-17, NFR-PRIV-09; threat T-15). Replaces the DB-18 stub with the same signature:
-- private.signal_weight(member, place) is 0 for a held rating or no account, half for an account
-- under 14 days old or with fewer than 3 places rated, and 1 otherwise, worked out at each refresh
-- so earlier ratings count in full once the account qualifies (EC-10).
--
-- The burst_check job runs every 10 minutes over the last 24 hours of ratings:
--   young_burst      more than 5 raters of one place from accounts under 14 days old when they
--                    rated (FR-POST-13)
--   joined_close, invite_group, shared_device, shared_network
--                    coordinated signals (FR-POST-17), counted only at a place with 5 or more
--                    raters in the window, so a rating is never flagged on one signal alone
-- A flagged rating goes to the moderation queue (one "rating_burst" item per place, due within
-- 24 hours) and, in hold mode, is held out of every total until staff release it
-- (set_rating_status). The mode is app_config's burst_mode ("flag" in the private beta), changed
-- only by a founder through admin_api.set_burst_mode, which is logged (NFR-SEC-09). The numbers
-- live here, not in app_config, because get_app_config shows every key to guests and would tell
-- people how to stay under them.
--
-- Abuse signals (device and network) are recorded as a rating is made, as keyed hashes under
-- their own Vault key, and deleted 90 days after last seen unless the member has a rating in an
-- open burst item (NFR-PRIV-09). Drafted by Junior for Isaac, 2026-10-30.
BEGIN;

-- Its own key, made inside the database so its value never appears in Git or the migration
-- history, and separate from account_key so these hashes can't be matched to known_installs.
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM vault.secrets AS secret WHERE secret.name = 'abuse_signal_key') THEN
    PERFORM vault.create_secret(
      pg_catalog.encode(extensions.gen_random_bytes(32), 'hex'), 'abuse_signal_key',
      'NOW keyed hash of abuse signals: install IDs and IP addresses (DB-63, NFR-PRIV-09)'
    );
  END IF;
END;
$do$;

-- One row per member, kind and value; seen_at moves on each time it is seen again.
--   device   the install the member rated from (app.devices' install hash, hashed again)
--   network  the IP address Cloudflare saw (cf-connecting-ip, which a caller can't set)
CREATE TABLE app.abuse_signals (
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('device', 'network')),
  value_hmac text NOT NULL CHECK (value_hmac ~ '^[0-9a-f]{64}$'),
  seen_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  PRIMARY KEY (member_id, kind, value_hmac)
);
CREATE INDEX abuse_signals_value_idx ON app.abuse_signals (kind, value_hmac);
CREATE INDEX abuse_signals_seen_idx ON app.abuse_signals (seen_at);

-- A rating the burst check flagged, the item it went to and why. One row per rating, so a
-- rating staff have already looked at is never flagged again.
CREATE TABLE app.rating_flags (
  rating_id uuid PRIMARY KEY REFERENCES app.ratings (id) ON DELETE CASCADE,
  item_id uuid NOT NULL REFERENCES app.moderation_items (id) ON DELETE CASCADE,
  reasons text[] NOT NULL CHECK (
    pg_catalog.cardinality(reasons) > 0
    AND reasons <@ ARRAY['young_burst', 'joined_close', 'invite_group', 'shared_device', 'shared_network']
  ),
  flagged_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);
CREATE INDEX rating_flags_item_idx ON app.rating_flags (item_id);

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['abuse_signals', 'rating_flags'] LOOP
    EXECUTE pg_catalog.format('ALTER TABLE app.%I ENABLE ROW LEVEL SECURITY', v_table);
    EXECUTE pg_catalog.format(
      'CREATE POLICY %I ON app.%I FOR ALL TO anon, authenticated, service_role USING (false) WITH CHECK (false)',
      v_table || '_no_direct_api_access',
      v_table
    );
    EXECUTE pg_catalog.format(
      'REVOKE ALL ON TABLE app.%I FROM PUBLIC, anon, authenticated, service_role',
      v_table
    );
  END LOOP;
END;
$do$;

-- The check reads the last 24 hours of ratings every 10 minutes.
CREATE INDEX ratings_created_idx ON app.ratings (created_at);

-- Bursts are reviewed within a day (moderation playbook §3).
INSERT INTO app.review_kinds (kind, due_hours) VALUES ('rating_burst', 24);

-- Records the rating member's device and network as a rating is made in their own request.
-- Anything else (a job, a bulk load) records nothing. Never blocks the rating: with no usable key
-- it logs and records nothing.
CREATE FUNCTION private.record_rating_signals()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_key text;
  v_install text;
  v_ip text;
BEGIN
  IF (auth.jwt() ->> 'sub') IS DISTINCT FROM NEW.member_id::text THEN
    RETURN NULL;
  END IF;
  SELECT secret.decrypted_secret INTO v_key
  FROM vault.decrypted_secrets AS secret
  WHERE secret.name = 'abuse_signal_key' AND pg_catalog.length(secret.decrypted_secret) BETWEEN 64 AND 256;
  IF v_key IS NULL THEN
    RAISE LOG 'record_rating_signals: no usable abuse_signal_key in Vault';
    RETURN NULL;
  END IF;

  SELECT device.install_hash INTO v_install
  FROM app.devices AS device
  WHERE device.session_id::text = auth.jwt() ->> 'session_id' AND device.member_id = NEW.member_id;
  v_ip := pg_catalog.left(NULLIF(pg_catalog.btrim(
    NULLIF(pg_catalog.current_setting('request.headers', true), '')::jsonb ->> 'cf-connecting-ip'
  ), ''), 64);

  INSERT INTO app.abuse_signals AS signal (member_id, kind, value_hmac)
  SELECT NEW.member_id, seen.kind,
         pg_catalog.encode(extensions.hmac(seen.kind || ':' || seen.value, v_key, 'sha256'), 'hex')
  FROM (VALUES ('device', v_install), ('network', v_ip)) AS seen (kind, value)
  WHERE seen.value IS NOT NULL
  ON CONFLICT (member_id, kind, value_hmac) DO UPDATE SET seen_at = pg_catalog.now();
  RETURN NULL;
END;
$function$;

CREATE TRIGGER ratings_record_signals
AFTER INSERT ON app.ratings
FOR EACH ROW EXECUTE FUNCTION private.record_rating_signals();

-- The weight (contract unchanged: STABLE, not STRICT, never null, between 0 and 1). "Places
-- rated" counts places with an active rating, so held and removed ones never help an account
-- qualify. A restricted member's ratings already leave the totals in refresh_place_stats.
CREATE OR REPLACE FUNCTION private.signal_weight(p_member uuid, p_place uuid)
RETURNS numeric
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT COALESCE((
    SELECT CASE
      WHEN EXISTS (
        SELECT 1 FROM app.ratings AS rating
        WHERE rating.member_id = p_member AND rating.place_id = p_place AND rating.status = 'held'
      ) THEN 0
      WHEN member.created_at > pg_catalog.now() - interval '14 days'
        OR (
          SELECT pg_catalog.count(DISTINCT rating.place_id) FROM app.ratings AS rating
          WHERE rating.member_id = p_member AND rating.status = 'active'
        ) < 3
        THEN 0.5
      ELSE 1
    END
    FROM app.members AS member
    WHERE member.id = p_member
  ), 0)::numeric;
$function$;

COMMENT ON FUNCTION private.signal_weight(uuid, uuid) IS NULL;

-- Every 10 minutes. Flags each rating that carries a burst signal and hasn't been flagged
-- before, one queue item per place, and holds it in hold mode. Returns how many were flagged.
CREATE FUNCTION private.burst_check()
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_hold boolean;
  v_burst record;
  v_item uuid;
  v_rating uuid;
  v_flagged integer := 0;
BEGIN
  -- One run at a time, so a slow run and the next can't flag the same rating twice.
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('burst_check', 0));
  SELECT config.value = '"hold"'::jsonb INTO v_hold FROM app.app_config AS config WHERE config.key = 'burst_mode';

  FOR v_burst IN
    WITH recent AS (
      SELECT rating.id, rating.place_id, rating.member_id, member.created_at AS joined_at,
             rating.created_at < member.created_at + interval '14 days' AS young,
             invite.inviter_id
      FROM app.ratings AS rating
      JOIN app.members AS member ON member.id = rating.member_id
      LEFT JOIN app.invites AS invite ON invite.used_by = rating.member_id
      WHERE rating.created_at > pg_catalog.now() - interval '24 hours'
        AND rating.status IN ('pending', 'active', 'held')
    ),
    busy AS (
      SELECT recent.place_id,
             pg_catalog.count(DISTINCT recent.member_id) FILTER (WHERE recent.young) AS young_raters
      FROM recent
      GROUP BY recent.place_id
      HAVING pg_catalog.count(DISTINCT recent.member_id) >= 5
    ),
    hits AS (
      SELECT recent.id, recent.place_id, signal.reason
      FROM recent
      JOIN busy ON busy.place_id = recent.place_id
      CROSS JOIN LATERAL (
        SELECT 'young_burst' AS reason
        WHERE recent.young AND busy.young_raters > 5
        UNION ALL
        SELECT 'joined_close'
        WHERE (
          SELECT pg_catalog.count(DISTINCT other.member_id) FROM recent AS other
          WHERE other.place_id = recent.place_id
            AND other.joined_at BETWEEN recent.joined_at - interval '1 hour' AND recent.joined_at + interval '1 hour'
        ) >= 3
        UNION ALL
        SELECT 'invite_group'
        WHERE recent.inviter_id IS NOT NULL AND (
          SELECT pg_catalog.count(DISTINCT other.member_id) FROM recent AS other
          WHERE other.place_id = recent.place_id AND other.inviter_id = recent.inviter_id
        ) >= 3
        UNION ALL
        SELECT 'shared_device'
        WHERE EXISTS (
          SELECT 1
          FROM app.abuse_signals AS mine
          JOIN app.abuse_signals AS theirs
            ON theirs.kind = mine.kind AND theirs.value_hmac = mine.value_hmac AND theirs.member_id <> mine.member_id
          JOIN recent AS other ON other.member_id = theirs.member_id AND other.place_id = recent.place_id
          WHERE mine.member_id = recent.member_id AND mine.kind = 'device'
        )
        UNION ALL
        -- Carrier NAT puts many phones behind one address (EC-12), so a network needs 3 raters
        -- seen on it in the window.
        SELECT 'shared_network'
        WHERE (
          SELECT pg_catalog.count(DISTINCT theirs.member_id)
          FROM app.abuse_signals AS mine
          JOIN app.abuse_signals AS theirs ON theirs.kind = mine.kind AND theirs.value_hmac = mine.value_hmac
          JOIN recent AS other ON other.member_id = theirs.member_id AND other.place_id = recent.place_id
          WHERE mine.member_id = recent.member_id AND mine.kind = 'network'
            AND mine.seen_at > pg_catalog.now() - interval '24 hours'
            AND theirs.seen_at > pg_catalog.now() - interval '24 hours'
        ) >= 3
      ) AS signal
      WHERE NOT EXISTS (SELECT 1 FROM app.rating_flags AS flag WHERE flag.rating_id = recent.id)
    ),
    per_rating AS (
      SELECT hits.id, hits.place_id, pg_catalog.array_agg(DISTINCT hits.reason ORDER BY hits.reason) AS reasons
      FROM hits
      GROUP BY hits.id, hits.place_id
    )
    SELECT per_rating.place_id,
           pg_catalog.array_agg(per_rating.id) AS ratings,
           pg_catalog.jsonb_object_agg(per_rating.id, per_rating.reasons) AS reasons,
           (SELECT pg_catalog.array_agg(DISTINCT hit.reason ORDER BY hit.reason) FROM hits AS hit
            WHERE hit.place_id = per_rating.place_id) AS all_reasons
    FROM per_rating
    GROUP BY per_rating.place_id
  LOOP
    -- Counts and signal names only: no member data in the note.
    v_item := private.queue_review(
      'rating_burst', v_burst.place_id,
      pg_catalog.format('%s ratings flagged in 24 hours: %s', pg_catalog.cardinality(v_burst.ratings),
        pg_catalog.array_to_string(v_burst.all_reasons, ', '))
    );
    INSERT INTO app.rating_flags (rating_id, item_id, reasons)
    SELECT flagged.key::uuid, v_item, ARRAY(SELECT pg_catalog.jsonb_array_elements_text(flagged.value))
    FROM pg_catalog.jsonb_each(v_burst.reasons) AS flagged;
    v_flagged := v_flagged + pg_catalog.cardinality(v_burst.ratings);

    IF v_hold THEN
      FOREACH v_rating IN ARRAY v_burst.ratings LOOP
        BEGIN
          PERFORM private.set_rating_status(v_rating, 'held');
        EXCEPTION WHEN SQLSTATE 'PT400' THEN
          NULL; -- superseded or removed meanwhile: nothing left to hold
        END;
      END LOOP;
    END IF;
  END LOOP;
  RETURN v_flagged;
END;
$function$;

-- Daily: signals last seen over 90 days ago, unless the member has a rating in an open burst
-- item (an open investigation, NFR-PRIV-09). Returns how many were deleted.
CREATE FUNCTION private.purge_abuse_signals()
RETURNS integer
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_deleted integer;
BEGIN
  DELETE FROM app.abuse_signals AS signal
  WHERE signal.seen_at < pg_catalog.now() - interval '90 days'
    AND NOT EXISTS (
      SELECT 1
      FROM app.rating_flags AS flag
      JOIN app.ratings AS rating ON rating.id = flag.rating_id
      JOIN app.moderation_items AS item ON item.id = flag.item_id
      WHERE rating.member_id = signal.member_id AND item.status = 'open'
    );
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  RETURN v_deleted;
END;
$function$;

-- Founders only (FR-POST-17): switches every burst between "flag" (queued, still counted) and
-- "hold" (queued and held out of totals). The reason goes in the audit log with the change.
-- Returns {"mode", "was"}.
CREATE FUNCTION admin_api.set_burst_mode(p_mode text, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_old jsonb;
BEGIN
  PERFORM private.require_staff('burst_mode_set', '{}', p_reason, true);
  IF p_mode IS NULL OR p_mode NOT IN ('flag', 'hold') OR p_reason IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  v_old := private.set_app_config('burst_mode', pg_catalog.to_jsonb(p_mode));
  RETURN pg_catalog.jsonb_build_object('mode', p_mode, 'was', v_old #>> '{}');
END;
$function$;

REVOKE ALL ON FUNCTION
  private.record_rating_signals(),
  private.signal_weight(uuid, uuid),
  private.burst_check(),
  private.purge_abuse_signals(),
  admin_api.set_burst_mode(text, text)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION admin_api.set_burst_mode(text, text) TO authenticated;

SELECT cron.schedule('burst_check', '*/10 * * * *', $cron$SELECT private.burst_check()$cron$);
SELECT cron.schedule('purge_abuse_signals', '50 3 * * *', $cron$SELECT private.purge_abuse_signals()$cron$);

COMMIT;
