-- DB-11 create_profile and accept_rules.
BEGIN;
SELECT plan(57);

-- Sign-ups open for these tests (the defaults keep them closed until the SMS cap is set).
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'signups_enabled';
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.app_config SET value = jsonb_set(value, '{monthly_cap_usd}', '10') WHERE key = 'sms_limits';
-- Plenty of room for the many calls below; the rate test sets its own limit.
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'create_profile';

-- 501 invites; 502 is under 18; 503 signs up; 504 tries a used invite; 505 hits the rate limit;
-- 506 has no profile; 507 has no phone; 508 is exactly 18; 509 is a day short of 18;
-- 511 signs up while invites are off; 512 is invited by a banned member.
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-000000000' || n)::uuid, 'authenticated', 'authenticated',
       CASE WHEN n = '507' THEN NULL ELSE '2348000000' || n END
FROM unnest(ARRAY['501', '502', '503', '504', '505', '506', '507', '508', '509', '511', '512', '513']) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000005' || right(id::text, 2))::uuid, id, now()
FROM auth.users WHERE id::text LIKE '00000000-0000-4000-8000-0000000005%';
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username)
VALUES ('00000000-0000-4000-8000-000000000501', 'ada_inviter'), ('00000000-0000-4000-8000-000000000513', 'banned_inviter');
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
VALUES ('00000000-0000-4000-8000-000000000501', true, 1), ('00000000-0000-4000-8000-000000000513', true, 1);
UPDATE app.members SET status = 'banned' WHERE id = '00000000-0000-4000-8000-000000000513';
INSERT INTO app.invites (code, inviter_id, expires_at, revoked, created_at)
VALUES
  ('Db11Invite0Code0A', '00000000-0000-4000-8000-000000000501', now() + interval '7 days', false, now()),
  ('Db11Invite0Code0B', '00000000-0000-4000-8000-000000000501', now() + interval '7 days', false, now()),
  ('Db11Invite0Code0C', '00000000-0000-4000-8000-000000000501', now() + interval '7 days', false, now()),
  ('Db11Expired0Code0', '00000000-0000-4000-8000-000000000501', now() - interval '1 day', false, now() - interval '8 days'),
  ('Db11Revoked0Code0', '00000000-0000-4000-8000-000000000501', now() + interval '7 days', true, now()),
  ('Db11Banned0Code00', '00000000-0000-4000-8000-000000000513', now() + interval '7 days', false, now());

CREATE FUNCTION pg_temp.db11_as(p_user text)
RETURNS void
LANGUAGE sql
AS $$
  SELECT set_config(
    'request.jwt.claims',
    json_build_object(
      'sub', '00000000-0000-4000-8000-000000000' || p_user,
      'session_id', '00000000-0000-4000-8000-0000000005' || right(p_user, 2),
      'role', 'authenticated'
    )::text,
    true
  );
$$;

CREATE FUNCTION pg_temp.db11_profile(
  p_username text,
  p_dob date DEFAULT '1995-05-05',
  p_invite text DEFAULT 'Db11Invite0Code0A',
  p_rules integer DEFAULT 1,
  p_type text DEFAULT 'public',
  p_display text DEFAULT 'Test Person',
  p_interests text[] DEFAULT ARRAY['eat']
)
RETURNS jsonb
LANGUAGE sql
AS $$ SELECT api.create_profile(p_username, p_display, p_dob, p_invite, p_rules, p_type, p_interests) $$;

-- Access, keys and switches.
SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok($$SELECT pg_temp.db11_profile('guest_user')$$, 'PT401', 'signed out', 'a guest can''t make a profile');
SELECT ok(has_function_privilege('authenticated', 'api.create_profile(text, text, date, text, integer, text, text[])', 'EXECUTE'), 'signed-in callers can call create_profile');
SELECT ok(NOT has_function_privilege('anon', 'api.create_profile(text, text, date, text, integer, text, text[])', 'EXECUTE'), 'guests can''t call create_profile');
SELECT ok(EXISTS (SELECT 1 FROM vault.decrypted_secrets WHERE name = 'identity_key' AND length(decrypted_secret) = 64), 'the migration made the identity key in Vault');
SELECT throws_ok($$SELECT private.identity_hmac('+234 0800 000 0502')$$, 'P0001', 'server error', 'a number that isn''t canonical is refused, not changed');
SELECT is(private.identity_hmac('+2348000000502'), private.identity_hmac('2348000000502'), 'the + of E.164 doesn''t change the hash');

SELECT pg_temp.db11_as('503');
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'signups_enabled';
SELECT is(pg_temp.db11_profile('ada_eze')->>'status', 'signups_closed', 'no profiles while sign-ups are switched off');
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'signups_enabled';
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'read_only';
SELECT is(pg_temp.db11_profile('ada_eze')->>'status', 'signups_closed', 'no profiles in read-only mode');
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';

