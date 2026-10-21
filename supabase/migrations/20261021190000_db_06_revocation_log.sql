-- DB-06: the revocation log (system architecture §4.2, AD-20, EC-63, EC-108; contracts.md §2).
-- Every event that takes access away is written here in the same transaction, so after a backup
-- is restored the events can be replayed and removed access stays removed. It holds kinds and
-- IDs only, never content: no text, no phone numbers, no addresses.
BEGIN;

-- id and at are set when a row is written, not when its transaction commits, so they can
-- commit out of order. xact (the writing transaction) lets the export take only transactions
-- that have finished, so no row can later appear behind its cursor (security review M2).
-- Replay runs in ORDER BY at, id. This table is never readable through the API, so the
-- sequence reveals nothing to members (AD-28 is about what members can see).
CREATE TABLE app.revocation_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  kind text NOT NULL,
  ids uuid[] NOT NULL CHECK (
    pg_catalog.cardinality(ids) BETWEEN 1 AND 1000
    AND pg_catalog.array_position(ids, NULL) IS NULL
  ),
  new_value text,
  at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  xact xid8 NOT NULL DEFAULT pg_catalog.pg_current_xact_id(),
  -- Each kind has a fixed number of IDs (contracts.md §2), so swapped or missing IDs are caught
  -- here rather than during a replay. Only audience_narrowed carries a new value, from a fixed list.
  CONSTRAINT revocation_log_kind_shape CHECK (
    CASE kind
      WHEN 'post_deleted' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'post_removed' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'post_hidden' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'photo_removed' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'comment_deleted' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'comment_hidden' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'account_deleted' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'account_purged' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'account_banned' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'all_sessions_revoked' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'phone_changed' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'recovery_email_changed' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'staff_role_removed' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'went_private' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'place_rejected' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'invite_revoked' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'list_deleted' THEN pg_catalog.cardinality(ids) = 1
      WHEN 'session_revoked' THEN pg_catalog.cardinality(ids) = 2
      WHEN 'push_token_removed' THEN pg_catalog.cardinality(ids) = 2
      WHEN 'blocked' THEN pg_catalog.cardinality(ids) = 2
      WHEN 'unfollowed' THEN pg_catalog.cardinality(ids) = 2
      WHEN 'follower_removed' THEN pg_catalog.cardinality(ids) = 2
      WHEN 'list_member_removed' THEN pg_catalog.cardinality(ids) = 2
      -- [post] for friends, picked or only me; [post, new list] for a list.
      WHEN 'audience_narrowed' THEN pg_catalog.cardinality(ids) = CASE WHEN new_value = 'list' THEN 2 ELSE 1 END
      -- [post, member, ...]: the people a narrowing took out of a list or picks audience, so a
      -- replay removes exactly them (security review H1). Long lists span several rows.
      WHEN 'audience_members_removed' THEN pg_catalog.cardinality(ids) >= 2
      ELSE false
    END
    AND (kind = 'audience_narrowed') = (new_value IS NOT NULL)
    AND (new_value IS NULL OR new_value IN ('friends', 'list', 'picked', 'only_me'))
  )
);

CREATE INDEX revocation_log_at_idx ON app.revocation_log (at);
CREATE INDEX revocation_log_xact_idx ON app.revocation_log (xact);

ALTER TABLE app.revocation_log ENABLE ROW LEVEL SECURITY;
CREATE POLICY revocation_log_no_direct_api_access
  ON app.revocation_log
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.revocation_log FROM PUBLIC, anon, authenticated, service_role;

-- How far the off-site export (BE-15) has copied the log: every row from a transaction at or
-- before last_xact is off-site. One row.
CREATE TABLE app.revocation_export_state (
  singleton boolean PRIMARY KEY DEFAULT true CHECK (singleton),
  last_xact xid8 NOT NULL DEFAULT '0'::xid8,
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);
INSERT INTO app.revocation_export_state DEFAULT VALUES;

