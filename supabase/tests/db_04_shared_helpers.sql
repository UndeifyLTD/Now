-- DB-04 shared helpers: standard errors, session check, rate limits, Lagos date, cursors.
BEGIN;
SELECT plan(38);

-- Standard errors map to HTTP statuses through PostgREST's PTxyz codes.
SELECT throws_ok($$SELECT private.signed_out()$$, 'PT401', 'signed out', 'signed_out is PT401');
SELECT throws_ok($$SELECT private.not_found()$$, 'PT404', 'not found', 'not_found is PT404');
SELECT throws_ok($$SELECT private.too_many()$$, 'PT429', 'too many', 'too_many is PT429');
SELECT throws_ok($$SELECT private.bad_request()$$, 'PT400', 'bad request', 'bad_request is PT400');

-- Session check.
INSERT INTO auth.users (id, aud, role)
VALUES
  ('00000000-0000-4000-8000-000000000041', 'authenticated', 'authenticated'),
  ('00000000-0000-4000-8000-000000000042', 'authenticated', 'authenticated');
INSERT INTO auth.sessions (id, user_id, not_after)
VALUES
  ('00000000-0000-4000-8000-0000000004a1', '00000000-0000-4000-8000-000000000041', NULL),
  ('00000000-0000-4000-8000-0000000004a2', '00000000-0000-4000-8000-000000000041', now() - interval '1 minute'),
  ('00000000-0000-4000-8000-0000000004b1', '00000000-0000-4000-8000-000000000042', NULL);

CREATE FUNCTION pg_temp.db04_claims(p_sub text, p_session text)
RETURNS void
LANGUAGE sql
AS $$
  SELECT set_config(
    'request.jwt.claims',
    json_build_object('sub', p_sub, 'session_id', p_session, 'role', 'authenticated')::text,
    true
  );
$$;

SELECT set_config('request.jwt.claims', '', true);
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'no token: signed out');

SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'guest key: signed out');

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000041', '00000000-0000-4000-8000-0000000004a1');
SELECT is(
  private.require_session(),
  '00000000-0000-4000-8000-000000000041'::uuid,
  'a live session returns the caller'
);

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000041', '00000000-0000-4000-8000-0000000004a2');
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'an ended session is refused');

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000041', '00000000-0000-4000-8000-0000000004b1');
SELECT throws_ok(
  $$SELECT private.require_session()$$,
  'PT401',
  'signed out',
  'another member''s session is refused'
);

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000041', 'not-a-uuid');
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'a malformed session id is refused');

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000041', '00000000-0000-4000-8000-0000000004a1');
DELETE FROM auth.sessions WHERE id = '00000000-0000-4000-8000-0000000004a1';
SELECT throws_ok(
  $$SELECT private.require_session()$$,
  'PT401',
  'signed out',
  'a deleted session (sign-out, ban) is refused while the token is still valid'
);
SELECT set_config('request.jwt.claims', '', true);

-- Rate limits.
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('db04_test', 2, 3600);

SELECT lives_ok(
  $$SELECT private.check_rate('00000000-0000-4000-8000-000000000041', 'db04_test')$$,
  'first use is allowed'
);
SELECT lives_ok(
  $$SELECT private.check_rate('00000000-0000-4000-8000-000000000041', 'db04_test')$$,
  'second use is allowed'
);
SELECT throws_ok(
  $$SELECT private.check_rate('00000000-0000-4000-8000-000000000041', 'db04_test')$$,
  'PT429',
  'too many',
  'third use in the window is refused'
);
SELECT throws_ok(
  $$SELECT private.check_rate('00000000-0000-4000-8000-000000000041', 'db04_test')$$,
  'PT429',
  'too many',
  'it stays refused for the rest of the window'
);
SELECT is(
  (SELECT count FROM app.rate_buckets WHERE action = 'db04_test' AND key = '00000000-0000-4000-8000-000000000041'),
  2,
  'refused calls are not counted'
);
SELECT lives_ok(
  $$SELECT private.check_rate('00000000-0000-4000-8000-000000000042', 'db04_test')$$,
  'another key has its own count'
);
SELECT lives_ok(
  $$SELECT private.check_rate(repeat('ab', 32), 'db04_test')$$,
  'a keyed hash is accepted as a key'
);
SELECT throws_ok(
  $$SELECT private.check_rate('00000000-0000-4000-8000-000000000041', 'db04_unknown')$$,
  'P0001',
  'check_rate: no limit is set for action db04_unknown',
  'an action with no limit fails closed'
);
SELECT throws_ok(
  $$SELECT private.check_rate('+2348012345678', 'db04_test')$$,
  'P0001',
  'check_rate: the key must be a member ID or a keyed hash',
  'a raw phone number is refused as a key'
);
SELECT throws_ok(
  $$SELECT private.check_rate(NULL, 'db04_test')$$,
  'P0001',
  'check_rate: the key must be a member ID or a keyed hash',
  'a missing key is refused'
);
SELECT lives_ok(
  $$SELECT private.check_rate('00000000-0000-4000-8000-00000000004A', 'db04_test')$$,
  'an upper-case member ID is accepted'
);
SELECT is(
  (SELECT count FROM app.rate_buckets WHERE action = 'db04_test' AND key = '00000000-0000-4000-8000-00000000004a'),
  1,
  'keys are stored in lower case, so case changes share one count'
);

