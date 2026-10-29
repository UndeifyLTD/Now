-- DB-07 staff logins and the audit log: require_staff, member or staff, add and remove staff.
BEGIN;
SELECT plan(56);

-- 701: founder. 702: moderator. 703: member. 704: login with no role. 705: moderator whose
-- authenticator is swapped. 706: has a phone number. 707: no authenticator. 708: two.
INSERT INTO auth.users (id, aud, role, phone)
VALUES
  ('00000000-0000-4000-8000-000000000701', 'authenticated', 'authenticated', NULL),
  ('00000000-0000-4000-8000-000000000702', 'authenticated', 'authenticated', NULL),
  ('00000000-0000-4000-8000-000000000703', 'authenticated', 'authenticated', NULL),
  ('00000000-0000-4000-8000-000000000704', 'authenticated', 'authenticated', NULL),
  ('00000000-0000-4000-8000-000000000705', 'authenticated', 'authenticated', NULL),
  ('00000000-0000-4000-8000-000000000706', 'authenticated', 'authenticated', '2348000000706'),
  ('00000000-0000-4000-8000-000000000707', 'authenticated', 'authenticated', NULL),
  ('00000000-0000-4000-8000-000000000708', 'authenticated', 'authenticated', NULL);
INSERT INTO auth.sessions (id, user_id, created_at)
VALUES
  ('00000000-0000-4000-8000-0000000070a1', '00000000-0000-4000-8000-000000000701', now()),
  ('00000000-0000-4000-8000-0000000070b1', '00000000-0000-4000-8000-000000000702', now()),
  ('00000000-0000-4000-8000-0000000070c1', '00000000-0000-4000-8000-000000000703', now()),
  ('00000000-0000-4000-8000-0000000070d1', '00000000-0000-4000-8000-000000000704', now()),
  ('00000000-0000-4000-8000-0000000070e1', '00000000-0000-4000-8000-000000000705', now());
-- Authenticators: f1 is 701's app, f2 701's SMS factor, b1 702's, c1 703's, d1 704's, e1 705's,
-- e2 the one an attacker enrols for 705, 61 706's, 81 and 82 708's two, 91 707's unfinished one.
INSERT INTO auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
VALUES
  ('00000000-0000-4000-8000-0000000071f1', '00000000-0000-4000-8000-000000000701', 'app', 'totp', 'verified', now(), now()),
  ('00000000-0000-4000-8000-0000000071b1', '00000000-0000-4000-8000-000000000702', 'app', 'totp', 'verified', now(), now()),
  ('00000000-0000-4000-8000-0000000071c1', '00000000-0000-4000-8000-000000000703', 'app', 'totp', 'verified', now(), now()),
  ('00000000-0000-4000-8000-0000000071d1', '00000000-0000-4000-8000-000000000704', 'app', 'totp', 'verified', now(), now()),
  ('00000000-0000-4000-8000-0000000071e1', '00000000-0000-4000-8000-000000000705', 'app', 'totp', 'verified', now(), now()),
  ('00000000-0000-4000-8000-000000007161', '00000000-0000-4000-8000-000000000706', 'app', 'totp', 'verified', now(), now()),
  ('00000000-0000-4000-8000-000000007181', '00000000-0000-4000-8000-000000000708', 'app', 'totp', 'verified', now(), now()),
  ('00000000-0000-4000-8000-000000007182', '00000000-0000-4000-8000-000000000708', 'app 2', 'totp', 'verified', now(), now()),
  ('00000000-0000-4000-8000-000000007191', '00000000-0000-4000-8000-000000000707', 'app', 'totp', 'unverified', now(), now());
INSERT INTO auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at, phone)
VALUES ('00000000-0000-4000-8000-0000000071f2', '00000000-0000-4000-8000-000000000701', 'sms', 'phone', 'verified', now(), now(), '2348000000701');
INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000703', 'db07_member');

SELECT lives_ok(
  $$SELECT private.add_staff('00000000-0000-4000-8000-000000000701', 'founder', 'first founder')$$,
  'a founder is added'
);
SELECT private.add_staff('00000000-0000-4000-8000-000000000702', 'moderator', 'beta moderator');
SELECT private.add_staff('00000000-0000-4000-8000-000000000705', 'moderator', 'to be swapped');
SELECT is(
  (SELECT totp_factor_id FROM app.staff WHERE login_id = '00000000-0000-4000-8000-000000000701'),
  '00000000-0000-4000-8000-0000000071f1'::uuid,
  'the role is pinned to the login''s authenticator app'
);