SELECT pg_temp.db11_as('507');
SELECT throws_ok($$SELECT pg_temp.db11_profile('no_phone')$$, 'PT401', 'signed out', 'a login without a phone number is refused');

-- Malformed input is an error.
SELECT pg_temp.db11_as('503');
-- Tomorrow in Lagos, the clock create_profile uses (UTC's tomorrow is Lagos's today from 23:00 UTC).
SELECT throws_ok($$SELECT pg_temp.db11_profile('ada_eze', p_dob => private.lagos_date() + 1)$$, 'PT400', 'bad request', 'a birth date in the future is a bad request');
SELECT throws_ok($$SELECT pg_temp.db11_profile('ada_eze', p_type => 'secret')$$, 'PT400', 'bad request', 'an unknown account type is a bad request');
SELECT throws_ok($$SELECT pg_temp.db11_profile('ada_eze', p_interests => ARRAY['nightlife'])$$, 'PT400', 'bad request', 'an unknown interest is a bad request');
SELECT throws_ok($$SELECT pg_temp.db11_profile('ada_eze', p_interests => array_fill('eat'::text, ARRAY[7]))$$, 'PT400', 'bad request', 'more than six interests is a bad request');

-- Under 18: refused and remembered for 30 days as a keyed hash, even across a new login.
SELECT pg_temp.db11_as('502');
SELECT is(
  pg_temp.db11_profile('young_one', p_dob => (now() - interval '17 years')::date)->>'status',
  'under_18',
  'someone under 18 is refused'
);
SELECT ok(
  EXISTS (SELECT 1 FROM app.age_refusals
          WHERE identity_hmac = private.identity_hmac('2348000000502')
            AND refused_until > now() + interval '29 days'),
  'the refusal is remembered for 30 days as a keyed hash'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.age_refusals WHERE identity_hmac LIKE '%2348000000502%'),
  'the phone number itself is not stored'
);
SELECT is(pg_temp.db11_profile('young_one', p_dob => '1990-01-01')->>'status', 'under_18', 'changing the birth date afterwards doesn''t help');
SELECT ok(NOT EXISTS (SELECT 1 FROM app.members WHERE username = 'young_one'), 'no profile was made');
DELETE FROM auth.users WHERE id = '00000000-0000-4000-8000-000000000502';
INSERT INTO auth.users (id, aud, role, phone) VALUES ('00000000-0000-4000-8000-000000000510', 'authenticated', 'authenticated', '2348000000502');
INSERT INTO auth.sessions (id, user_id, created_at) VALUES ('00000000-0000-4000-8000-000000000510', '00000000-0000-4000-8000-000000000510', now());
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
SELECT pg_temp.db11_as('510');
SELECT is(pg_temp.db11_profile('young_again', p_dob => '1990-01-01')->>'status', 'under_18', 'a new login with the same number is still refused');

SELECT pg_temp.db11_as('508');
SELECT is(
  pg_temp.db11_profile('just_eighteen', p_dob => (private.lagos_date() - interval '18 years')::date, p_invite => 'Db11Invite0Code0B')->>'status',
  'created',
  'someone 18 today (Lagos date) can sign up'
);
SELECT pg_temp.db11_as('509');
SELECT is(
  pg_temp.db11_profile('nearly_eighteen', p_dob => (private.lagos_date() - interval '18 years' + interval '1 day')::date)->>'status',
  'under_18',
  'someone a day short of 18 is refused'
);

-- Rules, invites, usernames, display names.
SELECT pg_temp.db11_as('503');
SELECT is(pg_temp.db11_profile('ada_eze', p_rules => 0)->>'status', 'rules_changed', 'old rules are refused');
SELECT is(pg_temp.db11_profile('ada_eze', p_invite => NULL)->>'status', 'invite_invalid', 'no invite while invites are required');
SELECT is(pg_temp.db11_profile('ada_eze', p_invite => 'WrongInviteCode00')->>'status', 'invite_invalid', 'a wrong invite code');
SELECT is(pg_temp.db11_profile('ada_eze', p_invite => 'Db11Expired0Code0')->>'status', 'invite_invalid', 'an expired invite');
SELECT is(pg_temp.db11_profile('ada_eze', p_invite => 'Db11Revoked0Code0')->>'status', 'invite_invalid', 'a revoked invite');
SELECT is(pg_temp.db11_profile('ada_eze', p_invite => 'Db11Banned0Code00')->>'status', 'invite_invalid', 'an invite from a banned member');
SELECT is(pg_temp.db11_profile('Bad Name')->>'status', 'username_invalid', 'a username with a space');
SELECT is(pg_temp.db11_profile('now.team')->>'status', 'username_not_allowed', 'a reserved name with a dot');
SELECT is(pg_temp.db11_profile('N0W')->>'status', 'username_not_allowed', 'a reserved name in look-alike digits');
SELECT is(pg_temp.db11_profile('adm1n')->>'status', 'username_not_allowed', 'admin with a 1');
SELECT is(pg_temp.db11_profile('now4dmin')->>'status', 'username_not_allowed', 'now admin with a 4');
SELECT is(pg_temp.db11_profile('adrnin')->>'status', 'username_not_allowed', 'admin with rn for m');
SELECT is(pg_temp.db11_profile('novv')->>'status', 'username_not_allowed', 'now with vv for w');
SELECT is(pg_temp.db11_profile('7eam')->>'status', 'username_not_allowed', 'team with a 7');
SELECT is(pg_temp.db11_profile('the.now.team')->>'status', 'username_not_allowed', 'a name containing the NOW team');
SELECT is(pg_temp.db11_profile('undeify_support')->>'status', 'username_not_allowed', 'a name containing the company');
SELECT is(pg_temp.db11_profile('ada_inviter')->>'status', 'username_taken', 'a taken username');
SELECT is(pg_temp.db11_profile('ada_eze', p_display => E'Ada ‮eze')->>'status', 'display_name_invalid', 'a display name with a direction override');
SELECT is(pg_temp.db11_profile('ada_eze', p_display => 'NOW Support')->>'status', 'display_name_not_allowed', 'a display name posing as NOW support');
SELECT is(pg_temp.db11_profile('ada_eze', p_display => E'Ada ✔')->>'status', 'display_name_not_allowed', 'a display name with a check mark');
SELECT ok(NOT EXISTS (SELECT 1 FROM app.members WHERE id = '00000000-0000-4000-8000-000000000503'), 'nothing was made by the refused attempts');