INSERT INTO app.rate_buckets (key, action, window_start, count)
VALUES (repeat('cd', 32), 'db04_test', now() - interval '2 hours', 1);
SELECT ok(private.purge_rate_buckets() >= 1, 'purge removes ended windows');
SELECT is(
  (SELECT count(*) FROM app.rate_buckets WHERE action = 'db04_test' AND key = repeat('cd', 32)),
  0::bigint,
  'the ended window is gone'
);
SELECT ok(
  EXISTS (SELECT 1 FROM app.rate_buckets WHERE action = 'db04_test' AND key = '00000000-0000-4000-8000-000000000041'),
  'current windows are kept'
);

-- Lagos date: UTC+1.
SELECT is(private.lagos_date('2026-10-21 22:59:59+00'), '2026-10-21'::date, '22:59 UTC is still the same Lagos day');
SELECT is(private.lagos_date('2026-10-21 23:00:00+00'), '2026-10-22'::date, '23:00 UTC is the next Lagos day');

-- Cursors.
SELECT ok(
  EXISTS (SELECT 1 FROM vault.secrets WHERE starts_with(name, 'cursor_key:')),
  'the migration created a cursor key in Vault'
);
SELECT is(
  private.decode_cursor('db04_list', private.encode_cursor('db04_list', '{"d":"2026-10-21","r":42}')),
  '{"d":"2026-10-21","r":42}'::jsonb,
  'a cursor round-trips'
);
SELECT ok(
  private.encode_cursor('db04_list', '{"r":1}') <> private.encode_cursor('db04_list', '{"r":1}'),
  'the same position never gives the same cursor'
);
SELECT ok(
  private.encode_cursor('db04_list', '{"r":1}') ~ '^[A-Za-z0-9_-]+$',
  'cursors are URL-safe'
);
SELECT is(private.decode_cursor('db04_list', NULL), NULL::jsonb, 'no cursor means the first page');
SELECT throws_ok(
  format(
    'SELECT private.decode_cursor(%L, %L)',
    'db04_other',
    private.encode_cursor('db04_list', '{"r":1}')
  ),
  'PT400',
  'bad request',
  'a cursor for another list is refused'
);
CREATE TEMP TABLE db04_tampered AS
SELECT overlay(value placing CASE WHEN substr(value, 40, 1) = 'A' THEN 'B' ELSE 'A' END from 40 for 1) AS value
FROM (SELECT private.encode_cursor('db04_list', '{"r":1}') AS value) AS made;
SELECT throws_ok(
  format('SELECT private.decode_cursor(%L, %L)', 'db04_list', (SELECT value FROM db04_tampered)),
  'PT400',
  'bad request',
  'a changed cursor is refused'
);
SELECT throws_ok(
  $$SELECT private.decode_cursor('db04_list', 'not a cursor!')$$,
  'PT400',
  'bad request',
  'garbage is refused'
);

-- Rotation: a newer key makes new cursors; cursors from the old key still read until it's deleted.
CREATE TEMP TABLE db04_cursor AS SELECT private.encode_cursor('db04_list', '{"r":7}') AS value;
SELECT vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'cursor_key:999912312359');
SELECT is(
  private.decode_cursor('db04_list', (SELECT value FROM db04_cursor)),
  '{"r":7}'::jsonb,
  'a cursor made before a rotation still reads'
);
DELETE FROM vault.secrets WHERE starts_with(name, 'cursor_key:') AND name <> 'cursor_key:999912312359';
SELECT throws_ok(
  format('SELECT private.decode_cursor(%L, %L)', 'db04_list', (SELECT value FROM db04_cursor)),
  'PT400',
  'bad request',
  'a deleted key reads nothing'
);

SELECT * FROM finish();
ROLLBACK;
