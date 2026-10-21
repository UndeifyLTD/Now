-- DB-10 account tables: shapes, rules and closed to the API roles.
BEGIN;
SELECT plan(50);

INSERT INTO auth.users (id, aud, role)
VALUES
  ('00000000-0000-4000-8000-000000000101', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-000000000102', 'authenticated', 'authenticated');

-- members: usernames
SELECT lives_ok(
  $$INSERT INTO app.members (id, username, display_name) VALUES ('00000000-0000-4000-8000-000000000101', 'ada.eze_1', 'Ada Ézé')$$,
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
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', 'adé')$$, '23514', NULL, 'an accented letter is refused (plain ASCII only)');
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', 'аda')$$, '23514', NULL, 'a Cyrillic look-alike is refused');
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', E'ada\n')$$, '23514', NULL, 'a trailing newline is refused');
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', 'a')$$, '23514', NULL, 'one character is too short');
SELECT throws_ok($$INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000102', repeat('a', 31))$$, '23514', NULL, '31 characters is too long');

-- members: text others see
SELECT throws_ok(
  $$INSERT INTO app.members (id, username, display_name) VALUES ('00000000-0000-4000-8000-000000000102', 'tolu_b', E'NOW team ‮')$$,
  '23514', NULL, 'a direction override in a display name is refused'
);
SELECT throws_ok(
  $$INSERT INTO app.members (id, username, display_name) VALUES ('00000000-0000-4000-8000-000000000102', 'tolu_b', E'To​lu')$$,
  '23514', NULL, 'a zero-width character in a display name is refused'
);
SELECT throws_ok(
  $$INSERT INTO app.members (id, username, display_name) VALUES ('00000000-0000-4000-8000-000000000102', 'tolu_b', E'Tolu\nNOW team')$$,
  '23514', NULL, 'a line break in a display name is refused'
);
SELECT throws_ok(
  $$INSERT INTO app.members (id, username, display_name) VALUES ('00000000-0000-4000-8000-000000000102', 'tolu_b', '   ')$$,
  '23514', NULL, 'a display name of spaces is refused'
);
SELECT throws_ok(
  $$INSERT INTO app.members (id, username, display_name) VALUES ('00000000-0000-4000-8000-000000000102', 'tolu_b', E'Tolú')$$,
  '23514', NULL, 'a display name not in NFC form is refused'
);
SELECT throws_ok(
  $$INSERT INTO app.members (id, username, bio) VALUES ('00000000-0000-4000-8000-000000000102', 'tolu_b', repeat('x', 161))$$,
  '23514', NULL, 'a bio over 160 characters is refused'
);
SELECT lives_ok(
  $$INSERT INTO app.members (id, username, display_name, bio, home_city)
    VALUES ('00000000-0000-4000-8000-000000000102', repeat('t', 30), 'Tolu', E'Lagos food.\nWorth it or not.', 'Lagos')$$,
  'a 30-character username and a bio with a line break are accepted'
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
  $$UPDATE app.members SET is_team = true WHERE id = '00000000-0000-4000-8000-000000000101'$$,
  '23514', NULL, 'the team badge without the team cohort is refused'
);
SELECT lives_ok(
  $$UPDATE app.members SET is_team = true, cohort = 'team' WHERE id = '00000000-0000-4000-8000-000000000101'$$,
  'the team badge with the team cohort is accepted'
);
UPDATE app.members SET is_team = false, cohort = 'member' WHERE id = '00000000-0000-4000-8000-000000000101';
SELECT throws_ok(
  $$DELETE FROM auth.users WHERE id = '00000000-0000-4000-8000-000000000101'$$,
  '23503', NULL, 'a login with a member can''t be deleted outside NOW''s purge'
);

-- member_private
SELECT lives_ok(
  $$INSERT INTO app.member_private (member_id, is_18_plus, rules_version, interests)
    VALUES ('00000000-0000-4000-8000-000000000101', true, 1, ARRAY['eat', 'free_or_cheap'])$$,
  'private details are created for the member'
);
SELECT is(
  (SELECT ROW(time_zone, strikes, legal_hold)::text FROM app.member_private WHERE member_id = '00000000-0000-4000-8000-000000000101'),
  '(Africa/Lagos,0,f)',
  'defaults: Lagos time, no strikes, no legal hold'
);
SELECT throws_ok(
  $$INSERT INTO app.member_private (member_id, is_18_plus, rules_version) VALUES ('00000000-0000-4000-8000-000000000102', false, 1)$$,
  '23514', NULL, 'an under-18 row can''t exist'
);
SELECT throws_ok(
  $$INSERT INTO app.member_private (member_id, is_18_plus, rules_version) VALUES ('00000000-0000-4000-8000-000000000102', true, 0)$$,
  '23514', NULL, 'a rules version starts at 1'
);
SELECT throws_ok(
  $$INSERT INTO app.member_private (member_id, is_18_plus, rules_version) VALUES ('00000000-0000-4000-8000-000000000102', true, 2147483647)$$,
  '23514', NULL, 'a rules version that doesn''t exist yet is refused'
);
SELECT throws_ok(
  $$UPDATE app.member_private SET rules_version = 2 WHERE member_id = '00000000-0000-4000-8000-000000000101'$$,
  '23514', NULL, 'an accepted version can''t be moved past the current one'
);
SELECT throws_ok(
  $$UPDATE app.member_private SET interests = ARRAY['eat', 'nightlife'] WHERE member_id = '00000000-0000-4000-8000-000000000101'$$,
  '23514', NULL, 'only FR-PROF-09''s six interests are accepted'
);
SELECT throws_ok(
  $$UPDATE app.member_private SET time_zone = 'Lagos time' WHERE member_id = '00000000-0000-4000-8000-000000000101'$$,
  '23514', NULL, 'a time zone must look like Area/City'
);

-- invites
SELECT lives_ok(
  $$INSERT INTO app.invites (code, inviter_id, expires_at) VALUES ('Inv1te0Code0db10A', '00000000-0000-4000-8000-000000000101', now() + interval '7 days')$$,
  'an invite is created'
);
SELECT ok(
  (SELECT id IS NOT NULL FROM app.invites WHERE code = 'Inv1te0Code0db10A'),
  'each invite has an ID for the revocation log'
);
SELECT throws_ok(
  $$INSERT INTO app.invites (code, expires_at) VALUES ('short8ch', now() + interval '1 day')$$,
  '23514', NULL, 'an invite code under 12 characters is refused'
);
SELECT throws_ok(
  $$INSERT INTO app.invites (code, expires_at) VALUES ('INVITE_db10_with_underscore', now() + interval '1 day')$$,
  '23514', NULL, 'an invite code is letters and numbers only'
);
SELECT throws_ok(
  $$INSERT INTO app.invites (code, expires_at) VALUES ('Inv1te0Code0db10B', now() - interval '1 day')$$,
  '23514', NULL, 'an invite can''t expire before it is made'
);
SELECT throws_ok(
  $$UPDATE app.invites SET used_by = '00000000-0000-4000-8000-000000000102' WHERE code = 'Inv1te0Code0db10A'$$,
  '23514', NULL, 'a used invite records when it was used'
);
SELECT lives_ok(
  $$UPDATE app.invites SET used_by = '00000000-0000-4000-8000-000000000102', used_at = now() WHERE code = 'Inv1te0Code0db10A'$$,
  'an invite is used'
);
SELECT throws_ok(
  $$INSERT INTO app.invites (code, expires_at, used_by, used_at) VALUES ('Inv1te0Code0db10C', now() + interval '1 day', '00000000-0000-4000-8000-000000000102', now())$$,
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
SELECT is(
  (SELECT count(*) FROM pg_policies WHERE schemaname = 'app'
     AND tablename IN ('members', 'member_private', 'invites', 'age_refusals', 'beta_testers')
     AND policyname LIKE '%\_no\_direct\_api\_access' AND qual = 'false'),
  5::bigint,
  'every account table has its deny-all policy'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['app.members', 'app.member_private', 'app.invites', 'app.age_refusals', 'app.beta_testers']) AS t(name)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_table_privilege(r.role_name, t.name, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  ),
  'API roles have no rights at all on the account tables'
);
SELECT ok(
  NOT has_function_privilege('anon', 'private.is_clean_text(text, boolean)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'private.is_clean_text(text, boolean)', 'EXECUTE'),
  'the text check isn''t callable by API roles'
);

SELECT * FROM finish();
ROLLBACK;
