-- DB-21 part 2: the visibility rule (system architecture §7.1), the snapshot tables and the public
-- projection. The first part checks private.can_view against a model on every combination of
-- author state, how the viewer relates to the author, place, audience and post status. The
-- model is written from §7.1 and following-and-friends §3 over plain facts ("the viewer follows
-- the author", "the viewer is in the snapshot"), never by reading the tables the SQL reads. It is
-- the first piece of SEC-11, which adds random histories.
BEGIN;
SELECT plan(40);

CREATE FUNCTION pg_temp.id(p_label text) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT md5('db21v:' || p_label)::uuid
$$;

-- Six authors: every account state, public and private.
CREATE TEMP TABLE v_authors (label text PRIMARY KEY, account_status text, is_private boolean);
INSERT INTO v_authors VALUES
  ('a1', 'active', false), ('a2', 'active', true),
  ('a3', 'pending_deletion', false), ('a4', 'pending_deletion', true),
  ('a5', 'banned', false), ('a6', 'banned', true);

-- How a viewer relates to the author, as facts. stale_in was a friend in the snapshot who then
-- unfollowed (a row a clean-up missed); blocked_in is a friend in the snapshot with a block
-- between them; pending_only is a friend waiting in post_audience_pending and post_picks.
CREATE TEMP TABLE v_kinds (kind text PRIMARY KEY, viewer_follows boolean, author_follows boolean,
  in_snapshot boolean, blocked boolean, in_pending boolean);
INSERT INTO v_kinds VALUES
  ('stranger',     false, false, false, false, false),
  ('follower',     true,  false, false, false, false),
  ('followed',     false, true,  false, false, false),
  ('friend_out',   true,  true,  false, false, false),
  ('friend_in',    true,  true,  true,  false, false),
  ('stale_in',     false, true,  true,  false, false),
  ('blocked_in',   true,  true,  true,  true,  false),
  ('pending_only', true,  true,  false, false, true);

CREATE TEMP TABLE v_members AS
SELECT pg_temp.id(a.label) AS id, a.account_status, a.is_private FROM v_authors AS a
UNION ALL
SELECT pg_temp.id(a.label || ':' || k.kind), 'active', false FROM v_authors AS a CROSS JOIN v_kinds AS k
UNION ALL
SELECT pg_temp.id('outsider'), 'active', false;

INSERT INTO auth.users (id, aud, role, phone)
SELECT id, 'authenticated', 'authenticated', '2348' || lpad((row_number() OVER (ORDER BY id))::text, 9, '7')
FROM v_members;
INSERT INTO app.members (id, username, status, is_private)
SELECT id, 'v' || substr(replace(id::text, '-', ''), 1, 16), account_status, is_private FROM v_members;

-- Follows as they were when the snapshots were taken: stale_in still followed back then.
INSERT INTO app.follows (follower_id, followed_id)
SELECT pg_temp.id(a.label || ':' || k.kind), pg_temp.id(a.label)
FROM v_authors AS a CROSS JOIN v_kinds AS k WHERE k.viewer_follows OR k.kind = 'stale_in'
UNION ALL
SELECT pg_temp.id(a.label), pg_temp.id(a.label || ':' || k.kind)
FROM v_authors AS a CROSS JOIN v_kinds AS k WHERE k.author_follows;
-- A stranger asking to follow a private account is still a stranger (FR-SOC-03).
INSERT INTO app.follow_requests (requester_id, target_id)
SELECT pg_temp.id(a.label || ':stranger'), pg_temp.id(a.label) FROM v_authors AS a;

-- Places shared by every author, one pending place each author added, and one pending place each
-- viewer added.
CREATE TEMP TABLE v_places (id uuid, kind text, author_label text, viewer_kind text);
INSERT INTO v_places
SELECT pg_temp.id('place:' || kind), kind, NULL, NULL
FROM unnest(ARRAY['live', 'closed', 'merged', 'rejected', 'pending_by_outsider']) AS kind
UNION ALL
SELECT pg_temp.id(a.label || ':pending_by_author'), 'pending_by_author', a.label, NULL FROM v_authors AS a
UNION ALL
SELECT pg_temp.id(a.label || ':' || k.kind || ':pending_by_viewer'), 'pending_by_viewer', a.label, k.kind
FROM v_authors AS a CROSS JOIN v_kinds AS k;

INSERT INTO app.places (id, name, category_id, geom, source, status, added_by, merged_into)
SELECT
  place.id, 'DB-21 place', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.47, 6.44), 4326),
  CASE WHEN place.kind LIKE 'pending%' THEN 'member' ELSE 'team' END,
  CASE WHEN place.kind LIKE 'pending%' THEN 'pending' ELSE place.kind END,
  CASE place.kind
    WHEN 'pending_by_outsider' THEN pg_temp.id('outsider')
    WHEN 'pending_by_author' THEN pg_temp.id(place.author_label)
    WHEN 'pending_by_viewer' THEN pg_temp.id(place.author_label || ':' || place.viewer_kind)
  END,
  CASE WHEN place.kind = 'merged' THEN pg_temp.id('place:live') END
