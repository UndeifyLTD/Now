-- DB-13 devices and recovery: a session must register its install before any member call (A.10);
-- a new install is a security message; log out of all devices ends every session and phone;
-- adding a recovery email answers the same whoever holds the address (RV3-07) and keeps it
-- encrypted; a phone changes only through check-code.
BEGIN;
SELECT plan(64);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.rate_limits SET max_count = 1000 WHERE action IN ('register_device', 'recovery_email', 'recovery_email_target', 'recovery_email_confirm', 'change_phone');

INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000013' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000013' || lpad(n::text, 2, '0')
FROM generate_series(1, 3) AS n;
-- Sessions: member n's first is 14n1, a second 14n2.
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000014' || n || k)::uuid, ('00000000-0000-4000-8000-0000000013' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 3) AS n, generate_series(1, 2) AS k;
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-0000000013' || lpad(n::text, 2, '0'))::uuid, 'db13_' || n FROM generate_series(1, 3) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db13_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000013' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.as_member(p_n int, p_session int DEFAULT 1) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object(
    'sub', pg_temp.m(p_n), 'session_id', ('00000000-0000-4000-8000-0000000014' || p_n || p_session)::uuid, 'role', 'authenticated'
  )::text, true);
$$;
CREATE FUNCTION pg_temp.jobs(p_kind text) RETURNS bigint LANGUAGE sql AS $$
  SELECT count(*) FROM app.email_jobs WHERE kind = p_kind;
$$;
DELETE FROM pgmq.q_email;

SELECT ok(
  NOT has_function_privilege('anon', 'api.register_device(uuid)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'admin_api.change_phone(uuid,text)', 'EXECUTE')
    AND has_function_privilege('service_role', 'admin_api.claim_emails(integer)', 'EXECUTE')
    AND NOT has_table_privilege('authenticated', 'app.recovery_emails', 'SELECT')
    AND NOT has_table_privilege('service_role', 'app.devices', 'SELECT'),
  'members reach their own calls, the server its own, and nobody the tables'
);

-- A session must register its install (F-02 step 5, A.10).
SELECT pg_temp.as_member(1);
SELECT throws_ok($$SELECT api.get_settings()$$, 'PT403', 'device required', 'a session that hasn''t registered can do nothing');
SELECT is(
  api.register_device('00000000-0000-4000-8000-0000000015a1') - 'status',
  '{"new_device": false}'::jsonb, 'registering the first install ever is no news'
);
SELECT lives_ok($$SELECT api.get_settings()$$, 'then member calls work');
SELECT is(api.register_device('00000000-0000-4000-8000-0000000015a1') ->> 'status', 'registered', 'registering again is the same');
SELECT throws_ok($$SELECT api.register_device('00000000-0000-4000-8000-0000000015a2')$$, 'PT400', NULL, 'but a session belongs to one install');
SELECT throws_ok($$SELECT api.register_device(NULL)$$, 'PT400', NULL, 'an install ID is needed');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.devices WHERE install_hash LIKE '%0000000015a1%')
    AND NOT EXISTS (SELECT 1 FROM app.known_installs WHERE row(app.known_installs.*)::text LIKE '%0000000015a1%'),
  'the install ID is kept only as a keyed hash'
);
SELECT pg_temp.as_member(1, 2);
SELECT is(
  (api.register_device('00000000-0000-4000-8000-0000000015b1') ->> 'new_device')::boolean, true,
  'signing in on another phone is a new device'
);
SELECT is(
  (SELECT count(*) FROM app.notifications WHERE member_id = pg_temp.m(1) AND type = 'new_sign_in'), 1::bigint,
  'and a security message to the member'
);
SELECT is(pg_temp.jobs('new_sign_in'), 0::bigint, 'with no recovery email, no email');

-- Log out of all devices (FR-AUTH-08), even from a session that hasn't registered (review L1).
INSERT INTO auth.sessions (id, user_id, created_at) VALUES ('00000000-0000-4000-8000-000000001413', pg_temp.m(1), now());
SELECT set_config('request.jwt.claims', json_build_object(
  'sub', pg_temp.m(1), 'session_id', '00000000-0000-4000-8000-000000001413', 'role', 'authenticated')::text, true);