-- Signs in as Supabase Auth records it: the session's level and the factor that raised it, and
-- the time of the session's last TOTP step (p_totp_age ago; NULL for none). The token carries
-- only the login and session.
CREATE FUNCTION pg_temp.db07_as(p_login text, p_session text, p_aal text, p_factor text, p_totp_age interval)
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  UPDATE auth.sessions SET aal = p_aal::auth.aal_level, factor_id = p_factor::uuid WHERE id = p_session::uuid;
  DELETE FROM auth.mfa_amr_claims WHERE session_id = p_session::uuid;
  INSERT INTO auth.mfa_amr_claims (id, session_id, created_at, updated_at, authentication_method)
  VALUES (gen_random_uuid(), p_session::uuid, now() - interval '13 hours', now() - interval '13 hours', 'otp');
  IF p_totp_age IS NOT NULL THEN
    INSERT INTO auth.mfa_amr_claims (id, session_id, created_at, updated_at, authentication_method)
    VALUES (gen_random_uuid(), p_session::uuid, now() - interval '13 hours', now() - p_totp_age, 'totp');
  END IF;
  PERFORM set_config(
    'request.jwt.claims',
    jsonb_build_object('sub', p_login, 'session_id', p_session, 'role', 'authenticated')::text,
    true
  );
END;
$$;

CREATE FUNCTION pg_temp.db07_founder(p_aal text, p_totp_age interval, p_factor text DEFAULT '00000000-0000-4000-8000-0000000071f1')
RETURNS void
LANGUAGE sql
AS $$
  SELECT pg_temp.db07_as('00000000-0000-4000-8000-000000000701', '00000000-0000-4000-8000-0000000070a1', p_aal, p_factor, p_totp_age);
$$;

-- The check passes, and writes this call's audit row.
SELECT pg_temp.db07_founder('aal2', interval '1 hour');
SELECT is(
  private.require_staff('post_hidden', ARRAY['00000000-0000-4000-8000-0000000007f1'::uuid], 'spam'),
  '00000000-0000-4000-8000-000000000701'::uuid,
  'a founder with a recent TOTP step passes and gets their login back'
);
SELECT results_eq(
  $$SELECT staff_id, action, target_ids, reason FROM app.audit_log WHERE action = 'post_hidden'$$,
  $$VALUES ('00000000-0000-4000-8000-000000000701'::uuid, 'post_hidden'::text,
            ARRAY['00000000-0000-4000-8000-0000000007f1'::uuid], 'spam'::text)$$,
  'the call writes one audit row with the staff login, action, targets and reason'
);

-- Multi-factor and the 12-hour window.
SELECT pg_temp.db07_founder('aal1', interval '1 hour');
SELECT throws_ok($$SELECT private.require_staff('t_aal1')$$, 'PT403', 'mfa required', 'an aal1 session is refused');
SELECT pg_temp.db07_founder('aal2', NULL);
SELECT throws_ok($$SELECT private.require_staff('t_no_totp')$$, 'PT403', 'mfa required', 'aal2 without a TOTP step is refused');
SELECT pg_temp.db07_founder('aal2', interval '12 hours 1 second');
SELECT throws_ok($$SELECT private.require_staff('t_old')$$, 'PT403', 'mfa required', 'a TOTP step over 12 hours old is refused');
SELECT pg_temp.db07_founder('aal2', interval '11 hours 59 minutes');
SELECT lives_ok($$SELECT private.require_staff('t_recent')$$, 'a TOTP step just under 12 hours old passes');
SELECT pg_temp.db07_founder('aal2', interval '-5 minutes');
SELECT throws_ok($$SELECT private.require_staff('t_future')$$, 'PT403', 'mfa required', 'a TOTP time in the future is refused');
SELECT pg_temp.db07_founder('aal2', interval '1 hour', '00000000-0000-4000-8000-0000000071f2');
SELECT throws_ok($$SELECT private.require_staff('t_sms')$$, 'PT403', 'mfa required', 'a session raised by an SMS second factor is refused');
SELECT pg_temp.db07_founder('aal2', interval '1 hour', NULL);
SELECT throws_ok($$SELECT private.require_staff('t_no_factor')$$, 'PT403', 'mfa required', 'a session with no factor recorded is refused');

