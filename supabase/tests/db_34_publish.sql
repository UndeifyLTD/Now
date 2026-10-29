-- DB-34 the one publish step: no other way to make a post live (EC-76, NFR-REL-08), a Lagos date
-- and a random rank, the rating activated, inbox rows only for followers allowed to see the post,
-- holds with their reason (RV3-17), each due post on its own, and "Post now" at once.
BEGIN;
SELECT plan(33);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'create_post';

-- 3501 posts. 3502 is a friend, 3503 a follower, 3504 a follower 3501 blocked, 3505 a banned
-- follower, 3506 another author.
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-00000000350' || n)::uuid, 'authenticated', 'authenticated', '234800000350' || n
FROM generate_series(1, 6) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
VALUES ('00000000-0000-4000-8000-0000000035a1', '00000000-0000-4000-8000-000000003501', now());
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-00000000350' || n)::uuid, 'db35pub_' || n FROM generate_series(1, 6) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
VALUES ('00000000-0000-4000-8000-000000003501', true, 1);
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-00000000350' || p_n)::uuid;
$$;
CREATE FUNCTION pg_temp.p(p_n text) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000035c' || p_n)::uuid;
$$;
INSERT INTO app.follows (follower_id, followed_id)
VALUES (pg_temp.m(2), pg_temp.m(1)), (pg_temp.m(1), pg_temp.m(2)), (pg_temp.m(3), pg_temp.m(1)),
       (pg_temp.m(4), pg_temp.m(1)), (pg_temp.m(5), pg_temp.m(1));
INSERT INTO app.block_pairs (a_id, b_id, blocker_id)
VALUES (pg_temp.m(1), pg_temp.m(4), pg_temp.m(1)), (pg_temp.m(4), pg_temp.m(1), pg_temp.m(1));
UPDATE app.members SET status = 'banned' WHERE id = pg_temp.m(5);
INSERT INTO app.places (id, name, category_id, geom, source, status)
VALUES ('00000000-0000-4000-8000-0000000035b1', 'Publish Place', 'restaurant',
        extensions.ST_SetSRID(extensions.ST_MakePoint(3.47, 6.44), 4326), 'team', 'live');
INSERT INTO app.audience_lists (id, owner_id, name)
VALUES ('00000000-0000-4000-8000-0000000035d1', pg_temp.m(1), 'Soon gone');
INSERT INTO app.photos (id, owner_id)
VALUES ('00000000-0000-4000-8000-0000000035f1', pg_temp.m(1));

-- A post by 3501 (or p_author), due a minute ago unless p_due is false.
CREATE FUNCTION pg_temp.post(
  p_n text, p_audience text DEFAULT 'public', p_status text DEFAULT 'scheduled', p_due boolean DEFAULT true,
  p_author int DEFAULT 1, p_list uuid DEFAULT NULL
) RETURNS uuid LANGUAGE sql AS $$
  INSERT INTO app.posts (id, client_id, author_id, place_id, audience, list_id, status, held_reason, publish_at)
  VALUES (pg_temp.p(p_n), pg_temp.p(p_n), pg_temp.m(p_author), '00000000-0000-4000-8000-0000000035b1', p_audience, p_list,
          p_status, CASE WHEN p_status = 'held' THEN 'risky_words' END,
          CASE WHEN p_due THEN now() - interval '1 minute' ELSE now() + interval '1 hour' END)
  RETURNING id;
$$;
CREATE FUNCTION pg_temp.inbox(p_n text) RETURNS uuid[] LANGUAGE sql AS $$
  SELECT COALESCE(array_agg(member_id ORDER BY member_id), '{}') FROM app.feed_items WHERE post_id = pg_temp.p(p_n);
$$;

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['private.publish_post(uuid)', 'private.publish_due_posts()', 'private.hold_post(uuid,text)',
                      'private.may_go_live(uuid)', 'private.posts_go_live_guard()']) AS f(signature)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_function_privilege(r.role_name, f.signature, 'EXECUTE')
  ),
  'API roles can''t run the publish step'
);

-- No other way to make a post live.
SELECT pg_temp.post('1');
SELECT throws_ok(
  format('UPDATE app.posts SET status = %L, published_on = current_date, day_rank = 1 WHERE id = %L', 'live', pg_temp.p('1')),
  '23514', NULL, 'a post can''t be made live by hand'
);
SELECT throws_ok(
  format($$INSERT INTO app.posts (client_id, author_id, place_id, audience, status, publish_at, published_on, day_rank)
           VALUES (%L, %L, %L, 'public', 'live', now(), current_date, 1)$$,
         pg_temp.p('e'), pg_temp.m(1), '00000000-0000-4000-8000-0000000035b1'),
  '23514', NULL, 'nor written live'
);
SELECT set_config('request.jwt.claims', json_build_object('sub', pg_temp.m(1), 'role', 'authenticated')::text, true);
SELECT set_config('now.bulk_mode', 'on', true);
SELECT throws_ok(
  format('UPDATE app.posts SET status = %L, published_on = current_date, day_rank = 1 WHERE id = %L', 'live', pg_temp.p('1')),
  '23514', NULL, 'bulk mode never helps a signed-in member'
);
SELECT set_config('now.bulk_mode', '', true);
SELECT set_config('request.jwt.claims', '', true);

