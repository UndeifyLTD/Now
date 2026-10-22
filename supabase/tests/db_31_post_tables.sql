-- DB-31 post tables: random IDs (NFR-SEC-16), RV3-02's status rules, a published post's date and
-- rank fixed for good (FR-POST-08, NFR-PRIV-11), posts kept until deleted (FR-AUD-08), a post's
-- photos only its author's, the inbox naming the real author, and no way in for the API roles.
BEGIN;
SELECT plan(55);

-- These tests make posts live directly, as fixtures: bulk mode with no member signed in is the
-- one way past the publish-step guard besides publish_post (DB-34).
SELECT set_config('now.bulk_mode', 'on', true);

INSERT INTO auth.users (id, aud, role, phone)
VALUES
  ('00000000-0000-4000-8000-000000003101', 'authenticated', 'authenticated', '2348000003101'),
  ('00000000-0000-4000-8000-000000003102', 'authenticated', 'authenticated', '2348000003102'),
  ('00000000-0000-4000-8000-000000003103', 'authenticated', 'authenticated', '2348000003103');
INSERT INTO app.members (id, username)
VALUES
  ('00000000-0000-4000-8000-000000003101', 'db31_author'),
  ('00000000-0000-4000-8000-000000003102', 'db31_other'),
  ('00000000-0000-4000-8000-000000003103', 'db31_follower');
INSERT INTO app.places (id, name, category_id, geom, source, status)
VALUES
  ('00000000-0000-4000-8000-0000000031a1', 'DB-31 Grill', 'restaurant',
   extensions.ST_SetSRID(extensions.ST_MakePoint(3.47, 6.44), 4326), 'team', 'live'),
  ('00000000-0000-4000-8000-0000000031a2', 'DB-31 Grill Two', 'restaurant',
   extensions.ST_SetSRID(extensions.ST_MakePoint(3.48, 6.44), 4326), 'team', 'live');
INSERT INTO app.photos (id, owner_id)
VALUES
  ('00000000-0000-4000-8000-000000003151', '00000000-0000-4000-8000-000000003101'),
  ('00000000-0000-4000-8000-000000003152', '00000000-0000-4000-8000-000000003101'),
  ('00000000-0000-4000-8000-000000003153', '00000000-0000-4000-8000-000000003102');
INSERT INTO app.audience_lists (id, owner_id, name)
VALUES ('00000000-0000-4000-8000-000000003161', '00000000-0000-4000-8000-000000003101', 'Close friends');

-- A post by the author, with only the columns a test changes.
CREATE FUNCTION pg_temp.db31_post(p_id text, p_client text, p_extra text DEFAULT '') RETURNS text LANGUAGE sql AS $$
  SELECT format(
    'INSERT INTO app.posts (id, client_id, author_id, place_id, audience, publish_at%s) VALUES (%L, %L, %L, %L, %L, now() + interval ''1 hour''%s)',
    CASE WHEN p_extra = '' THEN '' ELSE ', ' || split_part(p_extra, '=', 1) END,
    '00000000-0000-4000-8000-0000000031' || p_id, '00000000-0000-4000-8000-0000000031' || p_client,
    '00000000-0000-4000-8000-000000003101', '00000000-0000-4000-8000-0000000031a1', 'public',
    CASE WHEN p_extra = '' THEN '' ELSE ', ' || split_part(p_extra, '=', 2) END
  );
$$;

-- Closed to the API roles.
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['app.posts', 'app.post_photos', 'app.likes', 'app.comments', 'app.feed_items']) AS t(name)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_table_privilege(r.role_name, t.name, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  ),
  'API roles have no rights on the post tables'
);
SELECT ok(
  (SELECT bool_and(relrowsecurity) FROM pg_class
   WHERE oid IN ('app.posts'::regclass, 'app.post_photos'::regclass, 'app.likes'::regclass,
                 'app.comments'::regclass, 'app.feed_items'::regclass)),
  'row level security is on for every post table'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['private.posts_guard()', 'private.post_photo_is_authors()', 'private.comments_guard()']) AS f(signature)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_function_privilege(r.role_name, f.signature, 'EXECUTE')
  ),
  'API roles can''t run the post triggers'' functions'
);

-- Random IDs (NFR-SEC-16).
INSERT INTO app.posts (client_id, author_id, place_id, audience, publish_at)
VALUES ('00000000-0000-4000-8000-0000000031c0', '00000000-0000-4000-8000-000000003101',
        '00000000-0000-4000-8000-0000000031a1', 'public', now());