INSERT INTO app.push_tokens (member_id, token) VALUES (pg_temp.m(1), 'ExponentPushToken[db13dddddddddddddddd01]');
SELECT is(api.log_out_all_devices() ->> 'status', 'signed_out', 'a member logs out everywhere');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM auth.sessions WHERE user_id = pg_temp.m(1))
    AND NOT EXISTS (SELECT 1 FROM app.devices WHERE member_id = pg_temp.m(1))
    AND NOT EXISTS (SELECT 1 FROM app.push_tokens WHERE member_id = pg_temp.m(1)),
  'every session, device and phone of theirs is gone'
);
SELECT is(
  (SELECT array_agg(kind ORDER BY kind) FROM app.revocation_log WHERE pg_temp.m(1) = ANY (ids)),
  ARRAY['all_sessions_revoked', 'push_token_removed'], 'logged'
);
SELECT throws_ok($$SELECT api.get_settings()$$, 'PT401', NULL, 'and the session they were using no longer works');
SELECT ok(EXISTS (SELECT 1 FROM app.known_installs WHERE member_id = pg_temp.m(1)), 'their phones are still known, so signing in again is no news');

-- Adding a recovery email (FR-AUTH-19, RV3-07).
SELECT pg_temp.as_member(2);
SELECT api.register_device('00000000-0000-4000-8000-0000000015c1');
-- Member 2 has used this phone for a while, so a first address applies at once (see the end).
UPDATE app.known_installs SET first_seen_on = private.lagos_date() - 10 WHERE member_id = pg_temp.m(2);
SELECT throws_ok($$SELECT api.add_recovery_email('not an email')$$, 'PT400', NULL, 'only an email address');
SELECT is(api.add_recovery_email('  Ada@Example.com ') ->> 'status', 'check_your_email', 'a member adds an address');
SELECT ok(
  (SELECT bool_and(position(convert_to('ada@example', 'UTF8') IN email_cipher) = 0) FROM app.recovery_email_requests),
  'kept encrypted'
);
SELECT is(
  (SELECT array_agg(key) FROM pgmq.q_email, jsonb_object_keys(message) AS key), ARRAY['email'],
  'the queue carries only the email''s ID'
);
SELECT ok(NOT EXISTS (SELECT 1 FROM app.recovery_emails WHERE member_id = pg_temp.m(2)), 'nothing is set until it is verified');
SELECT set_config('request.jwt.claims', '', true);
CREATE TEMP TABLE db13_sent AS SELECT admin_api.claim_emails(10) AS r;
SELECT is(
  (SELECT row(r -> 0 ->> 'kind', r -> 0 ->> 'to', (r -> 0 ->> 'token') ~ '^[0-9a-f]{64}$')::text FROM db13_sent),
  '(verify_recovery_email,ada@example.com,t)', 'the server gets the address and a fresh single-use token to send'
);
SELECT ok(
  (SELECT token_hash = encode(extensions.digest((SELECT r -> 0 ->> 'token' FROM db13_sent), 'sha256'), 'hex') FROM app.recovery_email_requests WHERE member_id = pg_temp.m(2) AND used_at IS NULL),
  'only the token''s hash is kept'
);
SELECT is(admin_api.finish_emails(ARRAY[(SELECT (r -> 0 ->> 'message')::bigint FROM db13_sent)]), 1, 'a sent email is confirmed');
SELECT pg_temp.as_member(3);
SELECT api.register_device('00000000-0000-4000-8000-0000000015d1');
SELECT is(
  api.confirm_recovery_email((SELECT r -> 0 ->> 'token' FROM db13_sent)) ->> 'status', 'invalid',
  'someone else''s link does nothing'
);
SELECT pg_temp.as_member(2);
SELECT is(api.confirm_recovery_email(repeat('0', 64)) ->> 'status', 'invalid', 'nor does a made-up one');
SELECT is(api.confirm_recovery_email((SELECT r -> 0 ->> 'token' FROM db13_sent)) ->> 'status', 'verified', 'the member''s own link verifies it');
SELECT is(api.confirm_recovery_email((SELECT r -> 0 ->> 'token' FROM db13_sent)) ->> 'status', 'invalid', 'once');
SELECT is((api.get_settings() ->> 'has_recovery_email')::boolean, true, 'their settings say a recovery email is set');
SELECT ok(api.get_settings()::text NOT LIKE '%ada@%', 'but never show the address');