-- The service-key attack (security review H1): the pinned authenticator deleted through the Auth
-- admin API, and a new one enrolled and used. It gets no staff power.
DELETE FROM auth.mfa_factors WHERE id = '00000000-0000-4000-8000-0000000071e1';
INSERT INTO auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
VALUES ('00000000-0000-4000-8000-0000000071e2', '00000000-0000-4000-8000-000000000705', 'attacker', 'totp', 'verified', now(), now());
SELECT pg_temp.db07_as('00000000-0000-4000-8000-000000000705', '00000000-0000-4000-8000-0000000070e1', 'aal2', '00000000-0000-4000-8000-0000000071e2', interval '1 minute');
SELECT throws_ok($$SELECT private.require_staff('t_swapped')$$, 'PT403', 'mfa required', 'a newly enrolled authenticator that isn''t the pinned one is refused');
SELECT pg_temp.db07_as('00000000-0000-4000-8000-000000000705', '00000000-0000-4000-8000-0000000070e1', 'aal2', '00000000-0000-4000-8000-0000000071e1', interval '1 minute');
SELECT throws_ok($$SELECT private.require_staff('t_deleted_factor')$$, 'PT403', 'mfa required', 'a session naming the deleted pinned authenticator is refused');
UPDATE auth.mfa_factors SET status = 'unverified' WHERE id = '00000000-0000-4000-8000-0000000071b1';
SELECT pg_temp.db07_as('00000000-0000-4000-8000-000000000702', '00000000-0000-4000-8000-0000000070b1', 'aal2', '00000000-0000-4000-8000-0000000071b1', interval '1 hour');
SELECT throws_ok($$SELECT private.require_staff('t_unverified')$$, 'PT403', 'mfa required', 'a pinned authenticator that is no longer verified is refused');
UPDATE auth.mfa_factors SET status = 'verified' WHERE id = '00000000-0000-4000-8000-0000000071b1';

-- Roles.
SELECT pg_temp.db07_founder('aal2', interval '1 hour');
SELECT lives_ok($$SELECT private.require_staff('t_lookup', '{}', 'court order', true)$$, 'a founder passes a founder-only check');
SELECT pg_temp.db07_as('00000000-0000-4000-8000-000000000702', '00000000-0000-4000-8000-0000000070b1', 'aal2', '00000000-0000-4000-8000-0000000071b1', interval '1 hour');
SELECT lives_ok($$SELECT private.require_staff('t_moderate')$$, 'a moderator passes a staff check');
SELECT throws_ok(
  $$SELECT private.require_staff('t_mod_lookup', '{}', 'curious', true)$$,
  'PT403', 'staff only', 'a moderator is refused a founder-only check'
);
SELECT pg_temp.db07_as('00000000-0000-4000-8000-000000000703', '00000000-0000-4000-8000-0000000070c1', 'aal2', '00000000-0000-4000-8000-0000000071c1', interval '1 hour');
SELECT throws_ok($$SELECT private.require_staff('t_member')$$, 'PT403', 'staff only', 'a member is refused, even with aal2');
SELECT pg_temp.db07_as('00000000-0000-4000-8000-000000000704', '00000000-0000-4000-8000-0000000070d1', 'aal2', '00000000-0000-4000-8000-0000000071d1', interval '1 hour');
SELECT throws_ok($$SELECT private.require_staff('t_nobody')$$, 'PT403', 'staff only', 'a login with no role is refused');
SELECT set_config('request.jwt.claims', jsonb_build_object(
  'sub', '00000000-0000-4000-8000-000000000701', 'session_id', '00000000-0000-4000-8000-0000000070b1')::text, true);
SELECT throws_ok($$SELECT private.require_staff('t_wrong_session')$$, 'PT401', 'signed out', 'a session that is not the login''s is signed out');
SELECT set_config('request.jwt.claims', '', true);
SELECT throws_ok($$SELECT private.require_staff('t_anon')$$, 'PT401', 'signed out', 'no session is signed out');