-- Publishing a public post.
SELECT private.take_rating(pg_temp.m(1), '00000000-0000-4000-8000-0000000035b1', 'worth_it', NULL, 'post', pg_temp.p('1'));
SELECT is(private.publish_post(pg_temp.p('1')), 'live', 'the publish step makes a post live');
SELECT ok(
  (SELECT status = 'live' AND published_on = private.lagos_date() AND day_rank IS NOT NULL AND held_reason IS NULL
   FROM app.posts WHERE id = pg_temp.p('1')),
  'with today''s Lagos date and a random rank'
);
SELECT is(
  (SELECT status FROM app.ratings WHERE source_id = pg_temp.p('1')), 'active', 'and its rating is active'
);
SELECT is(
  pg_temp.inbox('1'), ARRAY[pg_temp.m(2), pg_temp.m(3)],
  'inbox rows for active followers: not a blocked one, a banned one or the author'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM app.feed_items AS item JOIN app.posts AS post ON post.id = item.post_id
    WHERE item.post_id = pg_temp.p('1')
      AND (item.published_on, item.day_rank, item.author_id) IS DISTINCT FROM (post.published_on, post.day_rank, post.author_id)
  ),
  'each with the post''s author, date and rank'
);
SELECT throws_ok(
  format('SELECT private.publish_post(%L)', pg_temp.p('1')), 'PT400', NULL, 'a live post is never published again'
);

-- Audiences.
SELECT pg_temp.post('2', 'friends');
SELECT is(private.publish_post(pg_temp.p('2')), 'live', 'a friends post goes live');
SELECT is(pg_temp.inbox('2'), ARRAY[pg_temp.m(2)], 'into friends'' inboxes only');
SELECT pg_temp.post('3', 'only_me');
SELECT private.publish_post(pg_temp.p('3'));
SELECT is(pg_temp.inbox('3'), '{}'::uuid[], 'an Only me post reaches no inbox');

-- Posts that can't go out.
SELECT pg_temp.post('4');
UPDATE app.posts SET status = 'deleted', deleted_on = current_date WHERE id = pg_temp.p('4');
SELECT throws_ok(
  format('SELECT private.publish_post(%L)', pg_temp.p('4')), 'PT400', NULL, 'a post deleted during the wait never comes back'
);
SELECT pg_temp.post('5', p_author => 6);
UPDATE app.members SET status = 'banned' WHERE id = pg_temp.m(6);
SELECT is(private.publish_post(pg_temp.p('5')), 'held', 'an author banned during the wait is held, not published');
SELECT is((SELECT held_reason FROM app.posts WHERE id = pg_temp.p('5')), 'author_inactive', 'with the reason');
SELECT pg_temp.post('6', 'list', p_list => '00000000-0000-4000-8000-0000000035d1');
DELETE FROM app.audience_lists WHERE id = '00000000-0000-4000-8000-0000000035d1';
SELECT is(private.publish_post(pg_temp.p('6')), 'held', 'a post whose list was deleted during the wait is held');
SELECT is((SELECT held_reason FROM app.posts WHERE id = pg_temp.p('6')), 'list_deleted', 'with the reason');
-- A public post at a member's unchecked place reaches only followers who can see the place.
INSERT INTO app.places (id, name, category_id, geom, source, status, added_by)
VALUES ('00000000-0000-4000-8000-0000000035b2', 'Pending Spot', 'restaurant',
        extensions.ST_SetSRID(extensions.ST_MakePoint(3.48, 6.44), 4326), 'member', 'pending', pg_temp.m(1));
SELECT pg_temp.post('c');
UPDATE app.posts SET place_id = '00000000-0000-4000-8000-0000000035b2' WHERE id = pg_temp.p('c');
SELECT private.publish_post(pg_temp.p('c'));
SELECT is(pg_temp.inbox('c'), ARRAY[pg_temp.m(2)], 'a public post at an unchecked place reaches the adder''s friends only');
SELECT pg_temp.post('7', 'picked');
INSERT INTO app.post_picks (post_id, member_id) VALUES (pg_temp.p('7'), pg_temp.m(3));
SELECT is(private.publish_post(pg_temp.p('7')), 'held', 'a picked post with no friend left is held');
SELECT is((SELECT held_reason FROM app.posts WHERE id = pg_temp.p('7')), 'picks_gone', 'with the reason');
SELECT pg_temp.post('8', p_status => 'held');
SELECT is(private.publish_post(pg_temp.p('8')), 'live', 'staff clearing a hold publish the post (DB-61)');
SELECT is((SELECT held_reason FROM app.posts WHERE id = pg_temp.p('8')), NULL, 'and its reason is cleared');

