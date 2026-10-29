-- DB-39 likes and comments: only on live posts the member can see (FR-FEED-03), a like counting
-- in public only if the post was public when liked (NOW-SF-168), comments held for risky words
-- (FR-POST-06), retries never commenting twice, the commenter's edits and deletions and the
-- poster's deletions and comments switch (FR-FEED-04, 05), likes and comments on list posts seen
-- only by the author and the person who made them (EC-02), blocks, the founders' switches, and the
-- 30-day erasure of deleted comments.
BEGIN;
SELECT plan(60);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'comments_enabled';
UPDATE app.rate_limits SET max_count = 1000 WHERE action IN ('likes', 'comments', 'reactions_read');
INSERT INTO app.risky_terms (term) VALUES ('db39word');

-- 01 the author. 02 a friend on the author's list. 03 a friend not on it. 04 a member who only
-- follows the author. 05 banned. 06 paused from posting. 07 blocked with 04.
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000390' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000390' || lpad(n::text, 2, '0')
FROM generate_series(1, 7) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000391' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000390' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 7) AS n;
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username, status)
SELECT ('00000000-0000-4000-8000-0000000390' || lpad(n::text, 2, '0'))::uuid, 'db39_' || n,
       CASE WHEN n = 5 THEN 'banned' ELSE 'active' END
FROM generate_series(1, 7) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version, posting_paused_until)
SELECT id, true, 1, CASE WHEN username = 'db39_6' THEN now() + interval '3 days' END
FROM app.members WHERE username LIKE 'db39_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000390' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.as_member(p_n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.headers', '', true),
         set_config('request.jwt.claims', json_build_object(
           'sub', pg_temp.m(p_n), 'session_id', ('00000000-0000-4000-8000-0000000391' || lpad(p_n::text, 2, '0'))::uuid, 'role', 'authenticated'
         )::text, true);
$$;
CREATE FUNCTION pg_temp.post(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000003c' || lpad(p_n::text, 4, '0'))::uuid;
$$;

INSERT INTO app.follows (follower_id, followed_id) VALUES
  (pg_temp.m(1), pg_temp.m(2)), (pg_temp.m(2), pg_temp.m(1)),
  (pg_temp.m(1), pg_temp.m(3)), (pg_temp.m(3), pg_temp.m(1)),
  (pg_temp.m(4), pg_temp.m(1)), (pg_temp.m(6), pg_temp.m(1)), (pg_temp.m(7), pg_temp.m(1));
INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
  (pg_temp.m(4), pg_temp.m(7), pg_temp.m(4)), (pg_temp.m(7), pg_temp.m(4), pg_temp.m(4));
INSERT INTO app.audience_lists (id, owner_id, name) VALUES ('00000000-0000-4000-8000-0000000039a1', pg_temp.m(1), 'Close');
INSERT INTO app.audience_list_members (list_id, member_id) VALUES ('00000000-0000-4000-8000-0000000039a1', pg_temp.m(2));
INSERT INTO app.places (id, name, category_id, geom, source, status) VALUES
  ('00000000-0000-4000-8000-0000000039d1', 'Comment spot', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.400, 6.440), 4326), 'team', 'live');

-- 1 public, 2 list, 3 friends, 4 public and still scheduled, 5 public with comments off.
SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (id, client_id, author_id, place_id, text, audience, list_id, status, publish_at, published_on, day_rank, comments_off)
VALUES
  (pg_temp.post(1), gen_random_uuid(), pg_temp.m(1), '00000000-0000-4000-8000-0000000039d1', 'public', 'public', NULL, 'live', now() - interval '2 hours', current_date, 1, false),
  (pg_temp.post(2), gen_random_uuid(), pg_temp.m(1), '00000000-0000-4000-8000-0000000039d1', 'list', 'list', '00000000-0000-4000-8000-0000000039a1', 'live', now() - interval '2 hours', current_date, 2, false),
  (pg_temp.post(3), gen_random_uuid(), pg_temp.m(1), '00000000-0000-4000-8000-0000000039d1', 'friends', 'friends', NULL, 'live', now() - interval '2 hours', current_date, 3, false),
  (pg_temp.post(5), gen_random_uuid(), pg_temp.m(1), '00000000-0000-4000-8000-0000000039d1', 'quiet', 'public', NULL, 'live', now() - interval '2 hours', current_date, 5, true);
