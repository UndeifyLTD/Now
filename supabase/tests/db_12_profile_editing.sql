-- DB-12 update_profile and get_settings: own profile only, the sign-up checks, the 30-day
-- username rule, read-only mode, and nothing staff-only in the answer. The race where another
-- member takes a name between the check and the update (the unique_violation path) can't be
-- run in one pgTAP transaction; the unique index on members.username is the guard.
BEGIN;
SELECT plan(44);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
-- Plenty of room for the calls below; the rate test sets its own limit.
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'update_profile';

INSERT INTO auth.users (id, aud, role, phone)
VALUES
  ('00000000-0000-4000-8000-000000001201', 'authenticated', 'authenticated', '2348000001201'),
  ('00000000-0000-4000-8000-000000001202', 'authenticated', 'authenticated', '2348000001202');
INSERT INTO auth.sessions (id, user_id, created_at)
VALUES
  ('00000000-0000-4000-8000-0000000012a1', '00000000-0000-4000-8000-000000001201', now()),
  ('00000000-0000-4000-8000-0000000012a2', '00000000-0000-4000-8000-000000001202', now());
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username)
VALUES ('00000000-0000-4000-8000-000000001201', 'db12_member'), ('00000000-0000-4000-8000-000000001202', 'db12_other');
INSERT INTO app.member_private (member_id, is_18_plus, rules_version, legal_hold)
VALUES ('00000000-0000-4000-8000-000000001201', true, 1, true), ('00000000-0000-4000-8000-000000001202', true, 1, false);

CREATE FUNCTION pg_temp.db12_as(p_user text)
RETURNS void
LANGUAGE sql
AS $$
  SELECT set_config(
    'request.jwt.claims',
    json_build_object(
      'sub', '00000000-0000-4000-8000-00000000' || p_user,
      'session_id', '00000000-0000-4000-8000-0000000012a' || right(p_user, 1),
      'role', 'authenticated'
    )::text,
    true
  );
$$;

-- A change to one field; every other argument left null.
CREATE FUNCTION pg_temp.db12_set(p_field text, p_value text)
RETURNS jsonb
LANGUAGE sql
AS $$
  SELECT api.update_profile(
    CASE WHEN p_field = 'username' THEN p_value END,
    CASE WHEN p_field = 'display_name' THEN p_value END,
    CASE WHEN p_field = 'bio' THEN p_value END,
    CASE WHEN p_field = 'home_city' THEN p_value END,
    NULL
  );
$$;

SELECT pg_temp.db12_as('1201');

-- get_settings.
SELECT is(
  api.get_settings() - 'interests',
  jsonb_build_object(
    'username', 'db12_member', 'display_name', NULL, 'bio', NULL, 'home_city', NULL, 'account_type', 'public',
    'time_zone', 'Africa/Lagos', 'username_next_change_on', NULL, 'strikes', 0,
    'posting_paused_until', NULL, 'rating_restricted_until', NULL,
    'notifications_off', '[]'::jsonb, 'has_recovery_email', false,
    'recovery_email_change_on', NULL, 'recovery_email_change_id', NULL
  ),
  'get_settings returns the member''s own profile and settings'
);
SELECT is(api.get_settings() -> 'interests', '[]'::jsonb, 'with no interests yet');
SELECT ok(NOT api.get_settings() ? 'legal_hold', 'a legal hold is never shown to the member');

-- Editing the profile.
CREATE TEMP TABLE db12_result AS
SELECT api.update_profile(NULL, ' Tolu ', E'Suya hunter.\nLekki.', 'Lagos', ARRAY['eat', 'drinks', 'eat']) AS result;
SELECT is((SELECT result ->> 'status' FROM db12_result), 'updated', 'a member edits their profile');
SELECT is(
  (SELECT result -> 'profile' ->> 'display_name' FROM db12_result), 'Tolu', 'the display name is trimmed'
);
SELECT is(
  (SELECT result -> 'profile' ->> 'bio' FROM db12_result), E'Suya hunter.\nLekki.', 'a bio may have line breaks'
);
SELECT is(
  (SELECT result -> 'profile' -> 'interests' FROM db12_result), '["drinks", "eat"]'::jsonb, 'interests are stored once each'
);
SELECT is(
  (SELECT row(username, display_name, home_city)::text FROM app.members WHERE id = '00000000-0000-4000-8000-000000001201'),
  '(db12_member,Tolu,Lagos)',
  'the username is left as it was'
);