-- The every-minute job: each post on its own.
SELECT pg_temp.post('9');
SELECT pg_temp.post('a', p_due => false);
SELECT pg_temp.post('b', 'picked');
INSERT INTO app.post_picks (post_id, member_id) VALUES (pg_temp.p('b'), pg_temp.m(2));
-- The snapshot fails for post b (as a deleted list once did).
CREATE OR REPLACE FUNCTION private.take_audience_snapshot(p_post uuid) RETURNS void LANGUAGE plpgsql SET search_path = '' AS $f$
BEGIN
  IF p_post = '00000000-0000-4000-8000-0000000035cb' THEN
    RAISE EXCEPTION 'snapshot failed';
  END IF;
END;
$f$;
SELECT is(
  private.publish_due_posts(), '{"live": 1, "held": 0, "failed": 1, "later": 0}'::jsonb,
  'the job publishes due posts and holds the one that fails'
);
SELECT is(
  (SELECT array_agg(row(right(id::text, 1), status, held_reason)::text ORDER BY id) FROM app.posts
   WHERE id IN (pg_temp.p('9'), pg_temp.p('a'), pg_temp.p('b'))),
  ARRAY['(9,live,)', '(a,scheduled,)', '(b,held,publish_failed)'],
  'a post not yet due waits, and the failed one is held with its reason'
);

-- "Keep" (DB-57) is the only way back from hidden.
UPDATE app.posts SET status = 'hidden' WHERE id = pg_temp.p('2');
SELECT throws_ok(
  format('UPDATE app.posts SET status = %L WHERE id = %L', 'live', pg_temp.p('2')), '23514', NULL,
  'a hidden post can''t be made live by hand'
);
SELECT set_config('now.go_live', pg_temp.p('2')::text, true);
SELECT lives_ok(
  format('UPDATE app.posts SET status = %L WHERE id = %L', 'live', pg_temp.p('2')), '"keep" restores it, as DB-57 will'
);
SELECT set_config('now.go_live', '', true);

-- "Post now" shows at once.
SELECT set_config(
  'request.jwt.claims',
  json_build_object('sub', pg_temp.m(1), 'session_id', '00000000-0000-4000-8000-0000000035a1', 'role', 'authenticated')::text,
  true
);
CREATE TEMP TABLE db35_now AS
SELECT api.create_post(
  pg_temp.m(1), pg_temp.p('f'), '00000000-0000-4000-8000-0000000035b1',
  (SELECT jsonb_build_array(jsonb_build_object(
     'receipt', private.sign_photo_token(
       concat_ws('|', 'r1', '00000000-0000-4000-8000-0000000035f1', pg_temp.m(1), extract(epoch FROM now())::bigint + 3600, k.tag),
       k.secret),
     'location_result', 'matches'))
   FROM private.photo_keys('photo_receipt_key') AS k),
  'mid', NULL, NULL, NULL, 'public', NULL, NULL, NULL, NULL, true, NULL
) AS r;
SELECT is((SELECT r ->> 'status' FROM db35_now), 'live', '"Post now" is live when create_post answers');
SELECT is(
  (SELECT count(*) FROM app.feed_items WHERE post_id = (SELECT (r ->> 'post')::uuid FROM db35_now)), 2::bigint,
  'and already in its followers'' inboxes'
);

SELECT is(
  (SELECT schedule FROM cron.job WHERE jobname = 'publish_due_posts'), '* * * * *', 'the job runs every minute on Supabase Cron'
);
SELECT is(
  (SELECT schedule FROM cron.job WHERE jobname = 'prune_cron_runs'), '15 3 * * *', 'and its run log is pruned daily'
);

-- Holding rules.
SELECT throws_ok(
  format('UPDATE app.posts SET status = %L, held_reason = NULL WHERE id = %L', 'held', pg_temp.p('a')),
  '23514', NULL, 'a held post always has its reason'
);
SELECT throws_ok(
  format('UPDATE app.posts SET status = %L, published_on = current_date, day_rank = 1 WHERE id = %L', 'hidden', pg_temp.p('a')),
  '23514', NULL, 'a post never jumps from waiting to hidden'
);

SELECT * FROM finish();
ROLLBACK;
