-- DB-06: the revocation log (system architecture §4.2, AD-20, EC-63, EC-108; contracts.md §2).
-- Every event that takes access away is written here in the same transaction, so after a backup
-- is restored the events can be replayed in time order and removed access stays removed.
-- It holds kinds and IDs only, never content: no text, no phone numbers, no addresses.
BEGIN;

-- The ID orders the log for the off-site export (BE-15). This table is never readable through
-- the API, so the sequence reveals nothing to members (AD-28 is about what members can see).
CREATE TABLE app.revocation_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  kind text NOT NULL CHECK (
    kind IN (
      'post_deleted',
      'post_removed',
      'post_hidden',
      'audience_narrowed',
      'photo_removed',
      'comment_deleted',
      'comment_hidden',
      'account_deleted',
      'account_purged',
      'account_banned',
      'session_revoked',
      'all_sessions_revoked',
      'phone_changed',
      'recovery_email_changed',
      'staff_role_removed',
      'place_rejected',
      'invite_revoked',
      'push_token_removed',
      'blocked',
      'went_private',
      'unfollowed',
      'follower_removed',
      'list_member_removed',
      'list_deleted'
    )
  ),
  ids uuid[] NOT NULL CHECK (
    pg_catalog.cardinality(ids) BETWEEN 1 AND 1000
    AND pg_catalog.array_position(ids, NULL) IS NULL
  ),
  -- Only a short code such as an audience ('friends'), never free text.
  new_value text CHECK (new_value IS NULL OR new_value ~ '^[a-z_]{1,32}$'),
  at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp()
);

CREATE INDEX revocation_log_at_idx ON app.revocation_log (at);

ALTER TABLE app.revocation_log ENABLE ROW LEVEL SECURITY;
CREATE POLICY revocation_log_no_direct_api_access
  ON app.revocation_log
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.revocation_log FROM PUBLIC, anon, authenticated, service_role;

-- Append-only, for every role including the owner. The one exception is
-- private.purge_revocation_log(), which deletes rows past their retention.
CREATE FUNCTION private.revocation_log_append_only()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF TG_OP = 'DELETE' AND pg_catalog.current_setting('now.revocation_purge', true) = 'on' THEN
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

-- Retention (data map): kept while backups older than the event exist. The longest-kept
-- backup is the 35-day encrypted dump (AD-20), so rows go after 40 days. For the daily
-- clean-up job; returns how many rows were deleted.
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
  DELETE FROM app.revocation_log AS entry WHERE entry.at < pg_catalog.now() - interval '40 days';
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  PERFORM pg_catalog.set_config('now.revocation_purge', 'off', true);
  RETURN v_deleted;
END;
$function$;

REVOKE ALL ON FUNCTION
  private.revocation_log_append_only(),
  private.log_revocation(text, uuid[], text),
  private.purge_revocation_log()
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
