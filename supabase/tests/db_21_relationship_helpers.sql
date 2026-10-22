-- DB-21 part 1: relationship and place helpers.
BEGIN;
SELECT plan(33);

-- Members 2101 (Ada), 2102 (Bola), 2103 (Chidi), 2104 (Dayo), 2105 (Efe, banned).
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-00000000210' || n)::uuid, 'authenticated', 'authenticated', '234800000210' || n
FROM generate_series(1, 5) AS n;
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-00000000210' || n)::uuid, 'db21_member_' || n FROM generate_series(1, 5) AS n;
UPDATE app.members SET status = 'banned' WHERE id = '00000000-0000-4000-8000-000000002105';

-- Ada and Bola follow each other (friends). Chidi follows Ada only. Efe (banned) follows Ada.
INSERT INTO app.follows (follower_id, followed_id) VALUES
  ('00000000-0000-4000-8000-000000002101', '00000000-0000-4000-8000-000000002102'),
  ('00000000-0000-4000-8000-000000002102', '00000000-0000-4000-8000-000000002101'),
  ('00000000-0000-4000-8000-000000002103', '00000000-0000-4000-8000-000000002101'),
  ('00000000-0000-4000-8000-000000002105', '00000000-0000-4000-8000-000000002101');

SELECT ok(private.is_friend('00000000-0000-4000-8000-000000002101', '00000000-0000-4000-8000-000000002102'), 'two people who follow each other are friends');
SELECT ok(private.is_friend('00000000-0000-4000-8000-000000002102', '00000000-0000-4000-8000-000000002101'), 'friendship reads the same both ways');
SELECT ok(NOT private.is_friend('00000000-0000-4000-8000-000000002103', '00000000-0000-4000-8000-000000002101'), 'a one-way follow is not a friendship');
SELECT ok(NOT private.is_friend('00000000-0000-4000-8000-000000002101', '00000000-0000-4000-8000-000000002103'), 'nor from the other side');
SELECT ok(NOT private.is_friend('00000000-0000-4000-8000-000000002101', '00000000-0000-4000-8000-000000002101'), 'nobody is their own friend');
SELECT is(private.is_friend(NULL, '00000000-0000-4000-8000-000000002101'), false, 'a guest is nobody''s friend (false, not null)');

SELECT ok(private.is_follower('00000000-0000-4000-8000-000000002103', '00000000-0000-4000-8000-000000002101'), 'a follower is a follower');
SELECT ok(NOT private.is_follower('00000000-0000-4000-8000-000000002101', '00000000-0000-4000-8000-000000002103'), 'following is one way');
SELECT is(private.is_follower(NULL, '00000000-0000-4000-8000-000000002101'), false, 'a guest follows nobody');

SELECT is(
  ARRAY(SELECT private.followers_of('00000000-0000-4000-8000-000000002101') ORDER BY 1),
  ARRAY['00000000-0000-4000-8000-000000002102', '00000000-0000-4000-8000-000000002103']::uuid[],
  'followers_of lists the active followers'
);
SELECT ok(
  '00000000-0000-4000-8000-000000002105'::uuid <> ALL (ARRAY(SELECT private.followers_of('00000000-0000-4000-8000-000000002101'))),
  'a banned follower gets no inbox rows'
);
SELECT is((SELECT count(*) FROM private.followers_of('00000000-0000-4000-8000-000000002104')), 0::bigint, 'nobody follows Dayo');

-- Dayo blocks Chidi; Chidi blocks Dayo back; Dayo unblocks. Chidi's block must still hold.
INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
  ('00000000-0000-4000-8000-000000002104', '00000000-0000-4000-8000-000000002103', '00000000-0000-4000-8000-000000002104'),
  ('00000000-0000-4000-8000-000000002103', '00000000-0000-4000-8000-000000002104', '00000000-0000-4000-8000-000000002104');
SELECT ok(private.is_blocked('00000000-0000-4000-8000-000000002104', '00000000-0000-4000-8000-000000002103'), 'the blocker sees the block');
SELECT ok(private.is_blocked('00000000-0000-4000-8000-000000002103', '00000000-0000-4000-8000-000000002104'), 'and so does the blocked person: either way round');
INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
  ('00000000-0000-4000-8000-000000002103', '00000000-0000-4000-8000-000000002104', '00000000-0000-4000-8000-000000002103'),
  ('00000000-0000-4000-8000-000000002104', '00000000-0000-4000-8000-000000002103', '00000000-0000-4000-8000-000000002103');
DELETE FROM app.block_pairs WHERE blocker_id = '00000000-0000-4000-8000-000000002104';
SELECT ok(private.is_blocked('00000000-0000-4000-8000-000000002104', '00000000-0000-4000-8000-000000002103'), 'one unblock never lifts the other''s block (NOW-SF-006)');
SELECT ok(NOT private.is_blocked('00000000-0000-4000-8000-000000002101', '00000000-0000-4000-8000-000000002103'), 'no block, no answer');
SELECT is(private.is_blocked(NULL, '00000000-0000-4000-8000-000000002103'), false, 'a guest is never blocked here (false, not null)');

-- Bola mutes Ada.
INSERT INTO app.mutes (member_id, muted_id) VALUES ('00000000-0000-4000-8000-000000002102', '00000000-0000-4000-8000-000000002101');
SELECT ok(private.is_muted('00000000-0000-4000-8000-000000002102', '00000000-0000-4000-8000-000000002101'), 'the muter has muted');
SELECT ok(NOT private.is_muted('00000000-0000-4000-8000-000000002101', '00000000-0000-4000-8000-000000002102'), 'a mute is one way: Ada has not muted Bola');