FROM v_places AS place
ORDER BY place.kind = 'merged';

INSERT INTO app.audience_lists (id, owner_id, name)
SELECT pg_temp.id(a.label || ':list'), pg_temp.id(a.label), 'Close friends' FROM v_authors AS a;

-- Every author posts at every place they can relate to, in every audience and status.
CREATE TEMP TABLE v_posts AS
SELECT
  pg_temp.id(a.label || ':' || place.id || ':' || audience || ':' || status) AS id,
  a.label AS author_label, place.id AS place_id, place.kind AS place_kind, place.viewer_kind,
  audience, status
FROM v_authors AS a
JOIN v_places AS place ON place.author_label IS NULL OR place.author_label = a.label
CROSS JOIN unnest(ARRAY['public', 'friends', 'list', 'picked', 'only_me']) AS audience
CROSS JOIN unnest(ARRAY['scheduled', 'held', 'live', 'hidden', 'removed', 'deleted']) AS status;

-- Posts are written straight into every status, as a restore would (DB-34's bulk mode).
SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, list_id, status, held_reason, publish_at, published_on, day_rank, deleted_on)
SELECT
  post.id, post.id, pg_temp.id(post.author_label), post.place_id, post.audience,
  CASE WHEN post.audience = 'list' THEN pg_temp.id(post.author_label || ':list') END, post.status,
  CASE WHEN post.status = 'held' THEN 'risky_words' END, now(),
  CASE WHEN post.status IN ('scheduled', 'held') THEN NULL ELSE current_date END,
  CASE WHEN post.status IN ('scheduled', 'held') THEN NULL ELSE 0 END,
  CASE WHEN post.status = 'deleted' THEN current_date END
FROM v_posts AS post;

-- Snapshots, taken while everyone in them was a friend on the list; pending people and picks alongside.
INSERT INTO app.audience_list_members (list_id, member_id)
SELECT pg_temp.id(a.label || ':list'), pg_temp.id(a.label || ':' || k.kind)
FROM v_authors AS a CROSS JOIN v_kinds AS k WHERE k.in_snapshot;
INSERT INTO app.post_audience (post_id, member_id, source_list_id)
SELECT post.id, pg_temp.id(post.author_label || ':' || k.kind),
  CASE WHEN post.audience = 'list' THEN pg_temp.id(post.author_label || ':list') END
FROM v_posts AS post CROSS JOIN v_kinds AS k
WHERE post.audience IN ('list', 'picked') AND k.in_snapshot;
INSERT INTO app.post_audience_pending (post_id, member_id)
SELECT post.id, pg_temp.id(post.author_label || ':pending_only')
FROM v_posts AS post WHERE post.audience IN ('list', 'picked');
INSERT INTO app.post_picks (post_id, member_id)
SELECT post.id, pg_temp.id(post.author_label || ':pending_only')
FROM v_posts AS post WHERE post.audience = 'picked';

