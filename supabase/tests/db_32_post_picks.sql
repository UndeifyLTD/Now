-- E19 post picks: "Choose people" keeps only current, unblocked, active friends (FR-AUD-03,
-- FR-AUD-06) until publish; the picks can be replaced only before publish; no way in for the API
-- roles.
BEGIN;
SELECT plan(17);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'create_post';

-- 3401 posts; 3402, 3403 and 3405 are friends (3403 blocked, 3405 banned); 3404 is not a friend.
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-00000000340' || n)::uuid, 'authenticated', 'authenticated', '234800000340' || n
FROM generate_series(1, 5) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
VALUES ('00000000-0000-4000-8000-0000000034a1', '00000000-0000-4000-8000-000000003401', now());
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-00000000340' || n)::uuid, 'db34picks_' || n FROM generate_series(1, 5) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
VALUES ('00000000-0000-4000-8000-000000003401', true, 1);
UPDATE app.members SET status = 'banned' WHERE id = '00000000-0000-4000-8000-000000003405';
INSERT INTO app.follows (follower_id, followed_id)
SELECT a, b FROM (VALUES
  ('00000000-0000-4000-8000-000000003401'::uuid, '00000000-0000-4000-8000-000000003402'::uuid),
  ('00000000-0000-4000-8000-000000003401', '00000000-0000-4000-8000-000000003403'),
  ('00000000-0000-4000-8000-000000003401', '00000000-0000-4000-8000-000000003405')
) AS pair(x, y), LATERAL (VALUES (x, y), (y, x)) AS both_ways(a, b);
INSERT INTO app.block_pairs (a_id, b_id, blocker_id)
VALUES
  ('00000000-0000-4000-8000-000000003401', '00000000-0000-4000-8000-000000003403', '00000000-0000-4000-8000-000000003401'),
  ('00000000-0000-4000-8000-000000003403', '00000000-0000-4000-8000-000000003401', '00000000-0000-4000-8000-000000003401');
INSERT INTO app.places (id, name, category_id, geom, source, status)
VALUES ('00000000-0000-4000-8000-0000000034b1', 'Picks Place', 'restaurant',
        extensions.ST_SetSRID(extensions.ST_MakePoint(3.47, 6.44), 4326), 'team', 'live');
INSERT INTO app.photos (id, owner_id)
SELECT ('00000000-0000-4000-8000-00000034f0' || lpad(n::text, 2, '0'))::uuid, '00000000-0000-4000-8000-000000003401'
FROM generate_series(1, 10) AS n;

SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', '00000000-0000-4000-8000-000000003401', 'session_id', '00000000-0000-4000-8000-0000000034a1',
                    'role', 'authenticated')::text,
  true
);

CREATE FUNCTION pg_temp.db34_photos(p_n int) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_build_array(jsonb_build_object(
    'receipt',
    private.sign_photo_token(
      concat_ws('|', 'r1', '00000000-0000-4000-8000-00000034f0' || lpad(p_n::text, 2, '0'),
                '00000000-0000-4000-8000-000000003401', extract(epoch FROM now())::bigint + 3600, k.tag),
      k.secret),
    'location_result', 'matches'))
  FROM private.photo_keys('photo_receipt_key') AS k;
$$;
CREATE FUNCTION pg_temp.db34_post(p_client text, p_photo int, p_audience text, p_picks uuid[]) RETURNS jsonb LANGUAGE sql AS $$
  SELECT api.create_post(
    '00000000-0000-4000-8000-000000003401', ('00000000-0000-4000-8000-0000000034c' || p_client)::uuid,
    '00000000-0000-4000-8000-0000000034b1', pg_temp.db34_photos(p_photo), 'worth_it', NULL, NULL, NULL,
    p_audience, NULL, p_picks, 'default', NULL, false, NULL
  );
$$;
CREATE FUNCTION pg_temp.db34_member(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-00000000340' || p_n)::uuid;
$$;

SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_table_privilege(r.role_name, 'app.post_picks', 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  ),
  'API roles have no rights on post_picks'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['private.friends_among(uuid,uuid[])', 'private.set_post_picks(uuid,uuid[])']) AS f(signature)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_function_privilege(r.role_name, f.signature, 'EXECUTE')
  ),
  'API roles can''t run the picks helpers'
);