ALTER TABLE app.revocation_export_state ENABLE ROW LEVEL SECURITY;
CREATE POLICY revocation_export_state_no_direct_api_access
  ON app.revocation_export_state
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.revocation_export_state FROM PUBLIC, anon, authenticated, service_role;

-- Append-only. This guards against mistakes; it is not a boundary against the owner, who can
-- disable triggers. Tampering shows up against the off-site copy and in DB-08's pgaudit log.
-- The one exception is the purge, and even then only for rows past retention.
CREATE FUNCTION private.revocation_log_append_only()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF TG_OP = 'DELETE'
    AND pg_catalog.current_setting('now.revocation_purge', true) = 'on'
    AND OLD.at < pg_catalog.now() - interval '40 days'
  THEN
    RETURN OLD;
  END IF;
  RAISE EXCEPTION 'revocation_log is append-only';
END;
$function$;

CREATE TRIGGER revocation_log_no_update_or_delete
  BEFORE UPDATE OR DELETE ON app.revocation_log
  FOR EACH ROW EXECUTE FUNCTION private.revocation_log_append_only();

CREATE TRIGGER revocation_log_no_truncate
  BEFORE TRUNCATE ON app.revocation_log
  FOR EACH STATEMENT EXECUTE FUNCTION private.revocation_log_append_only();

-- The one way to write the log. ids follow the order in contracts.md §2 for each kind.
-- Called from NOW's own functions, which run as the owner. Supabase Auth's own writes
-- (sign-out, its session clean-up) can't call it and don't need to: the restore procedure
-- revokes every session anyway, and phone and email changes go through NOW's api functions.
CREATE FUNCTION private.log_revocation(p_kind text, p_ids uuid[], p_new_value text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  INSERT INTO app.revocation_log (kind, ids, new_value) VALUES (p_kind, p_ids, p_new_value);
END;
$function$;

-- For the export (BE-15): rows from finished transactions not yet exported, in order. A
-- transaction still running when this is called can't commit a row behind what it returns.
CREATE FUNCTION private.revocations_to_export()
RETURNS TABLE (xact xid8, id bigint, kind text, ids uuid[], new_value text, at timestamptz)
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT entry.xact, entry.id, entry.kind, entry.ids, entry.new_value, entry.at
  FROM app.revocation_log AS entry
  CROSS JOIN app.revocation_export_state AS state
  WHERE entry.xact > state.last_xact
    AND entry.xact < pg_catalog.pg_snapshot_xmin(pg_catalog.pg_current_snapshot())
  ORDER BY entry.xact, entry.id;
$function$;

-- The export confirms what it has stored off-site, up to and including transaction p_through.
CREATE FUNCTION private.mark_revocations_exported(p_through xid8)
RETURNS void
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  UPDATE app.revocation_export_state
  SET last_xact = GREATEST(last_xact, p_through), updated_at = pg_catalog.now();
END;
$function$;

-- Retention (data map): kept while backups older than the event exist. The longest-kept backup
-- is the 35-day encrypted dump (AD-20), so rows go after 40 days, and only once they are
-- off-site: until the export runs (BE-15), nothing is purged (security review M3).
-- For the daily clean-up job; returns how many rows were deleted.
CREATE FUNCTION private.purge_revocation_log()
RETURNS integer
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_deleted integer;
BEGIN
  PERFORM pg_catalog.set_config('now.revocation_purge', 'on', true);
  DELETE FROM app.revocation_log AS entry
  USING app.revocation_export_state AS state
  WHERE entry.at < pg_catalog.now() - interval '40 days'
    AND entry.xact <= state.last_xact;
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  PERFORM pg_catalog.set_config('now.revocation_purge', 'off', true);
  RETURN v_deleted;
END;
$function$;

REVOKE ALL ON FUNCTION
  private.revocation_log_append_only(),
  private.log_revocation(text, uuid[], text),
  private.revocations_to_export(),
  private.mark_revocations_exported(xid8),
  private.purge_revocation_log()
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
