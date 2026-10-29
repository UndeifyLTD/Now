-- DB-07: staff logins and the audit log (system architecture §4.2, §4.11, AD-18; NFR-SEC-07,
-- NFR-SEC-09, NFR-SEC-17, NFR-SEC-24; contracts.md §2). Drafted by Junior for Isaac, 2026-10-22;
-- security review fixes 2026-10-23.
--   app.staff                 separate staff logins: founder or moderator, each tied to one
--                             authenticator app (TOTP factor)
--   app.audit_log             one row per staff action; IDs, no content; kept 12 months
--   private.require_staff()   the check every admin_api staff function starts with; it also
--                             writes that call's audit row, so no staff action goes unlogged
--   private.add_staff(), private.remove_staff()
--                             a founder runs these over a direct database connection only
--                             (moderation playbook §2a); no API key can reach them
-- The multi-factor proof is read from Supabase Auth's own tables, not the token, and must come
-- from the authenticator pinned at add_staff. A leaked service key can delete a factor and enrol a
-- new one through the Auth admin API, but the new factor isn't the pinned one, so it gets no
-- staff power (security review H1).
BEGIN;

-- A login is a member or staff, never both: staff logins can't post, follow or rate, because
-- every member function needs a members row (require_member). No phone carries staff power.
CREATE TABLE app.staff (
  login_id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE CASCADE,
  role text NOT NULL CHECK (role IN ('founder', 'moderator')),
  totp_factor_id uuid NOT NULL,
  added_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);

ALTER TABLE app.staff ENABLE ROW LEVEL SECURITY;
CREATE POLICY staff_no_direct_api_access
  ON app.staff
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.staff FROM PUBLIC, anon, authenticated, service_role;

-- staff_id has no foreign key, so a removed or deleted staff login keeps its history. It is
-- NULL only for changes made over a direct database connection (add_staff, remove_staff); who
-- made those is in DB-08's pgaudit log. Never post text, phone numbers, emails or other personal
-- details: targets are IDs, and the reason is a short note (NFR-SEC-09, playbook §9). The reason
-- check refuses 10 or more digits in a row (separators allowed), an @ and new lines.
CREATE TABLE app.audit_log (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  at timestamptz NOT NULL DEFAULT pg_catalog.clock_timestamp(),
  staff_id uuid,
  action text NOT NULL CHECK (action ~ '^[a-z][a-z_]{0,63}$'),
  target_ids uuid[] NOT NULL DEFAULT '{}' CHECK (
    pg_catalog.cardinality(target_ids) <= 100 AND pg_catalog.array_position(target_ids, NULL) IS NULL
  ),
  reason text CHECK (
    reason IS NULL OR (
      pg_catalog.length(reason) BETWEEN 1 AND 200
      AND reason !~ '[0-9]([ ()+./-]*[0-9]){9}'
      AND pg_catalog.strpos(reason, '@') = 0
      AND reason !~ '[\r\n]'
    )
  ),
  CONSTRAINT audit_log_direct_actions CHECK (
    (staff_id IS NULL) = (action IN ('founder_added', 'moderator_added', 'staff_removed'))
  )
);
CREATE INDEX audit_log_at_idx ON app.audit_log (at);
CREATE INDEX audit_log_staff_idx ON app.audit_log (staff_id, at);

ALTER TABLE app.audit_log ENABLE ROW LEVEL SECURITY;
CREATE POLICY audit_log_no_direct_api_access
  ON app.audit_log
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.audit_log FROM PUBLIC, anon, authenticated, service_role;

-- Append-only, like the revocation log: a guard against mistakes, not against the owner, who
-- can disable triggers (that is DDL, which DB-08 logs). The one exception is the purge, and only
-- for rows past the 12 months the data map keeps security logs.
CREATE FUNCTION private.audit_log_append_only()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF TG_OP = 'DELETE'
    AND pg_catalog.current_setting('now.audit_purge', true) = 'on'
    AND OLD.at < pg_catalog.now() - interval '12 months'
  THEN
    RETURN OLD;
  END IF;
  RAISE EXCEPTION 'audit_log is append-only';
END;
$function$;

CREATE TRIGGER audit_log_no_update_or_delete
  BEFORE UPDATE OR DELETE ON app.audit_log
  FOR EACH ROW EXECUTE FUNCTION private.audit_log_append_only();

CREATE TRIGGER audit_log_no_truncate
  BEFORE TRUNCATE ON app.audit_log
  FOR EACH STATEMENT EXECUTE FUNCTION private.audit_log_append_only();

