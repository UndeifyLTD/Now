-- DB-04 require_member: live session, complete profile, active, current rules.
BEGIN;
SELECT plan(14);

SELECT throws_ok($$SELECT private.profile_required()$$, 'PT403', 'profile required', 'profile_required is PT403');
SELECT throws_ok($$SELECT private.rules_required()$$, 'PT403', 'rules', 'rules_required is PT403');

-- 411: full member. 412: login without a profile. 413: profile without private details.
INSERT INTO auth.users (id, aud, role)
VALUES
  ('00000000-0000-4000-8000-000000000411', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-000000000412', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-000000000413', 'authenticated', 'authenticated');
INSERT INTO auth.sessions (id, user_id, created_at)
VALUES
  ('00000000-0000-4000-8000-0000000041a1', '00000000-0000-4000-8000-000000000411', now()),
  ('00000000-0000-4000-8000-0000000041b1', '00000000-0000-4000-8000-000000000412', now()),
  ('00000000-0000-4000-8000-0000000041c1', '00000000-0000-4000-8000-000000000413', now());
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username)
VALUES
  ('00000000-0000-4000-8000-000000000411', 'db04_member'),
  ('00000000-0000-4000-8000-000000000413', 'db04_half');
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
VALUES ('00000000-0000-4000-8000-000000000411', true, 1);

CREATE FUNCTION pg_temp.db04m_claims(p_sub text, p_session text)
RETURNS void
LANGUAGE sql
AS $$
  SELECT set_config(
    'request.jwt.claims',
    json_build_object('sub', p_sub, 'session_id', p_session, 'role', 'authenticated')::text,
    true
  );
$$;

SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok($$SELECT private.require_member()$$, 'PT401', 'signed out', 'a guest is signed out');

SELECT pg_temp.db04m_claims('00000000-0000-4000-8000-000000000411', '00000000-0000-4000-8000-0000000041ff');
SELECT throws_ok($$SELECT private.require_member()$$, 'PT401', 'signed out', 'an ended session is signed out');

SELECT pg_temp.db04m_claims('00000000-0000-4000-8000-000000000412', '00000000-0000-4000-8000-0000000041b1');
SELECT throws_ok($$SELECT private.require_member()$$, 'PT403', 'profile required', 'a login without a profile must make one');

SELECT pg_temp.db04m_claims('00000000-0000-4000-8000-000000000413', '00000000-0000-4000-8000-0000000041c1');
SELECT throws_ok($$SELECT private.require_member()$$, 'PT403', 'profile required', 'a profile without private details is refused (fails closed)');

SELECT pg_temp.db04m_claims('00000000-0000-4000-8000-000000000411', '00000000-0000-4000-8000-0000000041a1');
SELECT is(private.require_member(), '00000000-0000-4000-8000-000000000411'::uuid, 'an active member on the current rules is let in');

UPDATE app.app_config SET value = '2'::jsonb WHERE key = 'rules_version';
SELECT throws_ok($$SELECT private.require_member()$$, 'PT403', 'rules', 'new rules must be accepted first');
UPDATE app.member_private SET rules_version = 2 WHERE member_id = '00000000-0000-4000-8000-000000000411';
SELECT is(private.require_member(), '00000000-0000-4000-8000-000000000411'::uuid, 'after accepting them the member is let in again');

UPDATE app.members SET status = 'banned' WHERE id = '00000000-0000-4000-8000-000000000411';
SELECT throws_ok($$SELECT private.require_member()$$, 'PT401', 'signed out', 'a banned member is signed out');
SELECT throws_ok($$SELECT private.require_edge_or_member()$$, 'PT401', 'signed out', 'require_edge_or_member applies the member check too');

UPDATE app.members SET status = 'pending_deletion' WHERE id = '00000000-0000-4000-8000-000000000411';
SELECT throws_ok($$SELECT private.require_member()$$, 'PT401', 'signed out', 'a member deleting their account is signed out');

UPDATE app.members SET status = 'active' WHERE id = '00000000-0000-4000-8000-000000000411';
DELETE FROM app.app_config WHERE key = 'rules_version';
SELECT throws_ok($$SELECT private.require_member()$$, 'P0001', 'server error', 'a missing rules version fails closed');

SELECT ok(
  NOT has_function_privilege('anon', 'private.require_member()', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'private.require_member()', 'EXECUTE')
    AND NOT has_function_privilege('service_role', 'private.require_member()', 'EXECUTE'),
  'require_member isn''t callable by API roles'
);

SELECT * FROM finish();
ROLLBACK;