-- Then stale_in unfollows and the author blocks blocked_in, with no clean-up of either (the
-- follows_ended trigger is switched off to stand for a clean-up that went wrong).
ALTER TABLE app.follows DISABLE TRIGGER follows_ended;
DELETE FROM app.follows AS follow
USING v_authors AS a
WHERE follow.follower_id = pg_temp.id(a.label || ':stale_in') AND follow.followed_id = pg_temp.id(a.label);
ALTER TABLE app.follows ENABLE TRIGGER follows_ended;
INSERT INTO app.block_pairs (a_id, b_id, blocker_id)
SELECT pg_temp.id(a.label), pg_temp.id(a.label || ':blocked_in'), pg_temp.id(a.label) FROM v_authors AS a
UNION ALL
SELECT pg_temp.id(a.label || ':blocked_in'), pg_temp.id(a.label), pg_temp.id(a.label) FROM v_authors AS a;

-- Every viewer of every post: the author, a guest, and each kind of member. A place a viewer added
-- is checked only against that viewer (and the author and a guest).
CREATE TEMP TABLE v_cases AS
SELECT post.*, author.account_status, author.is_private, viewer.who, viewer.viewer_id,
  k.kind, coalesce(k.viewer_follows, false) AS viewer_follows, coalesce(k.author_follows, false) AS author_follows,
  coalesce(k.in_snapshot, false) AS in_snapshot, coalesce(k.blocked, false) AS blocked
FROM v_posts AS post
JOIN v_authors AS author ON author.label = post.author_label
CROSS JOIN LATERAL (
  SELECT 'self' AS who, pg_temp.id(post.author_label) AS viewer_id, NULL::text AS kind
  UNION ALL SELECT 'guest', NULL, NULL
  UNION ALL
  SELECT 'member', pg_temp.id(post.author_label || ':' || k.kind), k.kind FROM v_kinds AS k
  WHERE post.place_kind <> 'pending_by_viewer' OR k.kind = post.viewer_kind
) AS viewer
LEFT JOIN v_kinds AS k ON k.kind = viewer.kind;

-- The model (§7.1, following-and-friends §3). Friends follow each other; a pending place shows to
-- its adder and the adder's unblocked friends.
ALTER TABLE v_cases ADD COLUMN expected boolean;
UPDATE v_cases SET expected = CASE
  WHEN who = 'self' THEN status <> 'deleted'
  WHEN status <> 'live' OR account_status <> 'active' THEN false
  WHEN who = 'guest' THEN audience = 'public' AND NOT is_private AND place_kind IN ('live', 'closed')
  WHEN blocked THEN false
  WHEN NOT (
    place_kind IN ('live', 'closed')
    OR (place_kind = 'pending_by_author' AND viewer_follows AND author_follows)
    OR place_kind = 'pending_by_viewer'
  ) THEN false
  WHEN audience = 'public' THEN NOT is_private OR viewer_follows
  WHEN audience = 'friends' THEN viewer_follows AND author_follows
  WHEN audience IN ('list', 'picked') THEN viewer_follows AND author_follows AND in_snapshot
  ELSE false
END;

-- 6 authors x (6 shared places x 30 posts x 10 viewers + 8 own places x 30 posts x 3 viewers).
SELECT is((SELECT count(*) FROM v_cases), 15120::bigint, 'the model covers every combination');
SELECT ok(
  (SELECT bool_and(seen AND hidden) FROM (
    SELECT bool_or(expected) AS seen, bool_or(NOT expected) AS hidden FROM v_cases
    WHERE kind IS DISTINCT FROM 'blocked_in' GROUP BY coalesce(kind, who)
  ) AS per_viewer),
  'every kind of viewer but the blocked one (twin: friend_in) has posts they can see and posts they can''t'
);
SELECT is(
  (SELECT count(*) FROM v_cases WHERE private.can_view(viewer_id, id) IS DISTINCT FROM expected),
  0::bigint,
  'can_view agrees with the model on every viewer and post'
);
SELECT diag(format('disagreement: %s', row(who, kind, account_status, is_private, place_kind, audience, status, expected)))
FROM (SELECT * FROM v_cases WHERE private.can_view(viewer_id, id) IS DISTINCT FROM expected LIMIT 10) AS wrong;