-- Places: a live one, a closed one, Ada's pending one, a rejected one.
INSERT INTO app.places (id, name, category_id, geom, source, status, added_by) VALUES
  ('00000000-0000-4000-8000-0000000021a1', 'Live spot', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4720, 6.4474), 4326), 'team', 'live', NULL),
  ('00000000-0000-4000-8000-0000000021a2', 'Closed spot', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4721, 6.4475), 4326), 'team', 'closed', NULL),
  ('00000000-0000-4000-8000-0000000021a3', 'Ada''s find', 'bukka', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4722, 6.4476), 4326), 'member', 'pending', '00000000-0000-4000-8000-000000002101'),
  ('00000000-0000-4000-8000-0000000021a4', 'Rejected spot', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4723, 6.4477), 4326), 'member', 'rejected', '00000000-0000-4000-8000-000000002101');

SELECT ok(private.place_visible('00000000-0000-4000-8000-0000000021a1', NULL), 'a guest sees a live place');
SELECT ok(private.place_visible('00000000-0000-4000-8000-0000000021a2', NULL), 'and a closed one');
SELECT ok(private.place_visible('00000000-0000-4000-8000-0000000021a3', '00000000-0000-4000-8000-000000002101'), 'the adder sees their pending place');
SELECT ok(private.place_visible('00000000-0000-4000-8000-0000000021a3', '00000000-0000-4000-8000-000000002102'), 'so does the adder''s friend');
SELECT ok(NOT private.place_visible('00000000-0000-4000-8000-0000000021a3', '00000000-0000-4000-8000-000000002103'), 'a one-way follower does not');
-- A block left next to a friendship (a missed clean-up) still hides the place; then undo it.
INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
  ('00000000-0000-4000-8000-000000002101', '00000000-0000-4000-8000-000000002102', '00000000-0000-4000-8000-000000002101'),
  ('00000000-0000-4000-8000-000000002102', '00000000-0000-4000-8000-000000002101', '00000000-0000-4000-8000-000000002101');
SELECT ok(NOT private.place_visible('00000000-0000-4000-8000-0000000021a3', '00000000-0000-4000-8000-000000002102'), 'a friend the adder has blocked does not see the pending place');
DELETE FROM app.block_pairs WHERE blocker_id = '00000000-0000-4000-8000-000000002101';
SELECT is(private.place_visible('00000000-0000-4000-8000-0000000021a3', NULL), false, 'nor does a guest');
SELECT ok(NOT private.place_visible('00000000-0000-4000-8000-0000000021a4', '00000000-0000-4000-8000-000000002101'), 'a rejected place shows nothing, even to its adder');
INSERT INTO app.places (id, name, category_id, geom, source, status, merged_into) VALUES
  ('00000000-0000-4000-8000-0000000021a5', 'Merged spot', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4724, 6.4478), 4326), 'team', 'merged', '00000000-0000-4000-8000-0000000021a1');
SELECT is(private.place_visible('00000000-0000-4000-8000-0000000021a5', NULL), false, 'a merged place shows nothing');
SELECT is(private.place_visible('00000000-0000-4000-8000-0000000021a4', NULL), false, 'a guest can''t see a rejected place');

-- A waiting follow request is not a follow (FR-SOC-03).
INSERT INTO app.follow_requests (requester_id, target_id) VALUES ('00000000-0000-4000-8000-000000002104', '00000000-0000-4000-8000-000000002101');
SELECT ok(
  NOT private.is_follower('00000000-0000-4000-8000-000000002104', '00000000-0000-4000-8000-000000002101')
    AND '00000000-0000-4000-8000-000000002104'::uuid <> ALL (ARRAY(SELECT private.followers_of('00000000-0000-4000-8000-000000002101'))),
  'someone whose request is waiting is not a follower and gets no inbox rows'
);

-- A follower who is deleting their account gets no inbox rows either.
UPDATE app.members SET status = 'pending_deletion' WHERE id = '00000000-0000-4000-8000-000000002103';
SELECT is(
  ARRAY(SELECT private.followers_of('00000000-0000-4000-8000-000000002101')),
  ARRAY['00000000-0000-4000-8000-000000002102']::uuid[],
  'followers_of leaves out a follower who is deleting their account'
);

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY[
      'private.is_follower(uuid, uuid)', 'private.is_friend(uuid, uuid)', 'private.is_blocked(uuid, uuid)',
      'private.is_muted(uuid, uuid)', 'private.followers_of(uuid)', 'private.place_visible(uuid, uuid)'
    ]) AS f(signature)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_function_privilege(r.role_name, f.signature, 'EXECUTE')
  ),
  'no API role can call a helper, so nobody can ask who blocked or muted whom'
);

-- The helpers read as the table owner, who skips row level security. Forcing it on these tables
-- would make every read empty, and is_blocked would then quietly answer "not blocked".
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_class
    WHERE oid IN ('app.follows'::regclass, 'app.block_pairs'::regclass, 'app.mutes'::regclass,
                  'app.places'::regclass, 'app.members'::regclass)
      AND relforcerowsecurity
  ),
  'row level security is not forced on the tables the helpers read'
);

SELECT * FROM finish();
ROLLBACK;