-- Success.
SELECT is(
  pg_temp.db11_profile('Ada.Eze', p_type => 'private', p_interests => ARRAY['eat', 'cafes', 'eat'])->>'status',
  'created',
  'a valid sign-up makes the profile'
);
SELECT is(
  (SELECT ROW(username, is_private, status, cohort)::text FROM app.members WHERE id = '00000000-0000-4000-8000-000000000503'),
  '(ada.eze,t,active,member)',
  'the username is stored in lower case, with the chosen account type'
);
SELECT is(
  (SELECT ROW(is_18_plus, rules_version, (SELECT array_agg(i ORDER BY i) FROM unnest(interests) AS i))::text
   FROM app.member_private WHERE member_id = '00000000-0000-4000-8000-000000000503'),
  '(t,1,"{cafes,eat}")',
  'private details keep 18 or over, the server''s rules version and the interests without repeats'
);
SELECT is(
  (SELECT used_by FROM app.invites WHERE code = 'Db11Invite0Code0A'),
  '00000000-0000-4000-8000-000000000503'::uuid,
  'the invite records who joined with it'
);
SELECT is(pg_temp.db11_profile('another_name')->>'status', 'exists', 'a second profile for the same login is refused');

SELECT pg_temp.db11_as('504');
SELECT is(pg_temp.db11_profile('second_joiner')->>'status', 'invite_invalid', 'a used invite can''t be used again');

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'require_invite';
SELECT pg_temp.db11_as('511');
SELECT is(pg_temp.db11_profile('open_joiner', p_invite => NULL)->>'status', 'created', 'with invites off, no code is needed');
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'require_invite';

-- Failed attempts count towards the limit (they answer instead of raising, so the count commits).
UPDATE app.rate_limits SET max_count = 2 WHERE action = 'create_profile';
SELECT pg_temp.db11_as('505');
SELECT is(pg_temp.db11_profile('guess_one', p_invite => 'GuessCode0000001')->>'status', 'invite_invalid', 'first invite guess');
SELECT is(pg_temp.db11_profile('guess_one', p_invite => 'GuessCode0000002')->>'status', 'invite_invalid', 'second invite guess');
SELECT throws_ok(
  $$SELECT pg_temp.db11_profile('guess_one', p_invite => 'GuessCode0000003')$$,
  'PT429', 'too many', 'the third guess in the hour is refused'
);

-- accept_rules.
UPDATE app.app_config SET value = '2'::jsonb WHERE key = 'rules_version';
SELECT pg_temp.db11_as('503');
SELECT is((api.accept_rules(1))->>'status', 'rules_changed', 'accepting an old version is refused');
SELECT is((api.accept_rules(2))->>'status', 'accepted', 'accepting the current version works');
SELECT is(
  (SELECT rules_version FROM app.member_private WHERE member_id = '00000000-0000-4000-8000-000000000503'),
  2,
  'the new version is recorded'
);
SELECT pg_temp.db11_as('506');
SELECT throws_ok($$SELECT api.accept_rules(2)$$, 'PT403', 'profile required', 'a login without a profile is sent to make one');
UPDATE app.members SET status = 'banned' WHERE id = '00000000-0000-4000-8000-000000000503';
SELECT pg_temp.db11_as('503');
SELECT throws_ok($$SELECT api.accept_rules(2)$$, 'PT401', 'signed out', 'a banned member is signed out');

SELECT * FROM finish();
ROLLBACK;