-- Same answer whoever holds the address.
SELECT pg_temp.as_member(3);
SELECT is(api.add_recovery_email('ada@example.com') ->> 'status', 'check_your_email', 'another member trying the same address gets the same answer');
SELECT ok(
  (SELECT member_id FROM app.email_jobs WHERE kind = 'recovery_email_in_use') = pg_temp.m(2)
    AND NOT EXISTS (SELECT 1 FROM app.recovery_email_requests WHERE member_id = pg_temp.m(3)),
  'but the address''s owner is told instead, and nothing waits for the other member'
);
SELECT pg_temp.as_member(2);
SELECT api.add_recovery_email('ada@example.com');
SELECT is(pg_temp.jobs('verify_recovery_email'), 1::bigint, 'adding the address they already have sends nothing new');

-- Changing it tells the old address, first when it starts (review M4), then when it's done.
SELECT api.add_recovery_email('ada.new@example.com');
SELECT is(pg_temp.jobs('recovery_email_change_started'), 1::bigint, 'the current address hears of a replacement as soon as it is asked for');
SELECT set_config('request.jwt.claims', '', true);
CREATE TEMP TABLE db13_second AS SELECT admin_api.claim_emails(10) AS r;
SELECT pg_temp.as_member(2);
SELECT is(
  api.confirm_recovery_email((SELECT item ->> 'token' FROM db13_second, jsonb_array_elements(r) AS item WHERE item ->> 'kind' = 'verify_recovery_email')),
  jsonb_build_object('status', 'pending', 'takes_effect_on', private.lagos_date(now() + interval '24 hours')),
  'a replacement waits 24 hours (NOW-SF-141)'
);
SELECT ok(
  (SELECT email_hmac = private.account_hmac('email:ada@example.com') AND pending_hmac IS NOT NULL FROM app.recovery_emails WHERE member_id = pg_temp.m(2))
    AND pg_temp.jobs('recovery_email_changed') = 0,
  'meanwhile the old address stays in force'
);
SELECT ok(
  (api.get_settings() ->> 'recovery_email_change_on') IS NOT NULL AND (api.get_settings() ->> 'recovery_email_change_id') IS NOT NULL,
  'and the member sees when it takes effect'
);
SELECT ok(
  EXISTS (SELECT 1 FROM app.notifications WHERE member_id = pg_temp.m(2) AND type = 'recovery_email_change_pending')
    AND pg_temp.jobs('recovery_email_change_started') = 2,
  'the wait starting is a "pending" message and an email to the current address'
);
SELECT api.add_recovery_email('ada.third@example.com');
SELECT set_config('request.jwt.claims', '', true);
CREATE TEMP TABLE db13_third_address AS SELECT admin_api.claim_emails(10) AS r;
SELECT pg_temp.as_member(2);
SELECT is(
  api.confirm_recovery_email((SELECT item ->> 'token' FROM db13_third_address, jsonb_array_elements(r) AS item WHERE item ->> 'kind' = 'verify_recovery_email')) ->> 'status',
  'change_waiting', 'another change can''t replace a waiting one'
);
SELECT is(api.cancel_recovery_email_change() ->> 'status', 'cancelled', 'the member can stop it');
SELECT ok((SELECT pending_hmac IS NULL FROM app.recovery_emails WHERE member_id = pg_temp.m(2)), 'which drops the replacement');
CREATE FUNCTION pg_temp.wait_new() RETURNS void LANGUAGE sql AS $$
  UPDATE app.recovery_emails AS email
  SET pending_cipher = request.email_cipher, pending_hmac = request.email_hmac, change_after = now() + interval '24 hours',
      change_id = gen_random_uuid()
  FROM app.recovery_email_requests AS request
  WHERE email.member_id = pg_temp.m(2) AND request.member_id = pg_temp.m(2)
    AND request.email_hmac = private.account_hmac('email:ada.new@example.com');