SELECT is(
  (SELECT substr(id::text, 15, 1) FROM app.posts WHERE client_id = '00000000-0000-4000-8000-0000000031c0'),
  '4',
  'a post''s ID is a random (version 4) UUID, never a sequence'
);
SELECT is(
  (SELECT row(status, published_on, day_rank)::text FROM app.posts WHERE client_id = '00000000-0000-4000-8000-0000000031c0'),
  '(scheduled,,)',
  'a new post is scheduled, with no date or rank yet'
);

-- RV3-02: a date only once published.
SELECT throws_ok(
  pg_temp.db31_post('b1', 'c1', 'published_on, day_rank=current_date, 7'), '23514', NULL,
  'a scheduled post can''t have a date'
);
SELECT throws_ok(
  pg_temp.db31_post('b1', 'c1', 'status=''live'''), '23514', NULL, 'a live post must have a date'
);
SELECT throws_ok(
  pg_temp.db31_post('b1', 'c1', 'status, published_on=''live'', current_date'), '23514', NULL,
  'a date comes with a rank'
);
SELECT lives_ok(pg_temp.db31_post('b1', 'c1'), 'a scheduled post is fine');
SELECT lives_ok(
  $$UPDATE app.posts SET status = 'live', published_on = DATE '2026-10-22', day_rank = 7
    WHERE id = '00000000-0000-4000-8000-0000000031b1'$$,
  'publishing gives it a date and a rank'
);
SELECT throws_ok(
  $$UPDATE app.posts SET published_on = DATE '2026-10-23' WHERE id = '00000000-0000-4000-8000-0000000031b1'$$,
  '23514', NULL, 'a published post''s date never moves'
);
SELECT throws_ok(
  $$UPDATE app.posts SET day_rank = 8 WHERE id = '00000000-0000-4000-8000-0000000031b1'$$,
  '23514', NULL, 'nor its rank'
);
SELECT lives_ok(
  $$UPDATE app.posts SET status = 'hidden' WHERE id = '00000000-0000-4000-8000-0000000031b1'$$,
  'staff can hide a live post'
);
SELECT lives_ok(
  $$UPDATE app.posts SET status = 'live' WHERE id = '00000000-0000-4000-8000-0000000031b1'$$,
  'and keep it'
);
SELECT is(
  (SELECT row(published_on, day_rank)::text FROM app.posts WHERE id = '00000000-0000-4000-8000-0000000031b1'),
  '(2026-10-22,7)',
  'which returns it exactly as it was'
);
SELECT throws_ok(
  $$UPDATE app.posts SET status = 'scheduled' WHERE id = '00000000-0000-4000-8000-0000000031b1'$$,
  '23514', NULL, 'a published post can''t go back to before publishing'
);
SELECT throws_ok(
  $$UPDATE app.posts SET author_id = '00000000-0000-4000-8000-000000003102' WHERE id = '00000000-0000-4000-8000-0000000031b1'$$,
  '23514', NULL, 'a post''s author never changes'
);
SELECT throws_ok(
  $$UPDATE app.posts SET status = 'deleted' WHERE id = '00000000-0000-4000-8000-0000000031b1'$$,
  '23514', NULL, 'a deleted post records the date it was deleted'
);
SELECT lives_ok(
  $$UPDATE app.posts SET status = 'deleted', deleted_on = current_date WHERE id = '00000000-0000-4000-8000-0000000031b1'$$,
  'the author can delete it'
);
SELECT throws_ok(
  $$UPDATE app.posts SET status = 'live', deleted_on = NULL WHERE id = '00000000-0000-4000-8000-0000000031b1'$$,
  '23514', NULL, 'a deleted post stays deleted'
);
SELECT lives_ok(pg_temp.db31_post('b2', 'c2', 'status=''removed'''), 'a post can be removed before it was ever published');
SELECT throws_ok(
  $$UPDATE app.posts SET status = 'held' WHERE id = '00000000-0000-4000-8000-0000000031b2'$$,
  '23514', NULL, 'a removed post stays removed'
);
SELECT throws_ok(
  $$UPDATE app.posts SET text = 'Edited' WHERE id = '00000000-0000-4000-8000-0000000031b2'$$,
  '23514', NULL, 'and nothing else about it changes'
);
SELECT lives_ok(
  $$UPDATE app.posts SET place_id = '00000000-0000-4000-8000-0000000031a2' WHERE id = '00000000-0000-4000-8000-0000000031b2'$$,
  'except its place, when two places merge (DB-48)'
);

