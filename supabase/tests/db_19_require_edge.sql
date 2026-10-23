-- DB-19 require_edge: guest functions answer only the edge function.
BEGIN;
SELECT plan(21);

SELECT ok(EXISTS (SELECT 1 FROM private.edge_keys()), 'the migration created a usable edge key in Vault');

CREATE TEMP TABLE db19_key AS SELECT secret FROM private.edge_keys() ORDER BY tag DESC LIMIT 1;

-- Sets the request as PostgREST would: the headers and the token claims.
CREATE FUNCTION pg_temp.db19_request(p_headers jsonb, p_claims jsonb)
RETURNS void
LANGUAGE sql
AS $$
  SELECT set_config('request.headers', COALESCE(p_headers::text, ''), true),
         set_config('request.jwt.claims', COALESCE(p_claims::text, ''), true);
$$;
CREATE FUNCTION pg_temp.db19_key_header(p_key text)
RETURNS jsonb
LANGUAGE sql
AS $$ SELECT jsonb_build_object('x-now-edge-key', p_key) $$;

SELECT pg_temp.db19_request(NULL, '{"role":"anon"}');
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'no headers: not found');

SELECT pg_temp.db19_request('{"user-agent":"curl"}', '{"role":"anon"}');
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'a direct guest call without the header: not found');

SELECT pg_temp.db19_request(pg_temp.db19_key_header((SELECT secret FROM db19_key)), '{"role":"anon"}');
SELECT lives_ok($$SELECT private.require_edge()$$, 'the edge function''s key as a guest is accepted');

SELECT pg_temp.db19_request(pg_temp.db19_key_header(repeat('0', 64)), '{"role":"anon"}');
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'a wrong key: not found');

SELECT pg_temp.db19_request(pg_temp.db19_key_header('short'), '{"role":"anon"}');
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'a short key: not found');

SELECT pg_temp.db19_request(
  pg_temp.db19_key_header((SELECT secret FROM db19_key)),
  '{"role":"authenticated","sub":"00000000-0000-4000-8000-000000000191"}'
);
SELECT throws_ok(
  $$SELECT private.require_edge()$$,
  'PT404', 'not found', 'the key with a member token is refused (the edge never acts for a member)'
);

SELECT pg_temp.db19_request(pg_temp.db19_key_header((SELECT secret FROM db19_key)), '{"role":"service_role"}');
SELECT throws_ok(
  $$SELECT private.require_edge()$$,
  'PT404', 'not found', 'the key with the service role is refused (the edge never uses the secret key)'
);

SELECT pg_temp.db19_request(pg_temp.db19_key_header((SELECT secret FROM db19_key)), NULL);
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'the key with no role at all is refused');

SELECT set_config('request.headers', '{not json', true);
SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'malformed headers: not found');

-- require_edge_or_member: guests through the edge, members with a live session.
INSERT INTO auth.users (id, aud, role)
VALUES ('00000000-0000-4000-8000-000000000192', 'authenticated', 'authenticated');
INSERT INTO auth.sessions (id, user_id, created_at)
VALUES ('00000000-0000-4000-8000-0000000019a2', '00000000-0000-4000-8000-000000000192', now());
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000000192', 'db19_member');
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
VALUES ('00000000-0000-4000-8000-000000000192', true, 1);

SELECT pg_temp.db19_request(pg_temp.db19_key_header((SELECT secret FROM db19_key)), '{"role":"anon"}');
SELECT is(private.require_edge_or_member(), NULL::uuid, 'a guest through the edge is let in as a guest');

SELECT pg_temp.db19_request('{}', '{"role":"anon"}');
SELECT throws_ok($$SELECT private.require_edge_or_member()$$, 'PT404', 'not found', 'a guest without the edge is refused');

SELECT pg_temp.db19_request(
  '{}',
  '{"role":"authenticated","sub":"00000000-0000-4000-8000-000000000192","session_id":"00000000-0000-4000-8000-0000000019a2"}'
);
SELECT is(
  private.require_edge_or_member(),
  '00000000-0000-4000-8000-000000000192'::uuid,
  'a member with a live session is let in as that member'
);

SELECT pg_temp.db19_request(
  '{}',
  '{"role":"authenticated","sub":"00000000-0000-4000-8000-000000000192","session_id":"00000000-0000-4000-8000-0000000019ff"}'
);
SELECT throws_ok(
  $$SELECT private.require_edge_or_member()$$,
  'PT401', 'signed out', 'a member whose session has ended is refused'
);

-- Key hygiene: badly named, too short or too long secrets are never accepted.
SELECT vault.create_secret(repeat('e', 64), 'edge_key:new');
SELECT pg_temp.db19_request(pg_temp.db19_key_header(repeat('e', 64)), '{"role":"anon"}');
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'a badly named key is ignored');
SELECT vault.create_secret(repeat('g', 300), 'edge_key:999912312358');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM private.edge_keys() WHERE tag = '999912312358'),
  'a key longer than 256 characters is ignored'
);

-- Rotation: both keys work while both are in Vault; a deleted key stops working.
SELECT vault.create_secret(repeat('f', 64), 'edge_key:999912312359');
SELECT pg_temp.db19_request(pg_temp.db19_key_header(repeat('f', 64)), '{"role":"anon"}');
SELECT lives_ok($$SELECT private.require_edge()$$, 'the new key works during a rotation');
SELECT pg_temp.db19_request(pg_temp.db19_key_header((SELECT secret FROM db19_key)), '{"role":"anon"}');
SELECT lives_ok($$SELECT private.require_edge()$$, 'the old key still works during a rotation');
DELETE FROM vault.secrets WHERE name ~ '^edge_key:' AND name <> 'edge_key:999912312359';
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'a deleted key no longer works');

-- An empty Vault refuses every guest call (and logs why).
DELETE FROM vault.secrets WHERE name ~ '^edge_key:';
SELECT pg_temp.db19_request(pg_temp.db19_key_header(repeat('f', 64)), '{"role":"anon"}');
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'with no key in Vault, guests are refused');

SELECT ok(
  NOT has_table_privilege('anon', 'vault.secrets', 'SELECT')
    AND NOT has_table_privilege('authenticated', 'vault.secrets', 'SELECT')
    AND NOT has_table_privilege('anon', 'vault.decrypted_secrets', 'SELECT')
    AND NOT has_table_privilege('authenticated', 'vault.decrypted_secrets', 'SELECT'),
  'API roles can''t read the keys from Vault'
);

SELECT * FROM finish();
ROLLBACK;