-- The rules an attacker would push on, stated on their own.
SELECT ok(
  NOT EXISTS (SELECT 1 FROM v_cases WHERE kind = 'pending_only' AND audience IN ('list', 'picked') AND private.can_view(viewer_id, id)),
  'waiting for a widening, or being picked before publish, grants nothing'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM v_cases WHERE kind = 'stale_in' AND audience IN ('list', 'picked', 'friends') AND private.can_view(viewer_id, id)),
  'a snapshot row left after an unfollow opens nothing'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM v_cases WHERE blocked AND private.can_view(viewer_id, id)),
  'a block hides everything, even with a friendship and a snapshot row left behind'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM v_cases WHERE who = 'guest' AND audience <> 'public' AND private.can_view(viewer_id, id)),
  'a guest sees public posts only'
);
SELECT ok(
  EXISTS (SELECT 1 FROM v_cases WHERE who = 'self' AND status = 'hidden' AND private.can_view(viewer_id, id))
    AND NOT EXISTS (SELECT 1 FROM v_cases WHERE who = 'self' AND status = 'deleted' AND private.can_view(viewer_id, id)),
  'the author sees their own hidden post but not a deleted one'
);

-- The public projection is exactly what a guest may see.
SELECT is(
  (SELECT count(*) FROM v_posts AS post
   WHERE EXISTS (SELECT 1 FROM private.public_posts AS public_post WHERE public_post.id = post.id)
     IS DISTINCT FROM private.can_view(NULL, post.id)),
  0::bigint,
  'the public projection holds exactly the posts can_view shows a guest'
);
SELECT is(
  (SELECT count(*) FROM private.public_posts AS public_post JOIN v_posts AS post ON post.id = public_post.id),
  2::bigint,
  'only the active public author''s live public posts at the live and closed places are public'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'private' AND table_name = 'public_posts'
      AND column_name IN ('publish_at', 'created_at', 'pending_text', 'client_id', 'pending_at', 'audience', 'list_id')
  ),
  'the projection carries no exact time, pending text, client ID or audience details (RV3-22)'
);

SELECT is(private.can_view(pg_temp.id('a1'), extensions.gen_random_uuid()), false, 'a missing post is not visible (false, not null)');
SELECT is(private.can_view(pg_temp.id('a1'), NULL), false, 'nor is no post at all');

-- Only the author's unblocked friends go in a snapshot, from the author's own lists.
CREATE TEMP TABLE v_scenario AS SELECT pg_temp.id('scenario:list') AS list_post, pg_temp.id('scenario:picked') AS picked_post;
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, list_id, status, publish_at, published_on, day_rank)
SELECT list_post, list_post, pg_temp.id('a1'), pg_temp.id('place:live'), 'list', pg_temp.id('a1:list'), 'live', now(), current_date, 1 FROM v_scenario
UNION ALL
SELECT picked_post, picked_post, pg_temp.id('a1'), pg_temp.id('place:live'), 'picked', NULL, 'live', now(), current_date, 2 FROM v_scenario;
SELECT set_config('now.bulk_mode', '', true);

SELECT throws_ok(
  format('INSERT INTO app.post_audience (post_id, member_id) VALUES (%L, %L)', (SELECT picked_post FROM v_scenario), pg_temp.id('a1:follower')),
  '23514', NULL, 'a one-way follower can''t be put in a snapshot'
);
SELECT throws_ok(
  format('INSERT INTO app.post_audience (post_id, member_id) VALUES (%L, %L)', (SELECT picked_post FROM v_scenario), pg_temp.id('a1:blocked_in')),
  '23514', NULL, 'nor can a friend the author has blocked'
);
SELECT throws_ok(
  format('INSERT INTO app.post_audience (post_id, member_id) VALUES (%L, %L)', (SELECT picked_post FROM v_scenario), pg_temp.id('a1')),
  '23514', NULL, 'nor the author themself'
);
SELECT throws_ok(
  format('INSERT INTO app.post_audience (post_id, member_id, source_list_id) VALUES (%L, %L, %L)',
    (SELECT list_post FROM v_scenario), pg_temp.id('a1:friend_out'), pg_temp.id('a2:list')),
  '23514', NULL, 'and a snapshot never comes from someone else''s list'
);
SELECT throws_ok(
  format('INSERT INTO app.post_audience (post_id, member_id, source_list_id) VALUES (%L, %L, %L)',
    (SELECT list_post FROM v_scenario), pg_temp.id('a1:friend_out'), pg_temp.id('a1:list')),
  '23514', NULL, 'nor from the author''s list for a friend who isn''t on it (NOW-SF-065)'
);

