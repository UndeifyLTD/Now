-- DB-59 recycled numbers: a code sign-in to an account unused 90 days or more, on a phone it has
-- never used, needs a code from the recovery email, or the support check (E14, EC-126).
BEGIN;
SELECT plan(23);

UPDATE app.rate_limits SET max_count = 1000 WHERE action IN ('sign_in_email_code', 'sign_in_email_code_account');

-- Members 1 and 2 haven't been used for 120 days (1 has a recovery email, 2 hasn't); 3 is active.
INSERT INTO auth.users (id, aud, role, phone, created_at, last_sign_in_at)
SELECT ('00000000-0000-4000-8000-0000000059' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000059' || lpad(n::text, 2, '0'),
       now() - interval '200 days', CASE WHEN n = 3 THEN now() - interval '2 days' ELSE now() - interval '120 days' END
FROM generate_series(1, 4) AS n;
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-0000000059' || lpad(n::text, 2, '0'))::uuid, 'db59_' || n FROM generate_series(1, 3) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db59_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000059' || lpad(p_n::text, 2, '0'))::uuid;
$$;
INSERT INTO app.known_installs (member_id, install_hash, first_seen_on, last_seen_on)
VALUES (pg_temp.m(1), private.account_hmac('install:00000000-0000-4000-8000-0000000059a1'), private.lagos_date() - 150, private.lagos_date() - 120);
INSERT INTO app.recovery_emails (member_id, email_cipher, email_hmac, verified_on)
VALUES (pg_temp.m(1), extensions.pgp_sym_encrypt('owner@example.com', private.recovery_email_key()),
        private.account_hmac('email:owner@example.com'), private.lagos_date() - 160);
