-- DB-15 daily clean-up: abandoned sign-ups go after 7 days but never a profile, a staff login or a
-- recent one (FR-AUTH-07, AD-18); unused invites past expiry go, used ones stay (FR-TEAM-04); age
-- refusals after their 30 days (RV3-18); ended rate windows; never-posted photos to deletion.
BEGIN;
SELECT plan(19);

-- 1501 abandoned sign-up (8 days, phone, no profile); 1502 a member; 1503 a staff-style login
-- (no phone); 1504 a sign-up from yesterday; 1505 to 1508 below.
INSERT INTO auth.users (id, aud, role, phone, email, created_at)
VALUES
  ('00000000-0000-4000-8000-000000001501', 'authenticated', 'authenticated', '2348000001501', NULL, now() - interval '8 days'),
  ('00000000-0000-4000-8000-000000001502', 'authenticated', 'authenticated', '2348000001502', NULL, now() - interval '8 days'),
  ('00000000-0000-4000-8000-000000001503', 'authenticated', 'authenticated', NULL, 'staff-db15@example.invalid', now() - interval '8 days'),
  ('00000000-0000-4000-8000-000000001504', 'authenticated', 'authenticated', '2348000001504', NULL, now() - interval '1 day'),
  ('00000000-0000-4000-8000-000000001505', 'authenticated', 'authenticated', '2348000001505', NULL, now() - interval '30 days'),
  ('00000000-0000-4000-8000-000000001506', 'authenticated', 'authenticated', '', 'empty-phone-db15@example.invalid', now() - interval '30 days'),
  ('00000000-0000-4000-8000-000000001507', 'authenticated', 'authenticated', '2348000001507', NULL, now() - interval '30 days'),
  ('00000000-0000-4000-8000-000000001508', 'authenticated', 'authenticated', '2348000001508', NULL, now() - interval '30 days');
-- 1505 is old but signed in two days ago (back to finish signing up); 1506 has an empty phone.
UPDATE auth.users SET last_sign_in_at = now() - interval '2 days' WHERE id = '00000000-0000-4000-8000-000000001505';
INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000001502', 'db15_member');
-- 1507 is a staff login that has somehow gained a phone and lost its authenticator, so only the
-- staff check keeps it (NOW-SF-112). 1508 is not staff but has an authenticator, so only the
-- authenticator check keeps it.
INSERT INTO app.staff (login_id, role, totp_factor_id)
VALUES ('00000000-0000-4000-8000-000000001507', 'moderator', '00000000-0000-4000-8000-0000000015e7');
INSERT INTO auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at)
VALUES ('00000000-0000-4000-8000-0000000015e8', '00000000-0000-4000-8000-000000001508', 'app', 'totp', 'verified', now(), now());

-- Invites: unused and expired; used and expired; unused and live; revoked, unused and expired.
INSERT INTO app.invites (id, code, inviter_id, created_at, expires_at, revoked, used_by, used_at)
VALUES
  ('00000000-0000-4000-8000-0000000015b1', 'Db15Invite0001', '00000000-0000-4000-8000-000000001502', now() - interval '20 days', now() - interval '2 days', false, NULL, NULL),
  ('00000000-0000-4000-8000-0000000015b2', 'Db15Invite0002', '00000000-0000-4000-8000-000000001502', now() - interval '20 days', now() - interval '2 days', false, '00000000-0000-4000-8000-000000001502', now() - interval '15 days'),
  ('00000000-0000-4000-8000-0000000015b3', 'Db15Invite0003', '00000000-0000-4000-8000-000000001502', now() - interval '1 day', now() + interval '13 days', false, NULL, NULL),
  ('00000000-0000-4000-8000-0000000015b4', 'Db15Invite0004', '00000000-0000-4000-8000-000000001502', now() - interval '20 days', now() - interval '2 days', true, NULL, NULL);

INSERT INTO app.age_refusals (identity_hmac, refused_until)
VALUES (repeat('a', 64), now() - interval '1 hour'), (repeat('b', 64), now() + interval '20 days');

INSERT INTO app.rate_buckets (key, action, window_start, count)
VALUES ('00000000-0000-4000-8000-000000001502', 'create_post', now() - interval '2 days', 3),
       ('00000000-0000-4000-8000-000000001502', 'update_profile', now(), 1)
