-- DB-20 social and list tables.
BEGIN;
SELECT plan(17);

SELECT ok(
  (SELECT bool_and(relrowsecurity) FROM pg_class
   WHERE oid IN ('app.follows'::regclass, 'app.follow_requests'::regclass, 'app.block_pairs'::regclass,
                 'app.mutes'::regclass, 'app.audience_lists'::regclass, 'app.audience_list_members'::regclass)),
  'every social table has row level security on'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['app.follows', 'app.follow_requests', 'app.block_pairs', 'app.mutes', 'app.audience_lists', 'app.audience_list_members']) AS t(name)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_table_privilege(r.role_name, t.name, 'SELECT,INSERT,UPDATE,DELETE')
  ),
  'no API role can read or write any social table (blocks and lists stay private)'
);

-- Members 2001 (Ada), 2002 (Bola), 2003 (Chidi).
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-00000000200' || n)::uuid, 'authenticated', 'authenticated', '234800000200' || n
FROM generate_series(1, 3) AS n;
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-00000000200' || n)::uuid, 'db20_member_' || n FROM generate_series(1, 3) AS n;

-- Follows. Friends = both directions.
SELECT lives_ok(
  $$INSERT INTO app.follows (follower_id, followed_id) VALUES
    ('00000000-0000-4000-8000-000000002001', '00000000-0000-4000-8000-000000002002'),
    ('00000000-0000-4000-8000-000000002002', '00000000-0000-4000-8000-000000002001')$$,
  'two members can follow each other'
);
SELECT throws_ok(
  $$INSERT INTO app.follows (follower_id, followed_id) VALUES ('00000000-0000-4000-8000-000000002001', '00000000-0000-4000-8000-000000002002')$$,
  '23505', NULL, 'a follow exists once'
);
SELECT throws_ok(
  $$INSERT INTO app.follows (follower_id, followed_id) VALUES ('00000000-0000-4000-8000-000000002001', '00000000-0000-4000-8000-000000002001')$$,
  '23514', NULL, 'nobody follows themselves'
);
SELECT throws_ok(
  $$INSERT INTO app.follow_requests (requester_id, target_id) VALUES ('00000000-0000-4000-8000-000000002003', '00000000-0000-4000-8000-000000002003')$$,
  '23514', NULL, 'nobody asks to follow themselves'
);
SELECT throws_ok(
  $$INSERT INTO app.mutes (member_id, muted_id) VALUES ('00000000-0000-4000-8000-000000002003', '00000000-0000-4000-8000-000000002003')$$,
  '23514', NULL, 'nobody mutes themselves'
);

-- Blocks come in mirrored pairs.
SET CONSTRAINTS app.block_pairs_mirror IMMEDIATE;
SELECT throws_ok(
  $$INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES ('00000000-0000-4000-8000-000000002001', '00000000-0000-4000-8000-000000002003', '00000000-0000-4000-8000-000000002001')$$,
  '23503', NULL, 'half a block can''t be stored'
);
SELECT throws_ok(
  $$INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
    ('00000000-0000-4000-8000-000000002001', '00000000-0000-4000-8000-000000002003', '00000000-0000-4000-8000-000000002002'),
    ('00000000-0000-4000-8000-000000002003', '00000000-0000-4000-8000-000000002001', '00000000-0000-4000-8000-000000002002')$$,
  '23514', NULL, 'the blocker must be one of the two'
);

-- Ada blocks Chidi, then Chidi blocks Ada back.
SELECT lives_ok(
  $$INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
    ('00000000-0000-4000-8000-000000002001', '00000000-0000-4000-8000-000000002003', '00000000-0000-4000-8000-000000002001'),
    ('00000000-0000-4000-8000-000000002003', '00000000-0000-4000-8000-000000002001', '00000000-0000-4000-8000-000000002001')$$,
  'a block is stored in both orders'
);
SELECT lives_ok(
  $$INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
    ('00000000-0000-4000-8000-000000002003', '00000000-0000-4000-8000-000000002001', '00000000-0000-4000-8000-000000002003'),
    ('00000000-0000-4000-8000-000000002001', '00000000-0000-4000-8000-000000002003', '00000000-0000-4000-8000-000000002003')$$,
  'the other person can block back: each block is its own pair'
);
SET CONSTRAINTS app.block_pairs_mirror DEFERRED;

-- Ada unblocks: deleting one of her rows deletes its mirror, and Chidi's block stays.
DELETE FROM app.block_pairs
WHERE a_id = '00000000-0000-4000-8000-000000002001' AND b_id = '00000000-0000-4000-8000-000000002003'
  AND blocker_id = '00000000-0000-4000-8000-000000002001';
SELECT is(
  (SELECT count(*) FROM app.block_pairs WHERE blocker_id = '00000000-0000-4000-8000-000000002001'),
  0::bigint,
  'unblocking removes both of the blocker''s rows'
);
SELECT is(
  (SELECT count(*) FROM app.block_pairs
   WHERE a_id = '00000000-0000-4000-8000-000000002001' AND b_id = '00000000-0000-4000-8000-000000002003'),
  1::bigint,
  'one person unblocking never lifts the other''s block'
);

-- Lists.
SELECT throws_ok(
  $$INSERT INTO app.audience_lists (owner_id, name) VALUES ('00000000-0000-4000-8000-000000002001', ' ')$$,
  '23514', NULL, 'a list needs a real name'
);
SELECT throws_ok(
  format('INSERT INTO app.audience_lists (owner_id, name) VALUES (%L, %L)', '00000000-0000-4000-8000-000000002001', 'Close ' || chr(8238) || 'friends'),
  '23514', NULL, 'a list name can''t hide direction-override characters'
);
INSERT INTO app.audience_lists (id, owner_id, name)
VALUES ('00000000-0000-4000-8000-0000000020a1', '00000000-0000-4000-8000-000000002001', 'Close friends');
INSERT INTO app.audience_list_members (list_id, member_id)
VALUES ('00000000-0000-4000-8000-0000000020a1', '00000000-0000-4000-8000-000000002002');
DELETE FROM app.audience_lists WHERE id = '00000000-0000-4000-8000-0000000020a1';
SELECT is(
  (SELECT count(*) FROM app.audience_list_members WHERE list_id = '00000000-0000-4000-8000-0000000020a1'),
  0::bigint,
  'deleting a list removes its members'
);

-- A member's purge takes every social row with it (DB-65 logs them first).
INSERT INTO app.mutes (member_id, muted_id) VALUES ('00000000-0000-4000-8000-000000002002', '00000000-0000-4000-8000-000000002003');
INSERT INTO app.follow_requests (requester_id, target_id) VALUES ('00000000-0000-4000-8000-000000002003', '00000000-0000-4000-8000-000000002002');
DELETE FROM app.members WHERE id = '00000000-0000-4000-8000-000000002003';
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.block_pairs WHERE '00000000-0000-4000-8000-000000002003' IN (a_id, b_id))
    AND NOT EXISTS (SELECT 1 FROM app.mutes WHERE muted_id = '00000000-0000-4000-8000-000000002003')
    AND NOT EXISTS (SELECT 1 FROM app.follow_requests WHERE requester_id = '00000000-0000-4000-8000-000000002003'),
  'deleting a member removes their blocks, mutes and requests'
);

SELECT * FROM finish();
ROLLBACK;