-- For the daily cron job below; returns how many rows were deleted.
CREATE FUNCTION private.purge_audit_log()
RETURNS integer
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_deleted integer;
BEGIN
  PERFORM pg_catalog.set_config('now.audit_purge', 'on', true);
  DELETE FROM app.audit_log AS entry WHERE entry.at < pg_catalog.now() - interval '12 months';
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  PERFORM pg_catalog.set_config('now.audit_purge', 'off', true);
  RETURN v_deleted;
END;
$function$;

-- A staff row is never edited: a role or authenticator changes by removing the login and adding
-- a new one, so every change goes through add_staff and remove_staff and their audit rows.
CREATE FUNCTION private.staff_no_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RAISE EXCEPTION 'staff rows can''t be changed; remove the login and add a new one';
END;
$function$;

CREATE TRIGGER staff_no_update
  BEFORE UPDATE ON app.staff
  FOR EACH ROW EXECUTE FUNCTION private.staff_no_update();

-- Member or staff, never both. Both sides take the same per-login lock, so a profile and a
-- staff role created at the same moment can't both get in. That needs each side's check to see
-- the other's commit after the lock, which repeatable read doesn't, so it is refused there
-- (serializable is safe: Postgres cancels one of the two). A staff login that tries to make a
-- profile is signed out of the app.
CREATE FUNCTION private.member_or_staff()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_login uuid;
BEGIN
  IF pg_catalog.current_setting('transaction_isolation') = 'repeatable read' THEN
    RAISE EXCEPTION 'members and staff can''t be added under repeatable read';
  END IF;

  IF TG_TABLE_NAME = 'members' THEN
    v_login := NEW.id;
  ELSE
    v_login := NEW.login_id;
  END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('member_or_staff:' || v_login::text, 0));

  IF TG_TABLE_NAME = 'members' THEN
    IF EXISTS (SELECT 1 FROM app.staff AS staff WHERE staff.login_id = v_login) THEN
      PERFORM private.signed_out();
    END IF;
  ELSIF EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = v_login) THEN
    RAISE EXCEPTION 'a member login can''t be staff; use a separate staff login';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE TRIGGER members_not_staff
  BEFORE INSERT OR UPDATE OF id ON app.members
  FOR EACH ROW EXECUTE FUNCTION private.member_or_staff();

CREATE TRIGGER staff_not_member
  BEFORE INSERT ON app.staff
  FOR EACH ROW EXECUTE FUNCTION private.member_or_staff();

-- Every way a staff role ends (remove_staff, or the login deleted in Supabase Auth) goes in the
-- revocation log, so restoring a backup can't bring a removed moderator back (EC-108). Owner
-- mode, because Supabase Auth's own role does the delete when a login is deleted.
CREATE FUNCTION private.staff_removed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  PERFORM private.log_revocation('staff_role_removed', ARRAY[OLD.login_id]);
  RETURN OLD;
END;
$function$;

CREATE TRIGGER staff_removed_is_revoked
  AFTER DELETE ON app.staff
  FOR EACH ROW EXECUTE FUNCTION private.staff_removed();

-- The check every admin_api staff function starts with (NFR-SEC-24), and that call's audit row.
-- The row is written in the caller's transaction, so it stays only if the action does.
-- Refusals roll back with everything else, so they go to the database log instead.
--   no live session                         -> PT401 'signed out' (require_session)
--   not staff, or a moderator on a founder-only action
--                                           -> PT403 'staff only'
--   this session wasn't raised to aal2 with the staff login's pinned authenticator, that
--   authenticator is gone or unverified, or its last use in this session is over 12 hours old
--                                           -> PT403 'mfa required' (the console asks again)
-- Read from Supabase Auth's tables: auth.sessions keeps the session's level and the factor that
-- raised it, and auth.mfa_amr_claims the time of the session's last TOTP step (one row per
-- method, updated on each new code), which is what the token's amr claim is built from (EC-95).
-- An SMS or other second factor never matches the pinned TOTP factor. The role is read on every
-- call, so removing staff works at once. Returns the staff login.
CREATE FUNCTION private.require_staff(
  p_action text,
  p_targets uuid[] DEFAULT '{}',
  p_reason text DEFAULT NULL,
  p_founder_only boolean DEFAULT false
)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_login uuid;
  v_session uuid;
  v_role text;
  v_factor uuid;
  v_totp_at timestamptz;