SELECT is(pg_temp.db12_set('bio', 'New bio') -> 'profile' ->> 'display_name', 'Tolu', 'a field left null keeps its value');
SELECT is(
  pg_temp.db12_set('home_city', 'Lagos') -> 'profile' -> 'interests', '["drinks", "eat"]'::jsonb, 'interests left null keep their value'
);
-- A reserved word added after the name was set doesn't block resending it unchanged.
INSERT INTO app.reserved_usernames (term, match) VALUES (private.username_skeleton('Tolu'), 'exact');
SELECT is(pg_temp.db12_set('display_name', 'Tolu') ->> 'status', 'updated', 'an unchanged display name is not checked again');
DELETE FROM app.reserved_usernames WHERE term = private.username_skeleton('Tolu');
SELECT is(pg_temp.db12_set('display_name', '') -> 'profile' -> 'display_name', 'null'::jsonb, 'an empty value clears it');
SELECT is(
  api.update_profile(NULL, NULL, NULL, NULL, '{}'::text[]) -> 'profile' -> 'interests', '[]'::jsonb, 'an empty list clears the interests'
);
SELECT throws_ok(
  $$SELECT api.update_profile(NULL, NULL, NULL, NULL, ARRAY['nightlife'])$$, 'PT400', NULL, 'unknown interests are a bad request'
);
SELECT throws_ok(
  $$SELECT api.update_profile(NULL, NULL, NULL, NULL, ARRAY['eat', NULL])$$, 'PT400', NULL, 'an empty interest is a bad request'
);
SELECT throws_ok(
  $$SELECT api.update_profile(NULL, NULL, NULL, NULL, ARRAY['eat', 'eat', 'eat', 'eat', 'eat', 'eat', 'eat'])$$,
  'PT400', NULL, 'more than six interests is a bad request'
);

-- Text checks, as at sign-up.
SELECT is(pg_temp.db12_set('display_name', 'Adm1n') ->> 'status', 'display_name_not_allowed', 'a display name posing as staff is refused');
SELECT is(pg_temp.db12_set('display_name', E'Tolu ✔') ->> 'status', 'display_name_not_allowed', 'a display name with a check mark is refused');
SELECT is(
  pg_temp.db12_set('display_name', 'Tolu' || chr(8203)) ->> 'status', 'display_name_invalid', 'a display name with hidden characters is refused'
);
SELECT is(pg_temp.db12_set('bio', repeat('a', 161)) ->> 'status', 'bio_invalid', 'a bio over 160 characters is refused');
SELECT is(pg_temp.db12_set('home_city', repeat('a', 61)) ->> 'status', 'home_city_invalid', 'a home city over 60 characters is refused');
SELECT is(
  (SELECT bio FROM app.members WHERE id = '00000000-0000-4000-8000-000000001201'), 'New bio', 'a refused change changes nothing'
);

-- Usernames (FR-PROF-01, FR-PROF-02, FR-PROF-10).
SELECT is(pg_temp.db12_set('username', 'a') ->> 'status', 'username_invalid', 'a username of one character is refused');
SELECT is(pg_temp.db12_set('username', 'now.team') ->> 'status', 'username_not_allowed', 'a reserved username is refused');
SELECT is(pg_temp.db12_set('username', 'adrnin') ->> 'status', 'username_not_allowed', 'a look-alike of a reserved username is refused');
SELECT is(pg_temp.db12_set('username', 'DB12_Other') ->> 'status', 'username_taken', 'another member''s username is taken, whatever the case');
SELECT is(pg_temp.db12_set('username', 'db12_member') ->> 'status', 'updated', 'sending the same username is not a change');
SELECT is(
  (SELECT username_changed_at FROM app.members WHERE id = '00000000-0000-4000-8000-000000001201'), NULL,
  'so it doesn''t start the 30 days'
);