DELETE FROM pgmq.q_email;
CREATE FUNCTION pg_temp.gate(p_n int, p_install text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT admin_api.sign_in_gate(pg_temp.m(p_n), p_install::uuid);
$$;

SELECT ok(
  NOT has_function_privilege('authenticated', 'admin_api.sign_in_gate(uuid,uuid)', 'EXECUTE')
    AND has_function_privilege('service_role', 'admin_api.sign_in_gate(uuid,uuid)', 'EXECUTE')
    AND NOT has_table_privilege('service_role', 'app.sign_in_email_checks', 'SELECT'),
  'only check-code, with the service key, asks'
);

-- Who signs in as usual.
SELECT is(pg_temp.gate(3, '00000000-0000-4000-8000-0000000059b1') ->> 'status', 'allowed', 'an account used within 90 days');
SELECT is(pg_temp.gate(1, '00000000-0000-4000-8000-0000000059a1') ->> 'status', 'allowed', 'a dormant account on a phone it has used');
SELECT is(pg_temp.gate(4, '00000000-0000-4000-8000-0000000059b1') ->> 'status', 'allowed', 'a login with no profile yet (a new account)');
SELECT throws_ok(format('SELECT admin_api.sign_in_gate(%L, NULL)', pg_temp.m(1)), 'PT400', NULL, 'the attempt''s install is needed');

-- A dormant account on a new phone.
CREATE TEMP TABLE db59_gate AS SELECT pg_temp.gate(1, '00000000-0000-4000-8000-0000000059b2') AS r;
SELECT is((SELECT r ->> 'status' FROM db59_gate), 'email_code_sent', 'a dormant account on a new phone needs its recovery email');
SELECT is(pg_temp.gate(2, '00000000-0000-4000-8000-0000000059b2') ->> 'status', 'support_check', 'without one, the support check');
SELECT ok(
  (SELECT bool_and(r::text NOT LIKE '%owner@%') FROM db59_gate), 'the answer never shows the address'
);
CREATE TEMP TABLE db59_sent AS SELECT admin_api.claim_emails(10) AS r;
SELECT is(
  (SELECT row(r -> 0 ->> 'kind', r -> 0 ->> 'to', (r -> 0 ->> 'token') ~ '^[0-9]{6}$')::text FROM db59_sent),
  '(sign_in_code,owner@example.com,t)', 'a 6-digit code goes to the recovery email'
);
SELECT ok(
  (SELECT code_hash IS NOT NULL AND code_hash <> (SELECT r -> 0 ->> 'token' FROM db59_sent) FROM app.sign_in_email_checks
   WHERE id = (SELECT (r ->> 'check')::uuid FROM db59_gate)),
  'only a keyed hash of it is kept'
);
CREATE FUNCTION pg_temp.verify(p_n int, p_code text) RETURNS text LANGUAGE sql AS $$
  SELECT admin_api.verify_sign_in_email_code(pg_temp.m(p_n), (SELECT (r ->> 'check')::uuid FROM db59_gate), '00000000-0000-4000-8000-0000000059b2', p_code) ->> 'status';
$$;
SELECT is(
  pg_temp.verify(1, CASE WHEN (SELECT r -> 0 ->> 'token' FROM db59_sent) = '000000' THEN '000001' ELSE '000000' END),
  'wrong', 'a wrong code is refused'
);
SELECT is(pg_temp.verify(3, (SELECT r -> 0 ->> 'token' FROM db59_sent)), 'expired', 'another account''s check does nothing');
SELECT is(
  admin_api.verify_sign_in_email_code(pg_temp.m(1), (SELECT (r ->> 'check')::uuid FROM db59_gate), '00000000-0000-4000-8000-0000000059b9',
    (SELECT r -> 0 ->> 'token' FROM db59_sent)) ->> 'status',
  'expired', 'nor does the right code from another phone'
);
SELECT is(pg_temp.verify(1, (SELECT r -> 0 ->> 'token' FROM db59_sent)), 'verified', 'the right code lets the sign-in go ahead');
SELECT is(pg_temp.verify(1, (SELECT r -> 0 ->> 'token' FROM db59_sent)), 'expired', 'once');

-- Five wrong tries lock a check; an old one expires.
CREATE TEMP TABLE db59_second AS SELECT pg_temp.gate(1, '00000000-0000-4000-8000-0000000059b3') AS r;
SELECT admin_api.claim_emails(10);
CREATE FUNCTION pg_temp.verify2(p_code text) RETURNS text LANGUAGE sql AS $$
  SELECT admin_api.verify_sign_in_email_code(pg_temp.m(1), (SELECT (r ->> 'check')::uuid FROM db59_second), '00000000-0000-4000-8000-0000000059b3', p_code) ->> 'status';
$$;
SELECT pg_temp.verify2('abcdef') FROM generate_series(1, 4);
SELECT is(pg_temp.verify2('abcdef'), 'locked', 'five wrong tries lock it');
SELECT is(pg_temp.verify2('123456'), 'locked', 'and it stays locked');
CREATE TEMP TABLE db59_third AS SELECT pg_temp.gate(1, '00000000-0000-4000-8000-0000000059b4') AS r;
UPDATE app.sign_in_email_checks SET expires_at = now() - interval '1 minute' WHERE id = (SELECT (r ->> 'check')::uuid FROM db59_third);
SELECT is((SELECT count(*) FROM jsonb_array_elements(admin_api.claim_emails(10))), 0::bigint, 'no code is sent for a check already expired');

-- A session refreshed recently counts as use.
INSERT INTO auth.sessions (id, user_id, created_at, updated_at)
VALUES ('00000000-0000-4000-8000-0000000059c2', pg_temp.m(2), now() - interval '100 days', now() - interval '1 hour');
SELECT is(pg_temp.gate(2, '00000000-0000-4000-8000-0000000059b5') ->> 'status', 'allowed', 'a session refreshed recently means the account is in use');
UPDATE app.known_installs SET last_seen_on = private.lagos_date() - 400 WHERE member_id = pg_temp.m(1);
SELECT is(pg_temp.gate(1, '00000000-0000-4000-8000-0000000059a1') ->> 'status', 'email_code_sent', 'a phone unseen for over a year no longer counts as known');

UPDATE app.rate_limits SET max_count = 1 WHERE action = 'sign_in_email_code';
SELECT is(pg_temp.gate(1, '00000000-0000-4000-8000-0000000059b6') ->> 'status', 'email_code_sent', 'each phone gets its own daily codes');
SELECT throws_ok(
  format('SELECT admin_api.sign_in_gate(%L, %L)', pg_temp.m(1), '00000000-0000-4000-8000-0000000059b6'),
  'PT429', NULL, 'up to a limit per phone'
);
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'sign_in_email_code';
UPDATE app.rate_limits SET max_count = 5 WHERE action = 'sign_in_email_code_account';
SELECT throws_ok(
  format('SELECT admin_api.sign_in_gate(%L, %L)', pg_temp.m(1), '00000000-0000-4000-8000-0000000059b7'),
  'PT429', NULL, 'and a limit per account'
);

SELECT * FROM finish();
ROLLBACK;