INSERT INTO app.posts (id, client_id, author_id, place_id, text, audience, status, publish_at)
VALUES (pg_temp.post(4), gen_random_uuid(), pg_temp.m(1), '00000000-0000-4000-8000-0000000039d1', 'later', 'public', 'scheduled', now() + interval '1 hour');
SELECT set_config('now.bulk_mode', '', true);
INSERT INTO app.post_audience (post_id, member_id, source_list_id)
VALUES (pg_temp.post(2), pg_temp.m(2), '00000000-0000-4000-8000-0000000039a1');

SELECT ok(
  NOT has_function_privilege('anon', 'api.like(uuid)', 'EXECUTE')
    AND NOT has_function_privilege('anon', 'api.get_reactions(uuid, text)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'private.set_comment_state(uuid, text)', 'EXECUTE')
    AND NOT has_table_privilege('authenticated', 'app.comments', 'SELECT'),
  'guests can''t react, members can''t call the staff helper, and nobody reads the tables directly'
);

-- Likes.
SELECT pg_temp.as_member(4);
SELECT is(api.like(pg_temp.post(1)) ->> 'status', 'liked', 'a follower likes a public post');
SELECT is(api.like(pg_temp.post(1)) ->> 'status', 'liked', 'liking twice is the same as once');
SELECT is((SELECT count(*) FROM app.likes WHERE post_id = pg_temp.post(1)), 1::bigint, 'one like');
SELECT ok(
  (SELECT counts_in_public FROM app.likes WHERE post_id = pg_temp.post(1) AND member_id = pg_temp.m(4)),
  'a like on a public post counts in public'
);
SELECT is(
  (SELECT count(*) FROM app.notifications WHERE member_id = pg_temp.m(1) AND type = 'like' AND ref = pg_temp.post(1) AND actor_id = pg_temp.m(4)),
  1::bigint, 'the author is told once'
);
SELECT throws_ok(format('SELECT api.like(%L)', pg_temp.post(3)), 'PT404', NULL, 'a friends post a follower can''t see is not found');
SELECT throws_ok(format('SELECT api.like(%L)', pg_temp.post(4)), 'PT404', NULL, 'nor is a post that isn''t live yet');
SELECT throws_ok('SELECT api.like(NULL)', 'PT400', NULL, 'no post is a bad request');
SELECT pg_temp.as_member(2);
SELECT is(api.like(pg_temp.post(2)) ->> 'status', 'liked', 'a friend on the list likes the list post');
SELECT ok(
  NOT (SELECT counts_in_public FROM app.likes WHERE post_id = pg_temp.post(2) AND member_id = pg_temp.m(2)),
  'and that like never counts in public, even if the post is widened later'
);
SELECT pg_temp.as_member(3);
SELECT throws_ok(format('SELECT api.like(%L)', pg_temp.post(2)), 'PT404', NULL, 'a friend not on the list can''t like it');
SELECT is(api.like(pg_temp.post(3)) ->> 'status', 'liked', 'but can like the friends post');
SELECT pg_temp.as_member(4);
SELECT is(api.unlike(pg_temp.post(1)) ->> 'status', 'unliked', 'a like can be taken back');
SELECT is(api.unlike(pg_temp.post(1)) ->> 'status', 'unliked', 'taking it back twice is the same');
SELECT api.like(pg_temp.post(1));

-- Comments.
SELECT pg_temp.as_member(4);
CREATE TEMP TABLE db39_c1 AS SELECT api.comment(pg_temp.post(1), '00000000-0000-4000-8000-0000000039c1', '  Lovely place  ') AS r;
SELECT is((SELECT r ->> 'status' FROM db39_c1), 'live', 'a clean comment is live');
SELECT is(
  (SELECT text FROM app.comments WHERE id = (SELECT (r ->> 'comment')::uuid FROM db39_c1)), 'Lovely place', 'trimmed'
);
SELECT is(
  api.comment(pg_temp.post(1), '00000000-0000-4000-8000-0000000039c1', 'Lovely place') - 'duplicate',
  (SELECT r FROM db39_c1), 'a retry returns the first comment'
);
SELECT is(
  (SELECT count(*) FROM app.notifications WHERE member_id = pg_temp.m(1) AND type = 'comment'),
  1::bigint, 'and the author is told once'
);
CREATE TEMP TABLE db39_held AS SELECT api.comment(pg_temp.post(1), '00000000-0000-4000-8000-0000000039c2', 'This is DB39WORD stuff') AS r;
SELECT is((SELECT r ->> 'status' FROM db39_held), 'held', 'risky words hold a comment');
SELECT is(
  (SELECT count(*) FROM app.notifications WHERE member_id = pg_temp.m(1) AND type = 'comment'),
  1::bigint, 'and nobody is told about a held comment'
);
SELECT is(
  api.comment(pg_temp.post(1), '00000000-0000-4000-8000-0000000039c3', repeat('a', 301)) ->> 'status', 'text_invalid',
  'over 300 characters is refused'
);
SELECT is(api.comment(pg_temp.post(1), '00000000-0000-4000-8000-0000000039c4', '   ') ->> 'status', 'text_invalid', 'as is empty text');
SELECT is(api.comment(pg_temp.post(5), '00000000-0000-4000-8000-0000000039c5', 'Hi') ->> 'status', 'comments_off', 'no comments where the poster turned them off');
SELECT throws_ok(
  format('SELECT api.comment(%L, %L, %L)', pg_temp.post(3), '00000000-0000-4000-8000-0000000039c6', 'Hi'), 'PT404', NULL,
  'no comments on a post the member can''t see'
);
SELECT pg_temp.as_member(6);
SELECT is(
  api.comment(pg_temp.post(1), '00000000-0000-4000-8000-0000000039c7', 'Hi') ->> 'status', 'posting_paused',
  'a member paused from posting can''t comment'
);
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'comments_enabled';
SELECT pg_temp.as_member(4);
SELECT is(
  api.comment(pg_temp.post(1), '00000000-0000-4000-8000-0000000039c8', 'Hi') ->> 'status', 'comments_paused',
  'the founders'' switch stops comments'
);
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'comments_enabled';

-- Comments on the list post: only the author and the writer see them (EC-02).
SELECT pg_temp.as_member(2);
CREATE TEMP TABLE db39_lc AS SELECT api.comment(pg_temp.post(2), '00000000-0000-4000-8000-0000000039c9', 'Was fun') AS r;
SELECT pg_temp.as_member(1);
SELECT api.comment(pg_temp.post(2), '00000000-0000-4000-8000-0000000039ca', 'Glad you came');
SELECT is(
  (SELECT row(r ->> 'likes', r ->> 'comments', jsonb_array_length(r -> 'items'))::text FROM api.get_reactions(pg_temp.post(2), NULL) AS r),
  '(1,2,2)', 'the author sees every like and comment on their list post'
);
SELECT pg_temp.as_member(2);
SELECT is(
  (SELECT row(r ->> 'liked', r -> 'likes', r ->> 'comments', r -> 'items' -> 0 ->> 'text')::text FROM api.get_reactions(pg_temp.post(2), NULL) AS r),
  '(true,null,1,"Was fun")', 'someone on the list sees only their own like and comment, and no like count'
);

-- Reading a public post's comments: blocks, held comments and banned writers.
SELECT pg_temp.as_member(7);
SELECT api.comment(pg_temp.post(1), '00000000-0000-4000-8000-0000000039cb', 'From the blocked one');
INSERT INTO app.comments (post_id, author_id, text) VALUES (pg_temp.post(1), pg_temp.m(5), 'From a banned account');
SELECT pg_temp.as_member(4);
CREATE TEMP TABLE db39_r4 AS SELECT api.get_reactions(pg_temp.post(1), NULL) AS r;
SELECT is(
  (SELECT array_agg(item ->> 'text' ORDER BY item ->> 'text') FROM db39_r4, jsonb_array_elements(r -> 'items') AS item),
  ARRAY['Lovely place', 'This is DB39WORD stuff'],
  'a member sees their own held comment, but not a blocked or banned writer''s'
);
SELECT ok(
  (SELECT bool_and((item ->> 'held')::boolean = (item ->> 'text' LIKE '%DB39WORD%') AND (item ->> 'mine')::boolean AND item ? 'on' AND NOT item ? 'created_at')
   FROM db39_r4, jsonb_array_elements(r -> 'items') AS item),
  'their own comments say whether they are held, with a day and never a time'
);
SELECT is((SELECT row(r ->> 'liked', r ->> 'likes', r ->> 'comments')::text FROM db39_r4), '(true,1,1)', 'with the like state and counts');
SELECT pg_temp.as_member(3);
SELECT is(
  (SELECT row(jsonb_array_length(r -> 'items'), r -> 'items' -> 0 ? 'held', r -> 'items' -> 0 ->> 'can_delete')::text FROM api.get_reactions(pg_temp.post(1), NULL) AS r),
  '(2,f,false)', 'another member sees the live comments only, without the held flags, and can''t delete them'
);
SELECT pg_temp.as_member(4);
SELECT throws_ok(format('SELECT api.get_reactions(%L, NULL)', pg_temp.post(3)), 'PT404', NULL, 'no reactions from a post the member can''t see');

-- The feeds carry the same summary.
SELECT is(
  private.feed_item(pg_temp.m(2), pg_temp.post(2)) -> 'reactions',
  '{"liked": true, "likes": null, "comments": 1}'::jsonb, 'feed items carry the viewer''s own reaction summary'
);
SELECT is(
  private.feed_item(NULL, pg_temp.post(1)) -> 'reactions',
  '{"liked": false, "likes": 1, "comments": 2}'::jsonb, 'a guest sees public counts: no held or banned writer''s comment'
);
-- A block that landed while its writer was commenting (NOW-SF-172): the comment stays live, but
-- nobody else is shown it.
INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
  (pg_temp.m(1), pg_temp.m(7), pg_temp.m(1)), (pg_temp.m(7), pg_temp.m(1), pg_temp.m(1));
SELECT pg_temp.as_member(3);
SELECT is(
  (SELECT row(r ->> 'comments', jsonb_array_length(r -> 'items'), r -> 'items' -> 0 ->> 'text')::text FROM api.get_reactions(pg_temp.post(1), NULL) AS r),
  '(1,1,"Lovely place")', 'a comment by someone the author blocks is shown to nobody else, in the list or the count'
);
SELECT ok(
  NOT private.comment_shown(pg_temp.m(3), pg_temp.m(2), 'live', false, pg_temp.m(1), 'picked')
    AND private.comment_shown(pg_temp.m(1), pg_temp.m(2), 'live', false, pg_temp.m(1), 'picked'),
  'on a picked post, as on a list post, only the author sees others'' comments'
);
SELECT pg_temp.as_member(1);

-- Widening the list post later never shows its likes or comments to anyone new (EC-02).
UPDATE app.posts SET audience = 'friends', list_id = NULL WHERE id = pg_temp.post(2);
SELECT pg_temp.as_member(3);
SELECT is(
  (SELECT row(r ->> 'likes', r ->> 'comments', jsonb_array_length(r -> 'items'))::text FROM api.get_reactions(pg_temp.post(2), NULL) AS r),
  '(0,0,0)', 'after a widening, a friend sees none of the likes or comments made while it was a list post'
);
SELECT pg_temp.as_member(1);
SELECT is(
  (SELECT row(r ->> 'likes', r ->> 'comments')::text FROM api.get_reactions(pg_temp.post(2), NULL) AS r),
  '(1,2)', 'the author still sees them all'
);
SELECT pg_temp.as_member(4);

-- Editing.
SELECT is(
  api.update_comment((SELECT (r ->> 'comment')::uuid FROM db39_c1), 'Lovely place, great suya') ->> 'status', 'saved',
  'a commenter edits their own comment'
);
SELECT is(
  api.update_comment((SELECT (r ->> 'comment')::uuid FROM db39_c1), 'Actually db39word') ->> 'status', 'edit_held',
  'a risky edit is held'
);
SELECT is(
  (SELECT row(text, pending_text, status)::text FROM app.comments WHERE id = (SELECT (r ->> 'comment')::uuid FROM db39_c1)),
  '("Lovely place, great suya","Actually db39word",live)', 'and the old text stays up'
);
SELECT is(
  api.update_comment((SELECT (r ->> 'comment')::uuid FROM db39_held), 'Now clean') ->> 'status', 'held',
  'a held comment can''t be edited out of review'
);
SELECT pg_temp.as_member(3);
SELECT throws_ok(
  format('SELECT api.update_comment(%L, %L)', (SELECT (r ->> 'comment')::uuid FROM db39_c1), 'Mine now'), 'PT404', NULL,
  'nobody edits someone else''s comment'
);
SELECT throws_ok(
  format('SELECT api.delete_comment(%L)', (SELECT (r ->> 'comment')::uuid FROM db39_c1)), 'PT404', NULL,
  'or deletes it'
);

-- Deleting and the poster's switch.
SELECT pg_temp.as_member(1);
SELECT is(api.delete_comment((SELECT (r ->> 'comment')::uuid FROM db39_c1)) ->> 'status', 'deleted', 'the poster deletes a comment on their post');
SELECT ok(
  (SELECT status = 'deleted' AND deleted_on IS NOT NULL AND pending_text IS NULL FROM app.comments WHERE id = (SELECT (r ->> 'comment')::uuid FROM db39_c1))
    AND EXISTS (SELECT 1 FROM app.revocation_log WHERE kind = 'comment_deleted' AND ids = ARRAY[(SELECT (r ->> 'comment')::uuid FROM db39_c1)]),
  'it is deleted, its held edit dropped, and the deletion logged'
);
SELECT pg_temp.as_member(4);
SELECT is(api.delete_comment((SELECT (r ->> 'comment')::uuid FROM db39_held)) ->> 'status', 'deleted', 'a commenter deletes their own held comment');
SELECT pg_temp.as_member(1);
SELECT is(api.set_comments_off(pg_temp.post(1), true) ->> 'comments_off', 'true', 'the poster turns comments off');
SELECT pg_temp.as_member(3);
SELECT is(api.comment(pg_temp.post(1), '00000000-0000-4000-8000-0000000039cc', 'Hi') ->> 'status', 'comments_off', 'and nobody can comment');
SELECT throws_ok(format('SELECT api.set_comments_off(%L, false)', pg_temp.post(1)), 'PT404', NULL, 'only the poster can switch them');

-- Paging: oldest first, 50 a page, the cursor bound to the member and the post.
INSERT INTO app.comments (post_id, author_id, text, created_at)
SELECT pg_temp.post(3), pg_temp.m(1), 'page ' || n, now() - interval '1 day' + (n || ' minutes')::interval FROM generate_series(1, 55) AS n;
CREATE TEMP TABLE db39_p1 AS SELECT api.get_reactions(pg_temp.post(3), NULL) AS r;
SELECT is(
  (SELECT row(jsonb_array_length(r -> 'items'), r -> 'items' -> 0 ->> 'text', r ->> 'next' IS NOT NULL)::text FROM db39_p1),
  '(50,"page 1",t)', 'the first page has the 50 oldest and a cursor'
);
SELECT is(
  (SELECT jsonb_array_length(r -> 'items') FROM api.get_reactions(pg_temp.post(3), (SELECT r ->> 'next' FROM db39_p1)) AS r),
  5, 'the second page has the rest'
);
SELECT throws_ok(
  format('SELECT api.get_reactions(%L, %L)', pg_temp.post(1), (SELECT r ->> 'next' FROM db39_p1)), 'PT400', NULL,
  'a cursor works only for its own post'
);

-- Staff release and hide (for DB-61), and the erasure.
INSERT INTO app.comments (id, post_id, author_id, text, status)
VALUES ('00000000-0000-4000-8000-0000000039e1', pg_temp.post(3), pg_temp.m(3), 'Held for review', 'held');
SELECT is(private.set_comment_state('00000000-0000-4000-8000-0000000039e1', 'release'), 'live', 'staff release a held comment');
SELECT ok(
  EXISTS (SELECT 1 FROM app.notifications WHERE member_id = pg_temp.m(1) AND type = 'comment' AND ref = '00000000-0000-4000-8000-0000000039e1'),
  'and the author is told then'
);
SELECT throws_ok(
  $$SELECT private.set_comment_state('00000000-0000-4000-8000-0000000039e1', 'release')$$, 'PT400', NULL,
  'a live comment can''t be released again'
);
-- Back-date the two deletions; the guard keeps a deleted comment's date, so it is off for this.
ALTER TABLE app.comments DISABLE TRIGGER comments_guard;
UPDATE app.comments SET deleted_on = current_date - 31
WHERE id IN ((SELECT (r ->> 'comment')::uuid FROM db39_c1), (SELECT (r ->> 'comment')::uuid FROM db39_held));
ALTER TABLE app.comments ENABLE TRIGGER comments_guard;
INSERT INTO app.moderation_items (source, kind, ref, due_at, legal_hold)
VALUES ('report', 'comment', (SELECT (r ->> 'comment')::uuid FROM db39_held), now(), true);
SELECT is(private.purge_deleted_comments(), 1, 'comments deleted over 30 days ago are erased');
SELECT ok(
  EXISTS (SELECT 1 FROM app.comments WHERE id = (SELECT (r ->> 'comment')::uuid FROM db39_held)),
  'unless under legal hold'
);

SELECT * FROM finish();
ROLLBACK;