-- Taking someone off a list, or deleting the list, ends their access at once (FR-AUD-04, EC-92).
INSERT INTO app.audience_list_members (list_id, member_id)
VALUES (pg_temp.id('a1:list'), pg_temp.id('a1:friend_out')), (pg_temp.id('a1:list'), pg_temp.id('a1:pending_only'));
SELECT lives_ok(
  format('INSERT INTO app.post_audience (post_id, member_id, source_list_id) VALUES (%L, %L, %L), (%L, %L, %L), (%L, %L, NULL)',
    (SELECT list_post FROM v_scenario), pg_temp.id('a1:friend_out'), pg_temp.id('a1:list'),
    (SELECT list_post FROM v_scenario), pg_temp.id('a1:pending_only'), pg_temp.id('a1:list'),
    (SELECT picked_post FROM v_scenario), pg_temp.id('a1:pending_only')),
  'a friend from the author''s own list, or picked, goes in'
);
SELECT ok(
  private.can_view(pg_temp.id('a1:friend_out'), (SELECT list_post FROM v_scenario))
    AND private.can_view(pg_temp.id('a1:pending_only'), (SELECT list_post FROM v_scenario)),
  'both friends on the list see the list post'
);
DELETE FROM app.audience_list_members WHERE list_id = pg_temp.id('a1:list') AND member_id = pg_temp.id('a1:friend_out');
SELECT ok(
  NOT private.can_view(pg_temp.id('a1:friend_out'), (SELECT list_post FROM v_scenario)),
  'a friend taken off the list loses the post at once'
);
SELECT ok(
  private.can_view(pg_temp.id('a1:pending_only'), (SELECT list_post FROM v_scenario)),
  'while the friend still on the list keeps it'
);
DELETE FROM app.audience_lists WHERE id = pg_temp.id('a1:list');
SELECT ok(
  NOT private.can_view(pg_temp.id('a1:pending_only'), (SELECT list_post FROM v_scenario)),
  'deleting the list ends access to its posts'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.post_audience WHERE source_list_id = pg_temp.id('a1:list')),
  'and leaves no snapshot rows from it behind'
);
SELECT ok(
  private.can_view(pg_temp.id('a1:pending_only'), (SELECT picked_post FROM v_scenario)),
  'a picked post''s snapshot is untouched by a list being deleted'
);

-- Rows left from an earlier audience open nothing (NOW-SF-066): a2's list post moves to picks.
CREATE TEMP TABLE v_moved AS SELECT pg_temp.id('a2:' || pg_temp.id('place:live') || ':list:live') AS post_id;
SELECT ok(
  private.can_view(pg_temp.id('a2:friend_in'), (SELECT post_id FROM v_moved)),
  'a friend in a list post''s snapshot sees it'
);
UPDATE app.posts SET audience = 'picked', list_id = NULL WHERE id = (SELECT post_id FROM v_moved);
SELECT ok(
  NOT private.can_view(pg_temp.id('a2:friend_in'), (SELECT post_id FROM v_moved)),
  'but not once it is a picked post, though the old list row is still there'
);
INSERT INTO app.audience_lists (id, owner_id, name) VALUES (pg_temp.id('a2:list2'), pg_temp.id('a2'), 'Work');
UPDATE app.posts SET list_id = pg_temp.id('a2:list2') WHERE id = pg_temp.id('a2:' || pg_temp.id('place:closed') || ':list:live');
SELECT ok(
  NOT private.can_view(pg_temp.id('a2:friend_in'), pg_temp.id('a2:' || pg_temp.id('place:closed') || ':list:live')),
  'nor once the post goes to another list'
);