-- A "Choose people" post keeps only those who may be picked.
CREATE TEMP TABLE db34_first AS
SELECT pg_temp.db34_post('1', 1, 'picked', ARRAY[
  pg_temp.db34_member(2), pg_temp.db34_member(3), pg_temp.db34_member(4), pg_temp.db34_member(1),
  pg_temp.db34_member(5), pg_temp.db34_member(2)
]) AS r;
SELECT is((SELECT r ->> 'status' FROM db34_first), 'scheduled', 'a member posts to people they choose');
SELECT is(
  (SELECT audience FROM app.posts WHERE id = (SELECT (r ->> 'post')::uuid FROM db34_first)), 'picked', 'as a picked post'
);
SELECT is(
  (SELECT array_agg(member_id ORDER BY member_id) FROM app.post_picks WHERE post_id = (SELECT (r ->> 'post')::uuid FROM db34_first)),
  ARRAY[pg_temp.db34_member(2)],
  'only a current, unblocked, active friend is kept: not a blocked friend, a stranger, a banned friend or themself'
);

-- Nobody left to pick.
SELECT is(
  pg_temp.db34_post('2', 2, 'picked', ARRAY[pg_temp.db34_member(4), pg_temp.db34_member(3)]) ->> 'status', 'picks_empty',
  'a post to nobody who can be picked is refused'
);
SELECT is(
  (SELECT row((SELECT count(*) FROM app.posts WHERE client_id = '00000000-0000-4000-8000-0000000034c2'),
              (SELECT status FROM app.photos WHERE id = '00000000-0000-4000-8000-00000034f002'))::text),
  '(0,ticketed)',
  'and makes nothing'
);

-- Malformed picks.
SELECT throws_ok($$SELECT pg_temp.db34_post('3', 3, 'picked', NULL)$$, 'PT400', NULL, '"Choose people" names the people');
SELECT throws_ok($$SELECT pg_temp.db34_post('3', 3, 'picked', '{}')$$, 'PT400', NULL, 'at least one');
SELECT throws_ok(
  $$SELECT pg_temp.db34_post('3', 3, 'picked', (SELECT array_agg(pg_temp.db34_member(2)) FROM generate_series(1, 101)))$$,
  'PT400', NULL, 'at most 100'
);
SELECT throws_ok(
  $$SELECT pg_temp.db34_post('3', 3, 'friends', ARRAY[pg_temp.db34_member(2)])$$, 'PT400', NULL,
  'picks go only with "Choose people"'
);

-- Replacing picks before publish (for DB-27), and never after.
SELECT is(
  private.set_post_picks((SELECT (r ->> 'post')::uuid FROM db34_first), ARRAY[pg_temp.db34_member(4), pg_temp.db34_member(5)]),
  0,
  'replacing the picks keeps the same rule'
);
SELECT is(
  private.set_post_picks((SELECT (r ->> 'post')::uuid FROM db34_first), ARRAY[pg_temp.db34_member(2)]),
  1,
  'and a friend can be picked again'
);
SELECT is(
  (SELECT array_agg(member_id) FROM app.post_picks WHERE post_id = (SELECT (r ->> 'post')::uuid FROM db34_first)),
  ARRAY[pg_temp.db34_member(2)],
  'the picks are replaced, not added to'
);
CREATE TEMP TABLE db34_friends_post AS SELECT pg_temp.db34_post('4', 4, 'friends', NULL) AS r;
SELECT throws_ok(
  format('SELECT private.set_post_picks(%L, %L)', (SELECT r ->> 'post' FROM db34_friends_post), ARRAY[pg_temp.db34_member(2)]),
  'PT400', NULL, 'only a "Choose people" post has picks'
);
SELECT private.publish_post((SELECT (r ->> 'post')::uuid FROM db34_first));
SELECT throws_ok(
  format('SELECT private.set_post_picks(%L, %L)', (SELECT r ->> 'post' FROM db34_first), ARRAY[pg_temp.db34_member(2)]),
  'PT400', NULL, 'a published post''s picks can''t be replaced (changes go through post_audience_pending)'
);
DELETE FROM app.posts WHERE id = (SELECT (r ->> 'post')::uuid FROM db34_first);
SELECT is(
  (SELECT count(*) FROM app.post_picks WHERE post_id = (SELECT (r ->> 'post')::uuid FROM db34_first)), 0::bigint,
  'erasing a post erases its picks'
);

SELECT * FROM finish();
ROLLBACK;
