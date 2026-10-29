-- DB-64 team accounts (FR-TEAM-01, FR-TEAM-03, FR-PROF-11): only a founder marks a team account
-- or founding poster, with a reason, logged; the badge follows the cohort; the member's earlier
-- analytics events are re-stamped so the beta measures leave them out.
BEGIN;
SELECT plan(16);

CREATE FUNCTION pg_temp.id(p_label text) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT md5('db64:' || p_label)::uuid
$$;
CREATE FUNCTION pg_temp.as_login(p_label text) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object(
    'sub', pg_temp.id(p_label), 'session_id', pg_temp.id(p_label || '_session'), 'role', 'authenticated'
  )::text, true);
$$;

INSERT INTO auth.users (id, aud, role)
SELECT pg_temp.id(label), 'authenticated', 'authenticated'
FROM unnest(ARRAY['founder', 'mod', 'seed', 'friend', 'other']) AS label;
INSERT INTO app.members (id, username)
SELECT pg_temp.id(label), 'db64_' || label FROM unnest(ARRAY['seed', 'friend', 'other']) AS label;
INSERT INTO auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
SELECT pg_temp.id(label || '_factor'), pg_temp.id(label), 'app', 'totp', 'verified', now(), now()
FROM unnest(ARRAY['founder', 'mod']) AS label;
SELECT private.add_staff(pg_temp.id('founder'), 'founder', 'founder');
SELECT private.add_staff(pg_temp.id('mod'), 'moderator', 'moderator');
INSERT INTO auth.sessions (id, user_id, created_at, aal, factor_id)
SELECT pg_temp.id(label || '_session'), pg_temp.id(label), now(),
       CASE WHEN label = 'seed' THEN 'aal1' ELSE 'aal2' END::auth.aal_level,
       CASE WHEN label = 'seed' THEN NULL ELSE pg_temp.id(label || '_factor') END
FROM unnest(ARRAY['founder', 'mod', 'seed']) AS label;
INSERT INTO auth.mfa_amr_claims (id, session_id, created_at, updated_at, authentication_method)
SELECT gen_random_uuid(), pg_temp.id(label || '_session'), now(), now(), 'totp'
FROM unnest(ARRAY['founder', 'mod']) AS label;

-- Events the seed account and another member made before any marking.
INSERT INTO analytics.events (name, analytics_id, cohort, on_date)
SELECT 'app_open', private.analytics_id(pg_temp.id(label)), 'member', current_date
FROM unnest(ARRAY['seed', 'seed', 'other']) AS label;

-- Who may mark.
SELECT pg_temp.as_login('seed');
SELECT throws_ok($$SELECT admin_api.mark_cohort(md5('db64:seed')::uuid, 'team', 'me')$$,
  'PT403', 'staff only', 'a member can''t give themselves the badge');
SELECT pg_temp.as_login('mod');
SELECT throws_ok($$SELECT admin_api.mark_cohort(md5('db64:seed')::uuid, 'team', 'seeding')$$,
  'PT403', 'staff only', 'a moderator can''t hand out the badge');

-- Bad input.
SELECT pg_temp.as_login('founder');
SELECT throws_ok($$SELECT admin_api.mark_cohort(md5('db64:seed')::uuid, 'staff', 'seeding')$$,
  'PT400', 'bad request', 'only team, founding_poster or member');
SELECT throws_ok($$SELECT admin_api.mark_cohort(md5('db64:seed')::uuid, 'team', NULL)$$,
  'PT400', 'bad request', 'a reason is required');
SELECT throws_ok($$SELECT admin_api.mark_cohort(NULL, 'team', 'seeding')$$,
  'PT400', 'bad request', 'a member is required');
SELECT throws_ok($$SELECT admin_api.mark_cohort(md5('db64:founder')::uuid, 'team', 'seeding')$$,
  'PT404', 'not found', 'a login with no member account is not found');
SELECT is((SELECT count(*) FROM app.audit_log WHERE action = 'cohort_marked'), 0::bigint,
  'refused calls leave no audit row');

-- A founder marks the team account.
SELECT is(admin_api.mark_cohort(pg_temp.id('seed'), 'team', 'NOW team seeding account'),
  '{"cohort": "team", "is_team": true, "events": 2}'::jsonb, 'a founder marks a team account');
SELECT results_eq(
  $$SELECT cohort, is_team FROM app.members WHERE id = md5('db64:seed')::uuid$$,
  $$VALUES ('team'::text, true)$$,
  'the account carries the team cohort and the badge'
);
SELECT results_eq(
  $$SELECT staff_id, target_ids, reason FROM app.audit_log WHERE action = 'cohort_marked'$$,
  $$VALUES (md5('db64:founder')::uuid, ARRAY[md5('db64:seed')::uuid], 'NOW team seeding account'::text)$$,
  'the marking is logged with the founder, the account and the reason'
);
SELECT results_eq(
  $$SELECT cohort, count(*) FROM analytics.events WHERE name = 'app_open' GROUP BY cohort ORDER BY cohort$$,
  $$VALUES ('member'::text, 1::bigint), ('team', 2)$$,
  'its earlier events are re-stamped; another member''s are not'
);

-- A founding poster has no badge; unmarking takes everything back.
SELECT is(admin_api.mark_cohort(pg_temp.id('friend'), 'founding_poster', 'founding poster')->>'is_team', 'false',
  'a founding poster gets no badge');
SELECT is((SELECT cohort FROM app.members WHERE id = pg_temp.id('friend')), 'founding_poster', 'and is in the founding_poster cohort');
SELECT is(admin_api.mark_cohort(pg_temp.id('seed'), 'member', 'seeding over'),
  '{"cohort": "member", "is_team": false, "events": 2}'::jsonb, 'a founder takes the badge away');
SELECT is((SELECT count(*) FROM analytics.events WHERE cohort = 'team'), 0::bigint,
  'and its events count as a member''s again');
SELECT set_config('request.jwt.claims', '', true);

SELECT ok(
  has_function_privilege('authenticated', 'admin_api.mark_cohort(uuid, text, text)', 'EXECUTE')
    AND NOT has_function_privilege('anon', 'admin_api.mark_cohort(uuid, text, text)', 'EXECUTE')
    AND NOT has_function_privilege('service_role', 'admin_api.mark_cohort(uuid, text, text)', 'EXECUTE'),
  'signed-in logins reach it (the staff check decides); guests and the service key don''t'
);

SELECT * FROM finish();
ROLLBACK;
