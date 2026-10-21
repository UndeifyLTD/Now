-- DB-19 require_edge: guest functions answer only the edge function.
BEGIN;
SELECT plan(12);

SELECT ok(EXISTS (SELECT 1 FROM private.edge_keys()), 'the migration created a usable edge key in Vault');

CREATE TEMP TABLE db19_key AS SELECT secret FROM private.edge_keys() ORDER BY tag DESC LIMIT 1;

CREATE FUNCTION pg_temp.db19_request(p_key text, p_claims text)
RETURNS void
LANGUAGE sql
AS $$
  SELECT set_config('request.headers', COALESCE(json_build_object('x-now-edge-key', p_key)::text, ''), true),
         set_config('request.jwt.claims', COALESCE(p_claims, ''), true);
$$;

SELECT pg_temp.db19_request(NULL, '{"role":"anon"}');
SELECT set_config('request.headers', '', true);
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'no headers: not found');

SELECT set_config('request.headers', '{"user-agent":"curl"}', true);
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'a direct guest call without the header: not found');

SELECT pg_temp.db19_request((SELECT secret FROM db19_key), '{"role":"anon"}');
SELECT lives_ok($$SELECT private.require_edge()$$, 'the edge function''s key as a guest is accepted');

SELECT pg_temp.db19_request(repeat('0', 64), '{"role":"anon"}');
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'a wrong key: not found');

SELECT pg_temp.db19_request('short', '{"role":"anon"}');
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'a short key: not found');

SELECT pg_temp.db19_request(
  (SELECT secret FROM db19_key),
  '{"role":"authenticated","sub":"00000000-0000-4000-8000-000000000191"}'
);
SELECT throws_ok(
  $$SELECT private.require_edge()$$,
  'PT404', 'not found', 'the key with a member token is refused (the edge never acts for a member)'
);

SELECT set_config('request.headers', '{not json', true);
SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'malformed headers: not found');

-- Key hygiene: badly named or short secrets are never accepted.
SELECT vault.create_secret(repeat('e', 64), 'edge_key:new');
SELECT pg_temp.db19_request(repeat('e', 64), '{"role":"anon"}');
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'a badly named key is ignored');

-- Rotation: both keys work while both are in Vault; a deleted key stops working.
SELECT vault.create_secret(repeat('f', 64), 'edge_key:999912312359');
SELECT pg_temp.db19_request(repeat('f', 64), '{"role":"anon"}');
SELECT lives_ok($$SELECT private.require_edge()$$, 'the new key works during a rotation');
SELECT pg_temp.db19_request((SELECT secret FROM db19_key), '{"role":"anon"}');
SELECT lives_ok($$SELECT private.require_edge()$$, 'the old key still works during a rotation');
DELETE FROM vault.secrets WHERE name ~ '^edge_key:[0-9]{12}$' AND name <> 'edge_key:999912312359';
SELECT throws_ok($$SELECT private.require_edge()$$, 'PT404', 'not found', 'a deleted key no longer works');

SELECT * FROM finish();
ROLLBACK;