ON CONFLICT DO NOTHING;

INSERT INTO app.photos (id, owner_id, status, created_at)
VALUES ('00000000-0000-4000-8000-0000000015f1', '00000000-0000-4000-8000-000000001502', 'ticketed', now() - interval '25 hours'),
       ('00000000-0000-4000-8000-0000000015f2', '00000000-0000-4000-8000-000000001502', 'ticketed', now());

SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_function_privilege(r.role_name, 'private.cleanup()', 'EXECUTE')
  ),
  'API roles can''t run the clean-up'
);

CREATE TEMP TABLE db15_result AS SELECT private.cleanup() AS r;
SELECT ok((SELECT (r ->> 'logins_without_profile')::int >= 1 FROM db15_result), 'the clean-up reports what it removed');
SELECT is((SELECT r -> 'failed' FROM db15_result), '[]'::jsonb, 'and that no step failed');

-- Logins.
SELECT ok(NOT EXISTS (SELECT 1 FROM auth.users WHERE id = '00000000-0000-4000-8000-000000001501'), 'a sign-up abandoned 8 days ago is removed');
SELECT ok(EXISTS (SELECT 1 FROM auth.users WHERE id = '00000000-0000-4000-8000-000000001502'), 'a member''s login stays');
SELECT ok(EXISTS (SELECT 1 FROM auth.users WHERE id = '00000000-0000-4000-8000-000000001503'), 'a staff login, which has no phone, stays');
SELECT ok(EXISTS (SELECT 1 FROM auth.users WHERE id = '00000000-0000-4000-8000-000000001504'), 'a sign-up from yesterday stays');
SELECT ok(
  EXISTS (SELECT 1 FROM auth.users WHERE id = '00000000-0000-4000-8000-000000001505'),
  'an old login signed in to this week stays (it may be finishing its profile)'
);
SELECT ok(EXISTS (SELECT 1 FROM auth.users WHERE id = '00000000-0000-4000-8000-000000001506'), 'a login with an empty phone is not taken for a sign-up');
SELECT ok(
  EXISTS (SELECT 1 FROM auth.users WHERE id = '00000000-0000-4000-8000-000000001507')
    AND EXISTS (SELECT 1 FROM app.staff WHERE login_id = '00000000-0000-4000-8000-000000001507'),
  'a staff login stays even with a phone and no authenticator (NOW-SF-112)'
);
SELECT ok(EXISTS (SELECT 1 FROM auth.users WHERE id = '00000000-0000-4000-8000-000000001508'), 'a login with an authenticator is not taken for a sign-up');

-- Invites.
SELECT is(
  (SELECT array_agg(right(id::text, 2) ORDER BY id) FROM app.invites WHERE id::text LIKE '00000000-0000-4000-8000-0000000015b%'),
  ARRAY['b2', 'b3'],
  'unused invites past expiry go, revoked or not; a used one and a live one stay'
);

-- Age refusals.
SELECT ok(NOT EXISTS (SELECT 1 FROM app.age_refusals WHERE identity_hmac = repeat('a', 64)), 'an age refusal past its 30 days goes');
SELECT ok(EXISTS (SELECT 1 FROM app.age_refusals WHERE identity_hmac = repeat('b', 64)), 'one still running stays');

-- Rate windows.
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.rate_buckets WHERE action = 'create_post' AND key = '00000000-0000-4000-8000-000000001502'),
  'an ended rate window goes'
);
SELECT ok(
  EXISTS (SELECT 1 FROM app.rate_buckets WHERE action = 'update_profile' AND key = '00000000-0000-4000-8000-000000001502'),
  'the current one stays'
);

-- Photos never posted.
SELECT is((SELECT status FROM app.photos WHERE id = '00000000-0000-4000-8000-0000000015f1'), 'deleting', 'a photo waiting a day goes to the deletion queue');
SELECT is((SELECT status FROM app.photos WHERE id = '00000000-0000-4000-8000-0000000015f2'), 'ticketed', 'a fresh one waits');

SELECT is((SELECT schedule FROM cron.job WHERE jobname = 'cleanup'), '20 2 * * *', 'the clean-up runs daily on Supabase Cron');

SELECT * FROM finish();
ROLLBACK;
