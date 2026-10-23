-- DB-04 shared helpers: standard errors, session check, rate limits, Lagos date, cursors.
BEGIN;
SELECT plan(56);

-- Standard errors map to HTTP statuses through PostgREST's PTxyz codes.
SELECT throws_ok($$SELECT private.signed_out()$$, 'PT401', 'signed out', 'signed_out is PT401');
SELECT throws_ok($$SELECT private.not_found()$$, 'PT404', 'not found', 'not_found is PT404');
SELECT throws_ok($$SELECT private.too_many()$$, 'PT429', 'too many', 'too_many is PT429');
SELECT throws_ok($$SELECT private.bad_request()$$, 'PT400', 'bad request', 'bad_request is PT400');

-- Session check. Users 41 (active), 42 (another member), 43 (banned), 44 (deleted), 45 (anonymous).
INSERT INTO auth.users (id, aud, role, banned_until, deleted_at, is_anonymous)
VALUES
  ('00000000-0000-4000-8000-000000000041', 'authenticated', 'authenticated', NULL, NULL, false),
  ('00000000-0000-4000-8000-000000000042', 'authenticated', 'authenticated', NULL, NULL, false),
  ('00000000-0000-4000-8000-000000000043', 'authenticated', 'authenticated', now() + interval '1 day', NULL, false),
  ('00000000-0000-4000-8000-000000000044', 'authenticated', 'authenticated', NULL, now(), false),
  ('00000000-0000-4000-8000-000000000045', 'authenticated', 'authenticated', NULL, NULL, true);
INSERT INTO auth.sessions (id, user_id, not_after, created_at)
VALUES
  ('00000000-0000-4000-8000-0000000004a1', '00000000-0000-4000-8000-000000000041', NULL, now()),
  ('00000000-0000-4000-8000-0000000004a2', '00000000-0000-4000-8000-000000000041', now() - interval '1 minute', now()),
  ('00000000-0000-4000-8000-0000000004a3', '00000000-0000-4000-8000-000000000041', NULL, now() - interval '181 days'),
  ('00000000-0000-4000-8000-0000000004b1', '00000000-0000-4000-8000-000000000042', NULL, now()),
  ('00000000-0000-4000-8000-0000000004c1', '00000000-0000-4000-8000-000000000043', NULL, now()),
  ('00000000-0000-4000-8000-0000000004d1', '00000000-0000-4000-8000-000000000044', NULL, now()),
  ('00000000-0000-4000-8000-0000000004e1', '00000000-0000-4000-8000-000000000045', NULL, now());
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);

CREATE FUNCTION pg_temp.db04_claims(p_sub text, p_session text)
RETURNS void
LANGUAGE sql
AS $$
  SELECT set_config(
    'request.jwt.claims',
    json_strip_nulls(json_build_object('sub', p_sub, 'session_id', p_session, 'role', 'authenticated'))::text,
    true
  );
$$;

SELECT set_config('request.jwt.claims', '', true);
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'no token: signed out');

SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'guest key: signed out');

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000041', NULL);
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'a token without a session id is refused');

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000041', '00000000-0000-4000-8000-0000000004a1');
SELECT is(
  private.require_session(),
  '00000000-0000-4000-8000-000000000041'::uuid,
  'a live session returns the caller'
);

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000041', '00000000-0000-4000-8000-0000000004a2');
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'an ended session is refused');

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000041', '00000000-0000-4000-8000-0000000004a3');
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'a session older than 180 days is refused');

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000041', '00000000-0000-4000-8000-0000000004b1');
SELECT throws_ok(
  $$SELECT private.require_session()$$,
  'PT401',
  'signed out',
  'another member''s session is refused'
);

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000043', '00000000-0000-4000-8000-0000000004c1');
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'a banned login is refused');

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000044', '00000000-0000-4000-8000-0000000004d1');
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'a deleted login is refused');

SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000045', '00000000-0000-4000-8000-0000000004e1');
SELECT throws_ok($$SELECT private.require_session()$$, 'PT401', 'signed out', 'an anonymous login is refused');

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
  'server error',
  'an action with no limit fails closed, with a generic message'
);
SELECT throws_ok(
  $$SELECT private.check_rate('+2348012345678', 'db04_test')$$,
  'P0001',
  'server error',
  'a raw phone number is refused as a key, with a generic message'
);
SELECT throws_ok(
  $$SELECT private.check_rate(NULL, 'db04_test')$$,
  'P0001',
  'server error',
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

SELECT ok(
  NOT has_table_privilege('anon', 'app.rate_buckets', 'SELECT')
    AND NOT has_table_privilege('authenticated', 'app.rate_buckets', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('service_role', 'app.rate_buckets', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('authenticated', 'app.rate_limits', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('service_role', 'app.rate_limits', 'SELECT,INSERT,UPDATE,DELETE'),
  'API roles have no rights on the rate-limit tables'
);

-- Lagos date: UTC+1.
SELECT is(private.lagos_date('2026-10-21 22:59:59+00'), '2026-10-21'::date, '22:59 UTC is still the same Lagos day');
SELECT is(private.lagos_date('2026-10-21 23:00:00+00'), '2026-10-22'::date, '23:00 UTC is the next Lagos day');

-- Cursors.
SELECT ok(
  EXISTS (SELECT 1 FROM private.cursor_keys()),
  'the migration created a usable cursor key in Vault'
);
SELECT is(
  private.decode_cursor('db04_list', private.encode_cursor('db04_list', '{"d":"2026-10-21","r":42}')),
  '{"d":"2026-10-21","r":42}'::jsonb,
  'a guest cursor round-trips for a guest'
);
SELECT ok(
  private.encode_cursor('db04_list', '{"r":1}') <> private.encode_cursor('db04_list', '{"r":1}'),
  'the same position never gives the same cursor'
);
SELECT ok(
  private.encode_cursor('db04_list', '{"r":1}') ~ '^[A-Za-z0-9_-]+$',
  'cursors are URL-safe'
);
SELECT ok(
  position('2026' IN private.encode_cursor('db04_list', '{"d":"2026-10-21"}')) = 0,
  'the position is not readable in the cursor'
);
SELECT is(private.decode_cursor('db04_list', NULL), NULL::jsonb, 'no cursor means the first page');

CREATE TEMP TABLE db04_cursor (name text PRIMARY KEY, value text);
INSERT INTO db04_cursor VALUES ('guest', private.encode_cursor('db04_list', '{"r":1}'));
INSERT INTO db04_cursor
SELECT 'body_changed', overlay(value placing CASE WHEN substr(value, 40, 1) = 'A' THEN 'B' ELSE 'A' END from 40 for 1)
FROM db04_cursor WHERE name = 'guest';
INSERT INTO db04_cursor
SELECT 'tag_changed', private.b64url_encode(convert_to('000000000001', 'UTF8') || substr(private.b64url_decode(value), 13))
FROM db04_cursor WHERE name = 'guest';
INSERT INTO db04_cursor
SELECT 'mac_cut', private.b64url_encode(substr(private.b64url_decode(value), 1, length(private.b64url_decode(value)) - 1))
FROM db04_cursor WHERE name = 'guest';

SELECT throws_ok(
  format('SELECT private.decode_cursor(%L, %L)', 'db04_other', (SELECT value FROM db04_cursor WHERE name = 'guest')),
  'PT400', 'bad request', 'a cursor for another list is refused'
);
SELECT throws_ok(
  format('SELECT private.decode_cursor(%L, %L)', 'db04_list', (SELECT value FROM db04_cursor WHERE name = 'body_changed')),
  'PT400', 'bad request', 'a changed cursor is refused'
);
SELECT throws_ok(
  format('SELECT private.decode_cursor(%L, %L)', 'db04_list', (SELECT value FROM db04_cursor WHERE name = 'tag_changed')),
  'PT400', 'bad request', 'a cursor pointing at another key ID is refused'
);
SELECT throws_ok(
  format('SELECT private.decode_cursor(%L, %L)', 'db04_list', (SELECT value FROM db04_cursor WHERE name = 'mac_cut')),
  'PT400', 'bad request', 'a cursor with a cut MAC is refused'
);
SELECT throws_ok(
  $$SELECT private.decode_cursor('db04_list', 'not a cursor!')$$,
  'PT400', 'bad request', 'garbage is refused'
);
SELECT throws_ok(
  $$SELECT private.decode_cursor('db04_list', 'AAAA')$$,
  'PT400', 'bad request', 'a too-short cursor is refused'
);

-- A cursor made with a key that isn't ours: right shape, wrong key, so the MAC fails.
SELECT throws_ok(
  format(
    'SELECT private.decode_cursor(%L, %L)',
    'db04_list',
    (
      SELECT private.b64url_encode(body || extensions.hmac(body, extensions.hmac('cursor-mac', 'x', 'sha256'), 'sha256'))
      FROM (
        SELECT convert_to((SELECT max(tag) FROM private.cursor_keys()), 'UTF8')
          || extensions.pgp_sym_encrypt('{"k":"db04_list","v":null,"p":{}}', 'x') AS body
      ) AS made
    )
  ),
  'PT400', 'bad request', 'a cursor made with a foreign key is refused'
);

-- A correctly signed cursor whose content isn't a cursor payload (only possible with our key).
SELECT throws_ok(
  format(
    'SELECT private.decode_cursor(%L, %L)',
    'db04_list',
    (
      SELECT private.b64url_encode(body || extensions.hmac(body, extensions.hmac('cursor-mac', key.secret, 'sha256'), 'sha256'))
      FROM (SELECT * FROM private.cursor_keys() ORDER BY tag DESC LIMIT 1) AS key
      CROSS JOIN LATERAL (
        SELECT convert_to(key.tag, 'UTF8') || extensions.pgp_sym_encrypt('not json', key.secret) AS body
      ) AS made
    )
  ),
  'PT400', 'bad request', 'a signed cursor that isn''t a payload is refused'
);

-- Viewer binding: a member's cursor is refused for another member and for a guest.
INSERT INTO auth.sessions (id, user_id, created_at)
VALUES ('00000000-0000-4000-8000-0000000004a9', '00000000-0000-4000-8000-000000000041', now());
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000041', '00000000-0000-4000-8000-0000000004a9');
INSERT INTO db04_cursor VALUES ('member_41', private.encode_cursor('db04_list', '{"r":5}'));
SELECT is(
  private.decode_cursor('db04_list', (SELECT value FROM db04_cursor WHERE name = 'member_41')),
  '{"r":5}'::jsonb,
  'a member''s cursor reads for that member'
);
SELECT pg_temp.db04_claims('00000000-0000-4000-8000-000000000042', '00000000-0000-4000-8000-0000000004b1');
SELECT throws_ok(
  format('SELECT private.decode_cursor(%L, %L)', 'db04_list', (SELECT value FROM db04_cursor WHERE name = 'member_41')),
  'PT400', 'bad request', 'another member can''t use it'
);
SELECT set_config('request.jwt.claims', '', true);
SELECT throws_ok(
  format('SELECT private.decode_cursor(%L, %L)', 'db04_list', (SELECT value FROM db04_cursor WHERE name = 'member_41')),
  'PT400', 'bad request', 'a guest can''t use it'
);

-- Key hygiene: badly named or short secrets are never used.
SELECT vault.create_secret(repeat('z', 64), 'cursor_key:new');
SELECT vault.create_secret('short', 'cursor_key:999912312358');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM private.cursor_keys() WHERE tag IN ('new', '999912312358')),
  'badly named and short keys are ignored'
);

-- Rotation: a newer key makes new cursors; cursors from the old key still read until it's deleted.
SELECT vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'cursor_key:999912312359');
SELECT is(
  convert_from(substr(private.b64url_decode(private.encode_cursor('db04_list', '{"r":8}')), 1, 12), 'UTF8'),
  '999912312359',
  'new cursors use the newest key'
);
SELECT is(
  private.decode_cursor('db04_list', (SELECT value FROM db04_cursor WHERE name = 'guest')),
  '{"r":1}'::jsonb,
  'a cursor made before a rotation still reads'
);
DELETE FROM vault.secrets WHERE starts_with(name, 'cursor_key:') AND name <> 'cursor_key:999912312359';
SELECT throws_ok(
  format('SELECT private.decode_cursor(%L, %L)', 'db04_list', (SELECT value FROM db04_cursor WHERE name = 'guest')),
  'PT400', 'bad request', 'a deleted key reads nothing'
);
DELETE FROM vault.secrets WHERE starts_with(name, 'cursor_key:');
SELECT throws_ok(
  $$SELECT private.encode_cursor('db04_list', '{}')$$,
  'P0001', 'server error', 'with no key, making a cursor fails closed'
);

SELECT * FROM finish();
ROLLBACK;