-- One post per client ID per author, so a retry never posts twice.
SELECT throws_ok(pg_temp.db31_post('b3', 'c1'), '23505', NULL, 'the same client ID twice is one post');
SELECT lives_ok(
  $$INSERT INTO app.posts (client_id, author_id, place_id, audience, publish_at)
    VALUES ('00000000-0000-4000-8000-0000000031c1', '00000000-0000-4000-8000-000000003102',
            '00000000-0000-4000-8000-0000000031a1', 'public', now())$$,
  'another member may use the same client ID'
);

-- Text, tags, audience and past visits.
SELECT throws_ok(pg_temp.db31_post('b3', 'c3', 'text=repeat(''a'', 501)'), '23514', NULL, 'text over 500 characters is refused');
SELECT throws_ok(
  pg_temp.db31_post('b3', 'c3', 'text=''Nice'' || chr(8203)'), '23514', NULL, 'text with hidden characters is refused'
);
SELECT lives_ok(
  pg_temp.db31_post('b3', 'c3', 'text=repeat(''a'', 499) || chr(10)'), 'text of 500 characters with a line break is fine'
);
SELECT throws_ok(pg_temp.db31_post('b4', 'c4', 'tags=ARRAY[''owambe'']'), '23514', NULL, 'an unknown tag is refused');
SELECT lives_ok(
  pg_temp.db31_post('b4', 'c4', 'tags=ARRAY[''chill'', ''parking'']'), 'vibe and practical tags are fine'
);
SELECT throws_ok(
  $$INSERT INTO app.posts (client_id, author_id, place_id, audience, publish_at)
    VALUES ('00000000-0000-4000-8000-0000000031c5', '00000000-0000-4000-8000-000000003101',
            '00000000-0000-4000-8000-0000000031a1', 'everyone', now())$$,
  '23514', NULL, 'an unknown audience is refused'
);
SELECT throws_ok(
  pg_temp.db31_post('b5', 'c5', 'list_id=''00000000-0000-4000-8000-000000003161'''), '23514', NULL,
  'a list goes only with a list audience'
);
SELECT lives_ok(
  $$INSERT INTO app.posts (id, client_id, author_id, place_id, audience, list_id, publish_at)
    VALUES ('00000000-0000-4000-8000-0000000031b5', '00000000-0000-4000-8000-0000000031c5',
            '00000000-0000-4000-8000-000000003101', '00000000-0000-4000-8000-0000000031a1', 'list',
            '00000000-0000-4000-8000-000000003161', now())$$,
  'a list post names its list'
);
DELETE FROM app.audience_lists WHERE id = '00000000-0000-4000-8000-000000003161';
SELECT is(
  (SELECT row(audience, list_id)::text FROM app.posts WHERE id = '00000000-0000-4000-8000-0000000031b5'),
  '(list,)',
  'deleting the list leaves the post a list post with no list (the snapshot decides)'
);
SELECT throws_ok(
  pg_temp.db31_post('b6', 'c6', 'pending_audience=''public'''), '23514', NULL, 'a waiting audience change needs its time'
);
SELECT throws_ok(
  pg_temp.db31_post('b6', 'c6', 'visited_month=DATE ''2026-09-15'''), '23514', NULL, 'a visited month is a month, not a day'
);
SELECT lives_ok(
  pg_temp.db31_post('b6', 'c6', 'visited_month=DATE ''2026-09-01'''), 'a past visit records its month'
);

-- Photos: only the author's, 1-5, each once, with the three-way location result.
SELECT lives_ok(
  $$INSERT INTO app.post_photos (post_id, photo_id, position, location_result)
    VALUES ('00000000-0000-4000-8000-0000000031b6', '00000000-0000-4000-8000-000000003151', 1, 'matches')$$,
  'the author''s photo goes on their post'
);
SELECT throws_ok(
  $$INSERT INTO app.post_photos (post_id, photo_id, position, location_result)
    VALUES ('00000000-0000-4000-8000-0000000031b6', '00000000-0000-4000-8000-000000003153', 2, 'matches')$$,
  '23514', NULL, 'another member''s photo never goes on it'
);
SELECT throws_ok(
  $$INSERT INTO app.post_photos (post_id, photo_id, position, location_result)
    VALUES ('00000000-0000-4000-8000-0000000031b6', '00000000-0000-4000-8000-000000003152', 6, 'matches')$$,
  '23514', NULL, 'at most 5 photos'
);
SELECT throws_ok(
  $$INSERT INTO app.post_photos (post_id, photo_id, position, location_result)
    VALUES ('00000000-0000-4000-8000-0000000031b4', '00000000-0000-4000-8000-000000003151', 1, 'matches')$$,
  '23505', NULL, 'a photo belongs to one post'
);
SELECT throws_ok(
  $$INSERT INTO app.post_photos (post_id, photo_id, position, location_result)
    VALUES ('00000000-0000-4000-8000-0000000031b6', '00000000-0000-4000-8000-000000003152', 2, '6.44,3.47')$$,
  '23514', NULL, 'only matches, far away or unknown, never a location'
);

