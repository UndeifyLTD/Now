-- DB-16 tester list, the sign-in code check and member invites.
BEGIN;
SELECT plan(29);

-- Tester list: founder-only, stored as keyed hashes.
SELECT is(admin_api.add_beta_testers(ARRAY['2348000001601', '2348000001602', '2348000001601']), 2, 'two testers are added (a repeat counts once)');
SELECT is(admin_api.add_beta_testers(ARRAY['2348000001601']), 0, 'adding a tester again changes nothing');
SELECT is(
  (SELECT count(*) FROM app.beta_testers
   WHERE phone_hmac IN (private.identity_hmac('2348000001601'), private.identity_hmac('2348000001602'))),
  2::bigint,
  'the testers are stored as keyed hashes, one row each'
);
SELECT throws_ok($$SELECT admin_api.add_beta_testers(ARRAY[]::text[])$$, 'PT400', 'bad request', 'an empty list is a bad request');
SELECT throws_ok($$SELECT admin_api.add_beta_testers(ARRAY['0800 000 1603'])$$, 'P0001', 'server error', 'a number that isn''t E.164 is refused');

-- The sign-in code check: the answer stays on the server.
SELECT ok(admin_api.sms_allowed('2348000001601'), 'a tester may get a code');
SELECT ok(admin_api.sms_allowed('+2348000001602'), 'with or without the +');
SELECT ok(NOT admin_api.sms_allowed('2348000001699'), 'someone not on the list may not');
SELECT ok(NOT admin_api.sms_allowed('not a number'), 'garbage is simply no');
SELECT ok(NOT admin_api.sms_allowed(NULL), 'nothing is no');
SELECT is(admin_api.remove_beta_testers(ARRAY['2348000001602']), 1, 'a tester is removed');
SELECT ok(NOT admin_api.sms_allowed('2348000001602'), 'a removed tester gets no code');

-- Who may call what.
SELECT ok(
  has_function_privilege('service_role', 'admin_api.add_beta_testers(text[])', 'EXECUTE')
    AND has_function_privilege('service_role', 'admin_api.remove_beta_testers(text[])', 'EXECUTE')
    AND has_function_privilege('service_role', 'admin_api.sms_allowed(text)', 'EXECUTE'),
  'the service key can manage the list and ask the code question'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['admin_api.add_beta_testers(text[])', 'admin_api.remove_beta_testers(text[])', 'admin_api.sms_allowed(text)']) AS f(sig)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated']) AS r(role_name)
    WHERE has_function_privilege(r.role_name, f.sig, 'EXECUTE')
  ),
  'the app can''t touch the tester list or ask the code question'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_class AS c JOIN pg_namespace AS n ON n.oid = c.relnamespace
    WHERE n.nspname = 'admin_api' AND c.relkind IN ('r', 'v', 'm', 'S', 'p', 'f')
  ),
  'admin_api holds functions only (no tables, views or sequences)'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_class AS c JOIN pg_namespace AS n ON n.oid = c.relnamespace
    WHERE n.nspname IN ('app', 'private', 'admin_api', 'api', 'analytics') AND c.relkind IN ('r', 'v', 'm', 'p')
      AND has_table_privilege('service_role', c.oid, 'SELECT,INSERT,UPDATE,DELETE')
  ),
  'the service key has no rights on any project table'
);

-- Invite codes.
SELECT ok(
  (SELECT bool_and(code ~ '^[2-9A-HJ-NP-Za-km-z]{16}$') FROM (SELECT private.new_invite_code() AS code FROM generate_series(1, 200)) AS codes),
  'codes are 16 characters with no look-alikes (0, O, 1, I, l)'
);
SELECT is(
  (SELECT count(DISTINCT code) FROM (SELECT private.new_invite_code() AS code FROM generate_series(1, 200)) AS codes),
  200::bigint,
  '200 codes are all different'
);

-- create_invite, as full members 1611 and 1612.
INSERT INTO auth.users (id, aud, role, phone)
VALUES
  ('00000000-0000-4000-8000-000000001611', 'authenticated', 'authenticated', '2348000001611'),
  ('00000000-0000-4000-8000-000000001612', 'authenticated', 'authenticated', '2348000001612');
INSERT INTO auth.sessions (id, user_id, created_at)
VALUES
  ('00000000-0000-4000-8000-0000000016a1', '00000000-0000-4000-8000-000000001611', now()),
  ('00000000-0000-4000-8000-0000000016a2', '00000000-0000-4000-8000-000000001612', now());
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username)
VALUES ('00000000-0000-4000-8000-000000001611', 'db16_member'), ('00000000-0000-4000-8000-000000001612', 'db16_other');
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
VALUES ('00000000-0000-4000-8000-000000001611', true, 1), ('00000000-0000-4000-8000-000000001612', true, 1);

CREATE FUNCTION pg_temp.db16_as(p_user text)
RETURNS void
LANGUAGE sql
AS $$
  SELECT set_config(
    'request.jwt.claims',
    json_build_object(
      'sub', '00000000-0000-4000-8000-00000000' || p_user,
      'session_id', '00000000-0000-4000-8000-0000000016a' || right(p_user, 1),
      'role', 'authenticated'
    )::text,
    true
  );
$$;

-- The app is out of read-only mode for these tests (the default keeps it read-only).
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';

SELECT pg_temp.db16_as('1611');
CREATE TEMP TABLE db16_invite AS SELECT api.create_invite() AS result;
SELECT is((SELECT result ->> 'status' FROM db16_invite), 'created', 'a member makes an invite');
SELECT ok((SELECT result ->> 'code' FROM db16_invite) ~ '^[2-9A-HJ-NP-Za-km-z]{16}$', 'with a 16-character code');
SELECT is(
  (SELECT result ->> 'expires_on' FROM db16_invite),
  private.lagos_date(now() + interval '14 days')::text,
  'it expires in 14 days, shown as a date'
);
SELECT is(
  (SELECT inviter_id FROM app.invites WHERE code = (SELECT result ->> 'code' FROM db16_invite)),
  '00000000-0000-4000-8000-000000001611'::uuid,
  'the member is the invite group'
);

SELECT api.create_invite() FROM generate_series(1, 4);
SELECT throws_ok($$SELECT api.create_invite()$$, 'PT429', 'too many', 'the sixth invite in a day is refused');

SELECT pg_temp.db16_as('1612');
SELECT is(api.create_invite() ->> 'status', 'created', 'another member''s limit is separate');

-- At most 10 unused live invites at a time.
INSERT INTO app.invites (code, inviter_id, expires_at)
SELECT 'Db16Unused' || lpad(n::text, 6, '0'), '00000000-0000-4000-8000-000000001612', now() + interval '7 days'
FROM generate_series(1, 9) AS n;
SELECT is(api.create_invite() ->> 'status', 'too_many_unused', 'a member with 10 unused invites must use or lose some first');
UPDATE app.invites SET revoked = true WHERE code = 'Db16Unused000001';
SELECT is(api.create_invite() ->> 'status', 'created', 'a revoked invite frees a slot');

-- Read-only mode.
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'read_only';
SELECT is(api.create_invite() ->> 'status', 'read_only', 'no invites while the app is read-only');
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';

SELECT pg_temp.db16_as('1611');
UPDATE app.members SET status = 'banned' WHERE id = '00000000-0000-4000-8000-000000001611';
SELECT throws_ok($$SELECT api.create_invite()$$, 'PT401', 'signed out', 'a banned member can''t invite');

SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok($$SELECT api.create_invite()$$, 'PT401', 'signed out', 'a guest can''t invite');

SELECT * FROM finish();
ROLLBACK;