$$;
SELECT pg_temp.wait_new();
SELECT set_config('request.jwt.claims', '', true);
SELECT is(private.apply_due_recovery_email_changes(), 0, 'nothing applies before its 24 hours');
SELECT is(
  admin_api.confirm_recovery_email_change(pg_temp.m(2), gen_random_uuid()) ->> 'status', 'nothing_waiting',
  'a fresh code confirms only the change the owner saw'
);
CREATE TEMP TABLE db13_change AS SELECT change_id AS id FROM app.recovery_emails WHERE member_id = pg_temp.m(2);
SELECT is(
  admin_api.confirm_recovery_email_change(pg_temp.m(2), (SELECT id FROM db13_change)) ->> 'status', 'changed',
  'that one applies at once'
);
SELECT is(admin_api.confirm_recovery_email_change(pg_temp.m(2), (SELECT id FROM db13_change)) ->> 'status', 'nothing_waiting', 'once');
SELECT ok(
  (SELECT email_hmac = private.account_hmac('email:ada.new@example.com') FROM app.recovery_emails WHERE member_id = pg_temp.m(2)),
  'the new address is now the recovery email'
);
SELECT ok(
  pg_temp.jobs('recovery_email_changed') = 1
    AND EXISTS (SELECT 1 FROM app.revocation_log WHERE kind = 'recovery_email_changed' AND ids = ARRAY[pg_temp.m(2)])
    AND EXISTS (SELECT 1 FROM app.notifications WHERE member_id = pg_temp.m(2) AND type = 'recovery_email_changed'),
  'the old address is told, the change logged, and their phones get a security message'
);
SELECT set_config('request.jwt.claims', '', true);
DELETE FROM pgmq.q_email;
SELECT private.queue_email('recovery_email_changed', pg_temp.m(2), NULL,
  (SELECT to_cipher FROM app.email_jobs WHERE kind = 'recovery_email_changed'));
SELECT is(
  (SELECT r -> 0 ->> 'to' FROM (SELECT admin_api.claim_emails(10) AS r) AS claimed), 'ada@example.com',
  'that notice goes to the old address'
);

-- A new device now emails the recovery address too.
SELECT pg_temp.as_member(2, 2);
SELECT api.register_device('00000000-0000-4000-8000-0000000015c2');
SELECT is(pg_temp.jobs('new_sign_in'), 1::bigint, 'a new device is emailed to the recovery address');

-- Changing the phone, only through check-code (FR-AUTH-18).
SELECT set_config('request.jwt.claims', '', true);
SELECT throws_ok(format('SELECT admin_api.change_phone(%L, %L)', pg_temp.m(2), 'not a number'), 'PT400', NULL, 'a number is needed');
SELECT is(admin_api.change_phone(pg_temp.m(2), '2348000013' || '03') ->> 'status', 'unavailable', 'never a number another login holds');
INSERT INTO auth.identities (provider_id, user_id, identity_data, provider)
VALUES (pg_temp.m(2)::text, pg_temp.m(2), jsonb_build_object('sub', pg_temp.m(2)::text, 'phone', '234800001302'), 'phone');
SELECT is(admin_api.change_phone(pg_temp.m(2), '+2348000013999') ->> 'status', 'changed', 'otherwise the number changes');
SELECT is(
  (SELECT identity_data ->> 'phone' FROM auth.identities WHERE user_id = pg_temp.m(2) AND provider = 'phone'), '2348000013999',
  'and so does the phone sign-in identity'
);
SELECT is((SELECT phone FROM auth.users WHERE id = pg_temp.m(2)), '2348000013999', 'on the login');
SELECT ok(
  EXISTS (SELECT 1 FROM app.revocation_log WHERE kind = 'phone_changed' AND ids = ARRAY[pg_temp.m(2)])
    AND pg_temp.jobs('phone_changed') = 1,
  'logged, and the recovery address told'
);
SELECT ok(EXISTS (SELECT 1 FROM auth.sessions WHERE user_id = pg_temp.m(2)), 'the member stays signed in');