-- Likes and comments.
SELECT lives_ok(
  $$INSERT INTO app.likes (post_id, member_id)
    VALUES ('00000000-0000-4000-8000-0000000031b6', '00000000-0000-4000-8000-000000003103')$$,
  'a member likes a post'
);
SELECT throws_ok(
  $$INSERT INTO app.likes (post_id, member_id)
    VALUES ('00000000-0000-4000-8000-0000000031b6', '00000000-0000-4000-8000-000000003103')$$,
  '23505', NULL, 'once'
);
SELECT throws_ok(
  $$INSERT INTO app.comments (post_id, author_id, text)
    VALUES ('00000000-0000-4000-8000-0000000031b6', '00000000-0000-4000-8000-000000003103', repeat('a', 301))$$,
  '23514', NULL, 'a comment over 300 characters is refused'
);
SELECT lives_ok(
  $$INSERT INTO app.comments (post_id, author_id, text)
    VALUES ('00000000-0000-4000-8000-0000000031b6', '00000000-0000-4000-8000-000000003103', repeat('a', 300))$$,
  'a comment of 300 characters is fine'
);
SELECT lives_ok(
  $$UPDATE app.comments SET status = 'deleted', deleted_on = current_date
    WHERE post_id = '00000000-0000-4000-8000-0000000031b6'$$,
  'a comment can be deleted'
);
SELECT throws_ok(
  $$UPDATE app.comments SET status = 'live', deleted_on = NULL WHERE post_id = '00000000-0000-4000-8000-0000000031b6'$$,
  '23514', NULL, 'a deleted comment stays deleted'
);

-- The inbox names the post's real author.
UPDATE app.posts SET status = 'live', published_on = DATE '2026-10-22', day_rank = 3
WHERE id = '00000000-0000-4000-8000-0000000031b6';
SELECT lives_ok(
  $$INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
    VALUES ('00000000-0000-4000-8000-000000003103', '00000000-0000-4000-8000-0000000031b6',
            '00000000-0000-4000-8000-000000003101', DATE '2026-10-22', 3)$$,
  'a follower gets an inbox row'
);
SELECT throws_ok(
  $$INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
    VALUES ('00000000-0000-4000-8000-000000003102', '00000000-0000-4000-8000-0000000031b6',
            '00000000-0000-4000-8000-000000003103', DATE '2026-10-22', 3)$$,
  '23503', NULL, 'an inbox row can''t name someone else as the author'
);
SELECT throws_ok(
  $$INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
    VALUES ('00000000-0000-4000-8000-000000003102', '00000000-0000-4000-8000-0000000031b6',
            '00000000-0000-4000-8000-000000003101', DATE '2026-10-23', 3)$$,
  '23503', NULL, 'nor a date or rank other than the post''s'
);
SELECT throws_ok(
  $$INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
    VALUES ('00000000-0000-4000-8000-000000003101', '00000000-0000-4000-8000-0000000031b6',
            '00000000-0000-4000-8000-000000003101', DATE '2026-10-22', 3)$$,
  '23514', NULL, 'no inbox row for the author''s own post'
);

-- Erasing a post (DB-35's purge) takes everything hanging off it.
DELETE FROM app.posts WHERE id = '00000000-0000-4000-8000-0000000031b6';
SELECT is(
  (SELECT (SELECT count(*) FROM app.post_photos WHERE post_id = '00000000-0000-4000-8000-0000000031b6')
        + (SELECT count(*) FROM app.likes WHERE post_id = '00000000-0000-4000-8000-0000000031b6')
        + (SELECT count(*) FROM app.comments WHERE post_id = '00000000-0000-4000-8000-0000000031b6')
        + (SELECT count(*) FROM app.feed_items WHERE post_id = '00000000-0000-4000-8000-0000000031b6')),
  0::bigint,
  'erasing a post erases its photo links, likes, comments and inbox rows'
);
SELECT is(
  (SELECT status FROM app.photos WHERE id = '00000000-0000-4000-8000-000000003151'), 'ticketed',
  'the photo row itself stays for the photo clean-up (DB-35, DB-51)'
);

SELECT * FROM finish();
ROLLBACK;