CREATE TEMP TABLE db12_renamed AS SELECT pg_temp.db12_set('username', ' Tolu.Eats ') AS result;
SELECT is((SELECT result ->> 'status' FROM db12_renamed), 'updated', 'a member changes their username');
SELECT is(
  (SELECT result -> 'profile' ->> 'username' FROM db12_renamed), 'tolu.eats', 'stored in lower case'
);
SELECT is(
  (SELECT (result -> 'profile' ->> 'username_next_change_on')::date FROM db12_renamed),
  private.lagos_date(now() + interval '30 days'),
  'the next change is allowed in 30 days, shown as a date'
);
SELECT is(
  pg_temp.db12_set('username', 'tolu.again'),
  jsonb_build_object('status', 'username_too_soon', 'username_next_change_on', private.lagos_date(now() + interval '30 days')),
  'a second change within 30 days is refused, with the date it is allowed'
);
SELECT is(
  pg_temp.db12_set('username', 'db12_other') ->> 'status', 'username_too_soon', 'the 30 days are checked before whether a name is free'
);
UPDATE app.members SET username_changed_at = now() - interval '31 days' WHERE id = '00000000-0000-4000-8000-000000001201';
SELECT is(pg_temp.db12_set('username', 'tolu.again') ->> 'status', 'updated', 'after 30 days it can change again');
-- Allowed from the start of the date shown (Lagos), not from the exact time 30 days on.
UPDATE app.members
SET username_changed_at = ((private.lagos_date() + 1)::timestamp AT TIME ZONE 'Africa/Lagos') - interval '1 second' - interval '30 days'
WHERE id = '00000000-0000-4000-8000-000000001201';
SELECT is(pg_temp.db12_set('username', 'tolu.today') ->> 'status', 'updated', 'the change is allowed all day on the date shown');
SELECT is(
  (SELECT username FROM app.members WHERE id = '00000000-0000-4000-8000-000000001202'), 'db12_other', 'another member''s profile is never touched'
);

-- Restrictions are the member's own to see, as dates.
UPDATE app.member_private SET strikes = 1, posting_paused_until = now() + interval '3 days'
WHERE member_id = '00000000-0000-4000-8000-000000001201';
SELECT is(
  (api.get_settings() ->> 'posting_paused_until')::date, private.lagos_date(now() + interval '3 days'),
  'a posting pause is shown as a date'
);

-- Read-only mode and members who can't act.
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'read_only';
SELECT is(pg_temp.db12_set('bio', 'Read only') ->> 'status', 'read_only', 'no edits while the app is read-only');
SELECT is(api.get_settings() ->> 'username', 'tolu.today', 'settings can still be read');
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';

UPDATE app.members SET status = 'banned' WHERE id = '00000000-0000-4000-8000-000000001202';
SELECT pg_temp.db12_as('1202');
SELECT throws_ok($$SELECT api.get_settings()$$, 'PT401', 'signed out', 'a banned member can''t read settings');
SELECT throws_ok($$SELECT pg_temp.db12_set('bio', 'x')$$, 'PT401', 'signed out', 'or edit a profile');

-- Rate limit: refused edits count too.
SELECT pg_temp.db12_as('1201');
DELETE FROM app.rate_buckets WHERE action = 'update_profile';
UPDATE app.rate_limits SET max_count = 2 WHERE action = 'update_profile';
SELECT is(pg_temp.db12_set('username', 'a') ->> 'status', 'username_invalid', 'a refused edit');
SELECT is(pg_temp.db12_set('bio', 'Again') ->> 'status', 'updated', 'then an accepted one');
SELECT throws_ok($$SELECT pg_temp.db12_set('bio', 'Third')$$, 'PT429', 'too many', 'the refused edit counted, so the third is rate-limited');

SELECT * FROM finish();
ROLLBACK;