-- After 24 hours a waiting replacement applies by itself; logging out everywhere cancels one.
UPDATE app.recovery_emails AS email
SET pending_cipher = request.email_cipher, pending_hmac = request.email_hmac, change_after = now() - interval '1 minute',
    change_id = gen_random_uuid()
FROM app.recovery_email_requests AS request
WHERE email.member_id = pg_temp.m(2) AND request.member_id = pg_temp.m(2)
  AND request.email_hmac = private.account_hmac('email:ada@example.com');
SELECT is(private.apply_due_recovery_email_changes(), 1, 'a replacement whose 24 hours are up applies');
SELECT pg_temp.wait_new();
SELECT private.end_all_sessions(pg_temp.m(2));
SELECT ok(
  (SELECT pending_hmac IS NULL AND email_hmac = private.account_hmac('email:ada@example.com') FROM app.recovery_emails WHERE member_id = pg_temp.m(2)),
  'logging out of all devices cancels a waiting replacement, so the owner can stop a thief''s swap'
);

-- No one floods an inbox through many accounts (review M1).
UPDATE app.rate_limits SET max_count = 1 WHERE action = 'recovery_email_target';
SELECT pg_temp.as_member(3);
SELECT throws_ok($$SELECT api.add_recovery_email('ada@example.com')$$, 'PT429', NULL, 'an address gets only so many requests a day, whoever sends them');
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'recovery_email_target';

-- An old link no longer works.
SELECT pg_temp.as_member(3);
SELECT api.add_recovery_email('third@example.com');
SELECT set_config('request.jwt.claims', '', true);
CREATE TEMP TABLE db13_third AS SELECT admin_api.claim_emails(10) AS r;
UPDATE app.recovery_email_requests SET expires_at = now() - interval '1 minute' WHERE member_id = pg_temp.m(3);
SELECT pg_temp.as_member(3);
SELECT is(
  api.confirm_recovery_email((SELECT item ->> 'token' FROM db13_third, jsonb_array_elements(r) AS item WHERE item ->> 'kind' = 'verify_recovery_email')) ->> 'status',
  'invalid', 'a link older than a day does nothing'
);

-- A first address from a phone first used within the last day waits 24 hours (hold review L1).
UPDATE app.recovery_email_requests SET used_at = now() WHERE member_id = pg_temp.m(3) AND used_at IS NULL;
SELECT api.add_recovery_email('fourth@example.com');
SELECT set_config('request.jwt.claims', '', true);
CREATE TEMP TABLE db13_fourth AS SELECT admin_api.claim_emails(10) AS r;
SELECT pg_temp.as_member(3);
SELECT is(
  api.confirm_recovery_email((SELECT item ->> 'token' FROM db13_fourth, jsonb_array_elements(r) AS item WHERE item ->> 'kind' = 'verify_recovery_email')) ->> 'status',
  'pending', 'a first address from a phone first used today waits'
);
SELECT ok(
  (api.get_settings() ->> 'has_recovery_email')::boolean IS FALSE AND (api.get_settings() ->> 'recovery_email_change_on') IS NOT NULL,
  'until then the account has no recovery email, and the member sees when it will'
);
SELECT set_config('request.jwt.claims', '', true);
UPDATE app.recovery_emails SET change_after = now() - interval '1 minute' WHERE member_id = pg_temp.m(3);
SELECT is(private.apply_due_recovery_email_changes(), 1, 'after 24 hours it applies');
SELECT ok(
  (SELECT email_hmac = private.account_hmac('email:fourth@example.com') FROM app.recovery_emails WHERE member_id = pg_temp.m(3))
    AND NOT EXISTS (SELECT 1 FROM app.revocation_log WHERE kind = 'recovery_email_changed' AND ids = ARRAY[pg_temp.m(3)]),
  'as the first address, with nothing replaced to log'
);

SELECT * FROM finish();
ROLLBACK;