SELECT is(
  (SELECT count(*)::integer FROM app.audit_log WHERE action LIKE 't\_%' ESCAPE '\'),
  3,
  'only the three calls that passed left audit rows'
);

-- Staff logins can't use the member app, and a member can't become staff.
SELECT pg_temp.db07_founder('aal2', interval '1 hour');
SELECT throws_ok($$SELECT private.require_member()$$, 'PT403', 'profile required', 'a staff login has no member access');
SELECT throws_ok(
  $$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000701', 'db07_founder')$$,
  'PT401', 'signed out', 'a staff login can''t make a profile'
);
SELECT throws_ok(
  $$SELECT private.add_staff('00000000-0000-4000-8000-000000000703', 'moderator', 'oops')$$,
  'P0001', 'a member login can''t be staff; use a separate staff login', 'a member login can''t be made staff'
);

-- What add_staff needs.
SELECT throws_ok(
  $$SELECT private.add_staff('00000000-0000-4000-8000-000000000704', 'moderator', ' ')$$,
  'P0001', 'add_staff needs a reason', 'adding staff needs a reason'
);
SELECT throws_ok(
  $$SELECT private.add_staff('00000000-0000-4000-8000-0000000007ff', 'moderator', 'typo')$$,
  'P0001', 'add_staff: no such login, or it has a phone number', 'adding staff needs an existing login'
);
SELECT throws_ok(
  $$SELECT private.add_staff('00000000-0000-4000-8000-000000000706', 'moderator', 'has a phone')$$,
  'P0001', 'add_staff: no such login, or it has a phone number', 'a login with a phone number can''t be staff'
);
SELECT throws_ok(
  $$SELECT private.add_staff('00000000-0000-4000-8000-000000000707', 'moderator', 'not set up')$$,
  'P0001', 'add_staff: the login needs exactly one verified authenticator app',
  'a login whose authenticator isn''t verified can''t be staff'
);
SELECT throws_ok(
  $$SELECT private.add_staff('00000000-0000-4000-8000-000000000708', 'moderator', 'two apps')$$,
  'P0001', 'add_staff: the login needs exactly one verified authenticator app',
  'a login with two authenticators can''t be staff'
);
SELECT throws_ok(
  $$SELECT private.add_staff('00000000-0000-4000-8000-000000000704', 'admin', 'made up')$$,
  '23514', NULL, 'only founder and moderator are roles'
);

-- Staff rows can't be edited.
SELECT throws_ok(
  $$UPDATE app.staff SET role = 'founder' WHERE login_id = '00000000-0000-4000-8000-000000000702'$$,
  'P0001', 'staff rows can''t be changed; remove the login and add a new one', 'a role can''t be edited in place'
);

-- The reason is a short note with no personal details.
SELECT pg_temp.db07_founder('aal2', interval '1 hour');
SELECT throws_ok($$SELECT private.require_staff('r_phone', '{}', 'reported by 0803 123 4567')$$, '23514', NULL, 'a phone number in the reason is refused');
SELECT throws_ok($$SELECT private.require_staff('r_intl', '{}', 'reported by +234 (803) 123-4567')$$, '23514', NULL, 'an international phone number in the reason is refused');
SELECT throws_ok($$SELECT private.require_staff('r_email', '{}', 'reported by ada@example.com')$$, '23514', NULL, 'an email address in the reason is refused');
SELECT throws_ok($$SELECT private.require_staff('r_lines', '{}', E'spam\nmore')$$, '23514', NULL, 'a reason over several lines is refused');
SELECT throws_ok($$SELECT private.require_staff('r_long', '{}', repeat('a', 201))$$, '23514', NULL, 'a reason over 200 characters is refused');
SELECT lives_ok($$SELECT private.require_staff('r_date', '{}', 'court order of 2026-10-23, 2 posts')$$, 'a date and small numbers are fine');

-- The audit log can't be changed, except by the purge after 12 months.
SELECT throws_ok($$UPDATE app.audit_log SET reason = 'edited'$$, 'P0001', 'audit_log is append-only', 'audit rows can''t be edited');
SELECT throws_ok($$DELETE FROM app.audit_log$$, 'P0001', 'audit_log is append-only', 'audit rows can''t be deleted');
SELECT throws_ok($$TRUNCATE app.audit_log$$, 'P0001', 'audit_log is append-only', 'the audit log can''t be truncated');
INSERT INTO app.audit_log (at, staff_id, action)
VALUES (now() - interval '12 months 1 day', '00000000-0000-4000-8000-000000000701', 'old_action'),
       (now() - interval '11 months', '00000000-0000-4000-8000-000000000701', 'recent_action');
SELECT is(private.purge_audit_log(), 1, 'the purge deletes only rows over 12 months old');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.audit_log WHERE action = 'old_action')
  AND EXISTS (SELECT 1 FROM app.audit_log WHERE action = 'recent_action'),
  'the old row is gone and the recent one stays'
);
SELECT throws_ok($$DELETE FROM app.audit_log WHERE action = 'recent_action'$$, 'P0001', 'audit_log is append-only', 'after the purge, deleting is refused again');
SELECT set_config('now.audit_purge', 'on', true);
SELECT throws_ok($$DELETE FROM app.audit_log WHERE action = 'recent_action'$$, 'P0001', 'audit_log is append-only', 'even with the purge setting on, a row under 12 months old can''t be deleted');
SELECT set_config('now.audit_purge', 'off', true);
SELECT ok(EXISTS (SELECT 1 FROM cron.job WHERE jobname = 'purge_audit_log'), 'the purge runs daily');