-- Deleting a list empties it on removed and deleted posts too (NOW-SF-075), and nothing else moves.
SELECT ok(
  (SELECT bool_and(list_id IS NULL) FROM app.posts
   WHERE author_id = pg_temp.id('a1') AND audience = 'list' AND status IN ('removed', 'deleted'))
    AND (SELECT count(*) FROM app.posts
         WHERE author_id = pg_temp.id('a1') AND audience = 'list' AND status IN ('removed', 'deleted')) > 0,
  'the list delete above went through, though some of its posts were removed or deleted'
);
SELECT throws_ok(
  format('UPDATE app.posts SET list_id = %L WHERE id = %L', pg_temp.id('a2:list2'),
    pg_temp.id('a2:' || pg_temp.id('place:live') || ':list:deleted')),
  '23514', NULL, 'but a deleted post still can''t be pointed at another list'
);

-- A follow ending, from either side, deletes every snapshot and waiting row between the two, so
-- following each other again opens no old post (FR-AUD-04, NOW-SF-064).
DELETE FROM app.follows WHERE follower_id = pg_temp.id('a1:pending_only') AND followed_id = pg_temp.id('a1');
DELETE FROM app.follows WHERE follower_id = pg_temp.id('a2') AND followed_id = pg_temp.id('a2:friend_in');
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM app.post_audience AS audience JOIN app.posts AS post ON post.id = audience.post_id
    WHERE (post.author_id, audience.member_id) IN ((pg_temp.id('a1'), pg_temp.id('a1:pending_only')), (pg_temp.id('a2'), pg_temp.id('a2:friend_in')))
  ) AND NOT EXISTS (
    SELECT 1 FROM app.post_audience_pending AS pending JOIN app.posts AS post ON post.id = pending.post_id
    WHERE post.author_id = pg_temp.id('a1') AND pending.member_id = pg_temp.id('a1:pending_only')
  ),
  'an unfollow by either of the two deletes their snapshot and waiting rows'
);
SELECT ok(
  EXISTS (SELECT 1 FROM app.post_audience AS audience JOIN app.posts AS post ON post.id = audience.post_id
          WHERE post.author_id = pg_temp.id('a2') AND audience.member_id = pg_temp.id('a2:blocked_in')),
  'and leaves other people''s rows alone'
);
INSERT INTO app.follows (follower_id, followed_id) VALUES
  (pg_temp.id('a1:pending_only'), pg_temp.id('a1')), (pg_temp.id('a2'), pg_temp.id('a2:friend_in'));
SELECT ok(
  NOT private.can_view(pg_temp.id('a1:pending_only'), (SELECT picked_post FROM v_scenario))
    AND NOT EXISTS (SELECT 1 FROM v_cases WHERE kind = 'friend_in' AND author_label = 'a2'
                    AND audience IN ('list', 'picked') AND private.can_view(viewer_id, id)),
  'following each other again opens no old list or picked post'
);

-- No way in for the API roles.
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['app.post_audience', 'app.post_audience_pending', 'private.public_posts']) AS t(name)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_table_privilege(r.role_name, t.name, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  ),
  'API roles have no rights on the snapshot tables or the public projection'
);
SELECT ok(
  (SELECT bool_and(relrowsecurity) FROM pg_class
   WHERE oid IN ('app.post_audience'::regclass, 'app.post_audience_pending'::regclass)),
  'row level security is on for both snapshot tables'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['private.can_view(uuid, uuid)', 'private.post_audience_check()', 'private.list_member_removed()']) AS f(signature)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_function_privilege(r.role_name, f.signature, 'EXECUTE')
  ),
  'no API role can call can_view, so nobody can ask what someone else may see'
);
SELECT ok(
  (SELECT reloptions @> ARRAY['security_invoker=true'] FROM pg_class WHERE oid = 'private.public_posts'::regclass),
  'the projection runs with the reader''s rights, so it is never a way past the posts table''s rules'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM pg_class
    WHERE oid IN ('app.posts'::regclass, 'app.post_audience'::regclass, 'app.members'::regclass, 'app.places'::regclass)
      AND relforcerowsecurity
  ),
  'row level security is not forced on the tables can_view reads, so the owner''s reads are never empty'
);
SELECT ok(
  EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname = 'app' AND indexname = 'posts_public_idx'),
  'public posts have their own index, newest first per place (EC-77)'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM v_cases WHERE kind = 'stranger' AND is_private AND private.can_view(viewer_id, id)),
  'a waiting follow request opens nothing on a private account'
);

SELECT * FROM finish();
ROLLBACK;
