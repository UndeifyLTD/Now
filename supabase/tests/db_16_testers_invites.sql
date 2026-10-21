-- DB-16 tester list, the SMS check and member invites.
BEGIN;
SELECT plan(24);

-- Tester list: founder-only, stored as keyed hashes.
SELECT is(admin_api.add_beta_testers(ARRAY['2348000001601', '2348000001602', '2348000001601']), 2, 'two testers are added (a repeat counts once)');
SELECT is(admin_api.add_beta_testers(ARRAY['2348000001601']), 0, 'adding a tester again changes nothing');
SELECT ok(
  EXISTS (SELECT 1 FROM app.beta_testers WHERE phone_hmac = private.identity_hmac('2348000001601')),
  'the tester is stored as a keyed hash'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.beta_testers WHERE phone_hmac LIKE '%2348000001601%'),
  'the number itself is not stored'
);
SELECT throws_ok($$SELECT admin_api.add_beta_testers(ARRAY[]::text[])$$, 'PT400', 'bad request', 'an empty list is a bad request');
SELECT throws_ok($$SELECT admin_api.add_beta_testers(ARRAY['0800 000 1603'])$$, 'P0001', 'server error', 'a number that isn''t E.164 is refused');

-- The SMS check: the answer stays on the server.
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
    AND has_function_privilege('service_role', 'admin_api.sms_allowed(text)', 'EXECUTE'),
  'the service key can manage the list and ask the SMS question'
);
SELECT ok(
  NOT has_function_privilege('anon', 'admin_api.sms_allowed(text)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'admin_api.sms_allowed(text)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'admin_api.add_beta_testers(text[])', 'EXECUTE'),
  'the app can''t touch the tester list or ask the SMS question'
);
SELECT ok(
  NOT has_table_privilege('service_role', 'app.beta_testers', 'SELECT,INSERT,UPDATE,DELETE'),
  'the service key can''t read the list directly'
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

-- create_invite, as a full member.
INSERT INTO auth.users (id, aud, role, phone) VALUES ('00000000-0000-4000-8000-000000001611', 'authenticated', 'authenticated', '2348000001611');
INSERT INTO auth.sessions (id, user_id, created_at) VALUES ('00000000-0000-4000-8000-0000000016a1', '00000000-0000-4000-8000-000000001611', now());
INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000001611', 'db16_member');
INSERT INTO app.member_private (member_id, is_18_plus, rules_version) VALUES ('00000000-0000-4000-8000-000000001611', true, 1);
SELECT set_config(
  'request.jwt.claims',
  '{"sub":"00000000-0000-4000-8000-000000001611","session_id":"00000000-0000-4000-8000-0000000016a1","role":"authenticated"}',
  true
);

CREATE TEMP TABLE db16_invite AS SELECT api.create_invite() AS result;
SELECT ok((SELECT result ->> 'code' FROM db16_invite) ~ '^[2-9A-HJ-NP-Za-km-z]{16}$', 'a member gets an invite code');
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

UPDATE app.members SET status = 'banned' WHERE id = '00000000-0000-4000-8000-000000001611';
SELECT throws_ok($$SELECT api.create_invite()$$, 'PT401', 'signed out', 'a banned member can''t invite');

SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok($$SELECT api.create_invite()$$, 'PT401', 'signed out', 'a guest can''t invite');

SELECT * FROM finish();
ROLLBACK;
