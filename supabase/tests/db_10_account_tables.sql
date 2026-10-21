-- DB-10 account tables: shapes, rules and closed to the API roles.
BEGIN;
SELECT plan(30);

INSERT INTO auth.users (id, aud, role)
VALUES
  ('00000000-0000-4000-8000-000000000101', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-000000000102', 'authenticated', 'authenticated');

-- members
SELECT lives_ok(
  $$INSERT INTO app.members (id, username, display_name) VALUES ('00000000-0000-4000-8000-000000000101', 'ada.eze_1', 'Ada')$$,
  'a member with a valid username is created'
);
SELECT is(
  (SELECT ROW(status, is_private, is_team, cohort)::text FROM app.members WHERE id = '00000000-0000-4000-8000-000000000101'),
  '(active,f,f,member)',
  'a new member is active, public, not team, in the ordinary cohort'
);
SELECT throws_ok(
  $$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000199', 'nologin')$$,
  '23503', NULL, 'a member needs a Supabase login'
);
SELECT throws_ok(
  $$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', 'ada.eze_1')$$,
  '23505', NULL, 'usernames are unique'
);
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', 'Ada')$$, '23514', NULL, 'upper case is refused (stored in lower case)');
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', '.ada')$$, '23514', NULL, 'a leading dot is refused');
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', 'ada.')$$, '23514', NULL, 'a trailing dot is refused');
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', 'ad..a')$$, '23514', NULL, 'a double dot is refused');
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', 'ada-eze')$$, '23514', NULL, 'a hyphen is refused');
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', 'a')$$, '23514', NULL, 'one character is too short');
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', repeat('a', 31))$$, '23514', NULL, '31 characters is too long');
SELECT throws_ok(
  $$INSERT INTO app.members (id, username, bio) VALUES ('00000000-0000-4000-8000-000000000102', 'bio_test', repeat('x', 161))$$,
  '23514', NULL, 'a bio over 160 characters is refused'
);
SELECT throws_ok(
  $$UPDATE app.members SET status = 'suspended' WHERE id = '00000000-0000-4000-8000-000000000101'$$,
  '23514', NULL, 'only active, pending_deletion and banned are statuses'
);
SELECT throws_ok(
  $$UPDATE app.members SET cohort = 'vip' WHERE id = '00000000-0000-4000-8000-000000000101'$$,
  '23514', NULL, 'only member, founding_poster and team are cohorts'
);
SELECT throws_ok(
  $$DELETE FROM auth.users WHERE id = '00000000-0000-4000-8000-000000000101'$$,
  '23503', NULL, 'a login with a member can''t be deleted outside NOW''s purge'
);

-- member_private
SELECT lives_ok(
  $$INSERT INTO app.member_private (member_id, is_18_plus, rules_version) VALUES ('00000000-0000-4000-8000-000000000101', true, 1)$$,
  'private details are created for the member'
);
SELECT is(
  (SELECT ROW(time_zone, strikes, legal_hold, interests)::text FROM app.member_private WHERE member_id = '00000000-0000-4000-8000-000000000101'),
  '(Africa/Lagos,0,f,{})',
  'defaults: Lagos time, no strikes, no legal hold, no interests'
);
INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', 'tolu_b');
SELECT throws_ok(
  $$INSERT INTO app.member_private (member_id, is_18_plus, rules_version) VALUES ('00000000-0000-4000-8000-000000000102', false, 1)$$,
  '23514', NULL, 'an under-18 row can''t exist'
);
SELECT throws_ok(
  $$INSERT INTO app.member_private (member_id, is_18_plus, rules_version) VALUES ('00000000-0000-4000-8000-000000000102', true, 0)$$,
  '23514', NULL, 'a rules version starts at 1'
);

-- invites
SELECT lives_ok(
  $$INSERT INTO app.invites (code, inviter_id, expires_at) VALUES ('INVITE_db10_A', '00000000-0000-4000-8000-000000000101', now() + interval '7 days')$$,
  'an invite is created'
);
SELECT throws_ok(
  $$INSERT INTO app.invites (code, expires_at) VALUES ('bad code!', now())$$,
  '23514', NULL, 'an invite code is letters, numbers, _ or -'
);
SELECT throws_ok(
  $$UPDATE app.invites SET used_by = '00000000-0000-4000-8000-000000000102' WHERE code = 'INVITE_db10_A'$$,
  '23514', NULL, 'a used invite records when it was used'
);
SELECT lives_ok(
  $$UPDATE app.invites SET used_by = '00000000-0000-4000-8000-000000000102', used_at = now() WHERE code = 'INVITE_db10_A'$$,
  'an invite is used'
);
SELECT throws_ok(
  $$INSERT INTO app.invites (code, expires_at, used_by, used_at) VALUES ('INVITE_db10_B', now(), '00000000-0000-4000-8000-000000000102', now())$$,
  '23505', NULL, 'a member joins with one invite only'
);

-- age_refusals and beta_testers hold keyed hashes, never raw numbers.
SELECT lives_ok(
  $$INSERT INTO app.age_refusals VALUES (repeat('ab', 32), now() + interval '30 days')$$,
  'a refusal is stored as a keyed hash'
);
SELECT throws_ok(
  $$INSERT INTO app.age_refusals VALUES ('+2348012345678', now())$$,
  '23514', NULL, 'a raw number can''t be stored as a refusal'
);
SELECT throws_ok(
  $$INSERT INTO app.beta_testers (phone_hmac) VALUES ('+2348012345678')$$,
  '23514', NULL, 'a raw number can''t be stored on the tester list'
);

-- Config and access.
SELECT is((SELECT value FROM app.app_config WHERE key = 'rules_version'), '1'::jsonb, 'the current rules version is 1');
SELECT ok(
  (SELECT bool_and(relrowsecurity) FROM pg_class WHERE oid IN (
    'app.members'::regclass, 'app.member_private'::regclass, 'app.invites'::regclass,
    'app.age_refusals'::regclass, 'app.beta_testers'::regclass)),
  'every account table has row-level security on'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['app.members', 'app.member_private', 'app.invites', 'app.age_refusals', 'app.beta_testers']) AS t(name)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_table_privilege(r.role_name, t.name, 'SELECT,INSERT,UPDATE,DELETE')
  ),
  'API roles have no rights on the account tables'
);

SELECT * FROM finish();
ROLLBACK;