BEGIN
  v_login := private.require_session();
  -- require_session has already checked this is a live session of v_login.
  v_session := (auth.jwt() ->> 'session_id')::uuid;

  SELECT staff.role, staff.totp_factor_id INTO v_role, v_factor
  FROM app.staff AS staff
  WHERE staff.login_id = v_login;

  IF v_role IS NULL OR (p_founder_only AND v_role <> 'founder') THEN
    RAISE LOG 'require_staff: refused (staff only) login=% action=%', v_login, p_action;
    RAISE SQLSTATE 'PT403' USING MESSAGE = 'staff only';
  END IF;

  SELECT claim.updated_at INTO v_totp_at
  FROM auth.sessions AS session
  JOIN auth.mfa_factors AS factor
    ON factor.id = session.factor_id
   AND factor.user_id = v_login
   AND factor.factor_type::text = 'totp'
   AND factor.status::text = 'verified'
  JOIN auth.mfa_amr_claims AS claim
    ON claim.session_id = session.id
   AND claim.authentication_method = 'totp'
  WHERE session.id = v_session
    AND session.aal::text = 'aal2'
    AND session.factor_id = v_factor;

  IF v_totp_at IS NULL
    OR v_totp_at <= pg_catalog.now() - interval '12 hours'
    OR v_totp_at > pg_catalog.now() + interval '1 minute'
  THEN
    RAISE LOG 'require_staff: refused (mfa required) login=% action=%', v_login, p_action;
    RAISE SQLSTATE 'PT403' USING MESSAGE = 'mfa required';
  END IF;

  INSERT INTO app.audit_log (staff_id, action, target_ids, reason)
  VALUES (v_login, p_action, COALESCE(p_targets, '{}'), p_reason);

  RETURN v_login;
END;
$function$;

-- Founder-only, over a direct database connection (moderation playbook §2a). The login must
-- already exist in Supabase Auth, have no phone number, not be a member, and have exactly one
-- verified authenticator app, which is pinned to the role. To change a role or authenticator,
-- remove the login and add a new one.
CREATE FUNCTION private.add_staff(p_login uuid, p_role text, p_reason text)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_factors uuid[];
BEGIN
  IF p_reason IS NULL OR pg_catalog.btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'add_staff needs a reason';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM auth.users AS login
    WHERE login.id = p_login
      AND login.deleted_at IS NULL
      AND NOT COALESCE(login.is_anonymous, false)
      AND COALESCE(login.phone, '') = ''
  ) THEN
    RAISE EXCEPTION 'add_staff: no such login, or it has a phone number';
  END IF;

  SELECT pg_catalog.array_agg(factor.id) INTO v_factors
  FROM auth.mfa_factors AS factor
  WHERE factor.user_id = p_login
    AND factor.factor_type::text = 'totp'
    AND factor.status::text = 'verified';

  IF pg_catalog.cardinality(v_factors) IS DISTINCT FROM 1 THEN
    RAISE EXCEPTION 'add_staff: the login needs exactly one verified authenticator app';
  END IF;

  INSERT INTO app.staff (login_id, role, totp_factor_id) VALUES (p_login, p_role, v_factors[1]);
  INSERT INTO app.audit_log (staff_id, action, target_ids, reason)
  VALUES (NULL, p_role || '_added', ARRAY[p_login], p_reason);
END;
$function$;

-- Deletes the staff login itself, so every session, refresh token and authenticator goes with
-- it (Supabase Auth's foreign keys cascade), including any authenticator a thief added. The
-- login can't be made staff again; a returning moderator gets a new login. The revocation log
-- entry comes from the staff_removed_is_revoked trigger.
CREATE FUNCTION private.remove_staff(p_login uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF p_reason IS NULL OR pg_catalog.btrim(p_reason) = '' THEN
    RAISE EXCEPTION 'remove_staff needs a reason';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM app.staff AS staff WHERE staff.login_id = p_login) THEN
    RAISE EXCEPTION 'remove_staff: not staff';
  END IF;

  INSERT INTO app.audit_log (staff_id, action, target_ids, reason)
  VALUES (NULL, 'staff_removed', ARRAY[p_login], p_reason);
  DELETE FROM auth.users AS login WHERE login.id = p_login;
END;
$function$;

REVOKE ALL ON FUNCTION
  private.audit_log_append_only(),
  private.purge_audit_log(),
  private.staff_no_update(),
  private.member_or_staff(),
  private.staff_removed(),
  private.require_staff(text, uuid[], text, boolean),
  private.add_staff(uuid, text, text),
  private.remove_staff(uuid, text)
FROM PUBLIC, anon, authenticated, service_role;

-- Supabase Cron, installed by DB-34; the job runs as the migration's owner.
SELECT cron.schedule('purge_audit_log', '30 3 * * *', $cron$SELECT private.purge_audit_log()$cron$);

COMMIT;