-- Removing staff deletes the login, so its sessions and authenticators go, and it can't come back.
SELECT throws_ok(
  $$SELECT private.remove_staff('00000000-0000-4000-8000-000000000704', 'not staff')$$,
  'P0001', 'remove_staff: not staff', 'removing a login that isn''t staff is refused'
);
SELECT lives_ok(
  $$SELECT private.remove_staff('00000000-0000-4000-8000-000000000702', 'left the team')$$,
  'a moderator is removed'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM auth.users WHERE id = '00000000-0000-4000-8000-000000000702')
  AND NOT EXISTS (SELECT 1 FROM auth.sessions WHERE user_id = '00000000-0000-4000-8000-000000000702')
  AND NOT EXISTS (SELECT 1 FROM auth.mfa_factors WHERE user_id = '00000000-0000-4000-8000-000000000702'),
  'the removed login, its sessions and its authenticators are gone'
);
SELECT ok(
  EXISTS (SELECT 1 FROM app.revocation_log
          WHERE kind = 'staff_role_removed' AND ids = ARRAY['00000000-0000-4000-8000-000000000702'::uuid]),
  'removal is in the revocation log'
);
SELECT set_config('request.jwt.claims', jsonb_build_object(
  'sub', '00000000-0000-4000-8000-000000000702', 'session_id', '00000000-0000-4000-8000-0000000070b1')::text, true);
SELECT throws_ok($$SELECT private.require_staff('t_after')$$, 'PT401', 'signed out', 'a removed staff login is signed out on its next call');
SELECT results_eq(
  $$SELECT staff_id, action, target_ids FROM app.audit_log
    WHERE action IN ('founder_added', 'moderator_added', 'staff_removed') ORDER BY id$$,
  $$VALUES (NULL::uuid, 'founder_added'::text, ARRAY['00000000-0000-4000-8000-000000000701'::uuid]),
           (NULL::uuid, 'moderator_added'::text, ARRAY['00000000-0000-4000-8000-000000000702'::uuid]),
           (NULL::uuid, 'moderator_added'::text, ARRAY['00000000-0000-4000-8000-000000000705'::uuid]),
           (NULL::uuid, 'staff_removed'::text, ARRAY['00000000-0000-4000-8000-000000000702'::uuid])$$,
  'adding and removing staff are audited as direct changes, with the role'
);

DELETE FROM auth.users WHERE id = '00000000-0000-4000-8000-000000000705';
SELECT ok(
  EXISTS (SELECT 1 FROM app.revocation_log
          WHERE kind = 'staff_role_removed' AND ids = ARRAY['00000000-0000-4000-8000-000000000705'::uuid]),
  'deleting a staff login in Supabase Auth is in the revocation log too'
);

-- No API key reaches staff data or the staff changes.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM unnest(ARRAY['anon', 'authenticated', 'service_role']) AS role_name
    WHERE has_table_privilege(role_name, 'app.staff', 'SELECT,INSERT,UPDATE,DELETE')
       OR has_table_privilege(role_name, 'app.audit_log', 'SELECT,INSERT,UPDATE,DELETE')
       OR has_sequence_privilege(role_name, 'app.audit_log_id_seq', 'USAGE,SELECT,UPDATE')
  ),
  'no API role can read or write staff, the audit log or its sequence'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM unnest(ARRAY['anon', 'authenticated', 'service_role']) AS role_name
    WHERE has_schema_privilege(role_name, 'app', 'USAGE')
       OR has_schema_privilege(role_name, 'private', 'USAGE')
  ),
  'no API role can use the app or private schemas'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM unnest(ARRAY['anon', 'authenticated', 'service_role']) AS role_name
    WHERE has_function_privilege(role_name, 'private.require_staff(text, uuid[], text, boolean)', 'EXECUTE')
       OR has_function_privilege(role_name, 'private.add_staff(uuid, text, text)', 'EXECUTE')
       OR has_function_privilege(role_name, 'private.remove_staff(uuid, text)', 'EXECUTE')
       OR has_function_privilege(role_name, 'private.purge_audit_log()', 'EXECUTE')
  ),
  'no API role, the service key included, can run the staff check, change staff or purge the log'
);

SELECT * FROM finish();
ROLLBACK;
