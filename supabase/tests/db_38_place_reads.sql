-- DB-38 place reads (F-08, AD-11; FR-PLC-02, 03, 05, 06, 09, 12, FR-MAP-12 as amended): the place
-- page, the preview card and the place's posts, for guests through the edge function and members.
-- Every post shown is one can_view allows (checked against it for four viewers); followed people
-- first; the public summary only past its thresholds; below it, one person's post; "people you
-- follow went" only from posts the viewer may see; unknown and unseeable places alike not found.
BEGIN;
SELECT plan(51);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.rate_limits SET max_count = 100000 WHERE action IN ('place_reads', 'place_posts');

-- 1 the reader. 2 followed one way. 3 a friend. 4 a stranger. 5 followed and muted. 6 blocked with
-- the reader. 7 a private account the reader follows. 8 a private account they don't. 9 a team
-- account. 10 banned.
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000380' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000380' || lpad(n::text, 2, '0')
FROM generate_series(1, 10) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000381' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000380' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 9) AS n;
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username, is_private, status)
SELECT ('00000000-0000-4000-8000-0000000380' || lpad(n::text, 2, '0'))::uuid, 'db38_' || n, n IN (7, 8),
       CASE WHEN n = 10 THEN 'banned' ELSE 'active' END
FROM generate_series(1, 10) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db38_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT ('00000000-0000-4000-8000-0000000380' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.id(p_label text) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT md5('db38:' || p_label)::uuid
$$;
CREATE FUNCTION pg_temp.as_member(p_n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.headers', '', true),
         set_config('request.jwt.claims', json_build_object(
           'sub', pg_temp.m(p_n), 'session_id', ('00000000-0000-4000-8000-0000000381' || lpad(p_n::text, 2, '0'))::uuid, 'role', 'authenticated'
         )::text, true);
$$;
CREATE TEMP TABLE db38_key AS SELECT secret FROM private.edge_keys() ORDER BY tag DESC LIMIT 1;
CREATE FUNCTION pg_temp.as_guest() RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', '{"role": "anon"}', true),
         set_config('request.headers', jsonb_build_object('x-now-edge-key', (SELECT secret FROM db38_key))::text, true);
$$;
CREATE FUNCTION pg_temp.nobody() RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.headers', '', true), set_config('request.jwt.claims', '', true);
$$;

SELECT private.mark_cohort(pg_temp.m(9), 'team', true);
INSERT INTO app.follows (follower_id, followed_id) VALUES
  (pg_temp.m(1), pg_temp.m(2)),
  (pg_temp.m(1), pg_temp.m(3)), (pg_temp.m(3), pg_temp.m(1)),
  (pg_temp.m(1), pg_temp.m(5)),
  (pg_temp.m(1), pg_temp.m(7));
INSERT INTO app.mutes (member_id, muted_id) VALUES (pg_temp.m(1), pg_temp.m(5));
INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
  (pg_temp.m(1), pg_temp.m(6), pg_temp.m(1)), (pg_temp.m(6), pg_temp.m(1), pg_temp.m(1));

-- a: busy, with a summary. b: below the threshold. p: unchecked, added by the reader's friend. x:
-- unchecked, added by the stranger. m: merged into a. r: rejected (name and pin erased).
INSERT INTO app.places (id, name, category_id, geom, source, status, added_by)
SELECT pg_temp.id(label), 'DB-38 ' || label, 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(lng, 6.45), 4326), source, status, adder
FROM (VALUES ('a', 3.40, 'team', 'live', NULL::uuid), ('b', 3.41, 'team', 'live', NULL),
             ('p', 3.42, 'member', 'pending', pg_temp.m(3)), ('x', 3.43, 'member', 'pending', pg_temp.m(4)))
  AS p (label, lng, source, status, adder);
INSERT INTO app.places (id, name, category_id, geom, source, status, merged_into)
VALUES (pg_temp.id('m'), 'DB-38 m', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.44, 6.45), 4326), 'team', 'merged', pg_temp.id('a'));
INSERT INTO app.places (id, category_id, source, status, rejected_at)
VALUES (pg_temp.id('r'), 'restaurant', 'member', 'rejected', now());
-- The friend's two lists: the reader is on the first only.
INSERT INTO app.audience_lists (id, owner_id, name) VALUES
  (pg_temp.id('list_in'), pg_temp.m(3), 'close'), (pg_temp.id('list_out'), pg_temp.m(3), 'other');
INSERT INTO app.audience_list_members (list_id, member_id) VALUES (pg_temp.id('list_in'), pg_temp.m(1));
CREATE FUNCTION pg_temp.pid(p_label text) RETURNS text LANGUAGE sql AS $$
  SELECT public_id FROM app.places WHERE id = pg_temp.id(p_label);
$$;

SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, status, publish_at, published_on, day_rank)
SELECT pg_temp.id(label), pg_temp.id(label), pg_temp.m(author), pg_temp.id(place), audience, status, now() - interval '2 hours',
       current_date - days, rank
FROM (VALUES
  ('own', 1, 'a', 'public', 'live', 0, 5), ('own_only_me', 1, 'a', 'only_me', 'live', 0, 4),
  ('followed', 2, 'a', 'public', 'live', 0, 10), ('friend', 3, 'a', 'friends', 'live', 0, 20),
  ('stranger', 4, 'a', 'public', 'live', 0, 30), ('muted', 5, 'a', 'public', 'live', 0, 40),
  ('blocked', 6, 'a', 'public', 'live', 0, 50), ('private_followed', 7, 'a', 'public', 'live', 0, 60),
  ('private_other', 8, 'a', 'public', 'live', 0, 70), ('team', 9, 'a', 'public', 'live', 0, 80),
  ('hidden', 4, 'a', 'public', 'hidden', 0, 90), ('removed', 4, 'a', 'public', 'removed', 0, 95),
  ('followed_friends_only', 2, 'a', 'friends', 'live', 0, 15), ('other_only_me', 3, 'a', 'only_me', 'live', 0, 27),
  ('banned', 10, 'a', 'public', 'live', 0, 85),
  ('b_old', 4, 'b', 'public', 'live', 2, 1), ('b_friend', 3, 'b', 'friends', 'live', 1, 1),
  ('b_followed_friends', 2, 'b', 'friends', 'live', 0, 1),
  ('p_post', 4, 'p', 'public', 'live', 0, 1)
) AS p (label, author, place, audience, status, days, rank);
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, list_id, status, publish_at, published_on, day_rank) VALUES
  (pg_temp.id('list_in'), pg_temp.id('list_in'), pg_temp.m(3), pg_temp.id('a'), 'list', pg_temp.id('list_in'), 'live', now() - interval '2 hours', current_date, 25),
  (pg_temp.id('list_out'), pg_temp.id('list_out'), pg_temp.m(3), pg_temp.id('a'), 'list', pg_temp.id('list_out'), 'live', now() - interval '2 hours', current_date, 26),
  (pg_temp.id('scheduled'), pg_temp.id('scheduled'), pg_temp.m(4), pg_temp.id('a'), 'public', NULL, 'scheduled', now() + interval '1 hour', NULL, NULL);
INSERT INTO app.post_audience (post_id, member_id, source_list_id) VALUES (pg_temp.id('list_in'), pg_temp.m(1), pg_temp.id('list_in'));
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, status, publish_at, published_on, day_rank)
SELECT pg_temp.id('old_' || n), pg_temp.id('old_' || n), pg_temp.m(4), pg_temp.id('a'), 'public', 'live',
       now() - interval '40 days', current_date - n, 0
FROM generate_series(1, 25) AS n;
SELECT set_config('now.bulk_mode', '', true);
INSERT INTO app.photos (id, owner_id, status)
SELECT pg_temp.id('photo_' || label), post.author_id, 'attached'
FROM unnest(ARRAY['followed', 'friend', 'stranger', 'blocked', 'hidden']) AS label
JOIN app.posts AS post ON post.id = pg_temp.id(label);
INSERT INTO app.post_photos (post_id, photo_id, position, location_result)
SELECT pg_temp.id(label), pg_temp.id('photo_' || label), 1, 'unknown'
FROM unnest(ARRAY['followed', 'friend', 'stranger', 'blocked', 'hidden']) AS label;
INSERT INTO app.ratings (member_id, place_id, verdict, price_bucket, source, source_id, status, active_from) VALUES
  (pg_temp.m(3), pg_temp.id('a'), 'worth_it', '10k_20k', 'post', pg_temp.id('friend'), 'active', now()),
  (pg_temp.m(3), pg_temp.id('b'), 'mid', 'under_10k', 'post', pg_temp.id('b_friend'), 'active', now());

-- The hourly totals: a past its thresholds; b never counted.
INSERT INTO app.place_stats (place_id, eligible_public_post_count, raters, rater_weight, worth_weighted, worth_rate,
                             price_givers, price_median, top_tags, score, public_pin)
VALUES (pg_temp.id('a'), 6, 6, 6, 5, 5 / 6.0, 4, '10k_20k',
        '{"vibe": [{"tag": "chill"}], "practical": [{"tag": "parking"}]}', 0.9, true);
-- The hourly like weights: the stranger's post most liked, an old one next.
INSERT INTO app.post_rank (post_id, like_weight, score) VALUES
  (pg_temp.id('stranger'), 5, 0.5), (pg_temp.id('old_20'), 2, 0.1);
INSERT INTO app.saves (member_id, place_id) VALUES (pg_temp.m(1), pg_temp.id('a'));

-- Walks a place's posts to the end as the current caller; one row per post shown, in order.
CREATE FUNCTION pg_temp.walk(p_place uuid, p_order text) RETURNS TABLE (n int, item jsonb) LANGUAGE plpgsql AS $$
DECLARE
  v_page jsonb;
  v_cursor text;
  v_n int := 0;
  v_item jsonb;
BEGIN
  LOOP
    v_page := api.get_place_posts(p_place, p_order, v_cursor);
    FOR v_item IN SELECT value FROM jsonb_array_elements(v_page -> 'posts') LOOP
      v_n := v_n + 1;
      n := v_n; item := v_item; RETURN NEXT;
    END LOOP;
    v_cursor := v_page ->> 'next';
    EXIT WHEN v_cursor IS NULL OR v_n > 500;
  END LOOP;
END;
$$;
CREATE FUNCTION pg_temp.walk_ids(p_place uuid, p_order text) RETURNS uuid[] LANGUAGE sql AS $$
  SELECT COALESCE(array_agg((walked.item ->> 'id')::uuid ORDER BY walked.n), '{}') FROM pg_temp.walk(p_place, p_order) AS walked;
$$;
CREATE FUNCTION pg_temp.sorted(p_ids uuid[]) RETURNS uuid[] LANGUAGE sql AS $$
  SELECT COALESCE(array_agg(i ORDER BY i), '{}') FROM unnest(p_ids) AS i;
$$;
-- Every live post at the place that can_view lets the viewer see (null: a guest), minus authors
-- the viewer muted (F-06: mute hides their posts everywhere for the muter).
CREATE FUNCTION pg_temp.allowed(p_viewer uuid, p_place uuid) RETURNS uuid[] LANGUAGE sql AS $$
  SELECT COALESCE(array_agg(post.id ORDER BY post.id), '{}') FROM app.posts AS post
  WHERE post.place_id = p_place AND post.status = 'live' AND private.can_view(p_viewer, post.id)
    AND NOT (p_viewer IS NOT NULL AND private.is_muted(p_viewer, post.author_id));
$$;
CREATE FUNCTION pg_temp.ids(p_labels text[]) RETURNS uuid[] LANGUAGE sql AS $$
  SELECT array_agg(pg_temp.id(label) ORDER BY n) FROM unnest(p_labels) WITH ORDINALITY AS l (label, n);
$$;

SELECT ok(
  has_function_privilege('anon', 'api.get_place(text)', 'EXECUTE')
    AND has_function_privilege('authenticated', 'api.get_place_preview(uuid)', 'EXECUTE')
    AND has_function_privilege('anon', 'api.get_place_posts(uuid, text, text)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'private.place_visible_posts(uuid, uuid, boolean, integer)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'private.followed_went(uuid, uuid, integer)', 'EXECUTE'),
  'the three reads are for guests and members; the helpers that take any viewer ID are not'
);

-- The place page, as the reader.
SELECT pg_temp.as_member(1);
CREATE TEMP TABLE db38_page AS SELECT api.get_place(pg_temp.pid('a')) AS page;
SELECT is((SELECT page -> 'place' FROM db38_page), jsonb_build_object(
    'id', pg_temp.id('a'), 'public_id', pg_temp.pid('a'), 'name', 'DB-38 a', 'category', 'restaurant', 'chip', 'eat',
    'area', NULL, 'status', 'live', 'lat', 6.45, 'lng', 3.40),
  'the place: name, category, area, status and the pin for directions');
SELECT is((SELECT page -> 'summary' FROM db38_page), jsonb_build_object(
    'worth_10', 8, 'raters', 6, 'posts', 6, 'price', '10k_20k',
    'tags', '{"vibe": [{"tag": "chill"}], "practical": [{"tag": "parking"}]}'::jsonb),
  'the public summary as the pin shows it, with how many people and posts it rests on and the practical tags');
SELECT is(
  (SELECT array_agg(person ->> 'username' ORDER BY n) FROM db38_page,
     jsonb_array_elements(page -> 'followed_went' -> 'people') WITH ORDINALITY AS x (person, n)),
  ARRAY['db38_3', 'db38_7', 'db38_2'],
  'people you follow went: the friend first, then the newest; never a muted person or one with nothing I may see');
SELECT is((SELECT (page -> 'followed_went' ->> 'count')::int FROM db38_page), 3, 'and how many');
SELECT is((SELECT page -> 'followed_went' -> 'people' -> 0 -> 'is_friend' FROM db38_page), 'true'::jsonb, 'a friend is marked as one');
SELECT is((SELECT ARRAY[page -> 'saved', page -> 'been_here'] FROM db38_page), ARRAY['true'::jsonb, 'false'::jsonb],
  'the member''s own saved and "Been here" state; no counts');
SELECT is(
  (SELECT array_agg((photo ->> 'post')::uuid ORDER BY n) FROM db38_page, jsonb_array_elements(page -> 'photos') WITH ORDINALITY AS x (photo, n)),
  pg_temp.ids(ARRAY['friend', 'followed', 'stranger']),
  'the photo grid: posts I may see, followed people first; never a blocked author''s or a hidden post''s');
SELECT ok((SELECT bool_and(photo ->> 'url' LIKE '/v1/%/s?e=%') FROM db38_page, jsonb_array_elements(page -> 'photos') AS photo),
  'each a signed small photo link');

-- The place page, as a guest.
SELECT pg_temp.as_guest();
CREATE TEMP TABLE db38_guest_page AS SELECT api.get_place(pg_temp.pid('a')) AS page;
SELECT is(
  (SELECT array_agg((photo ->> 'post')::uuid ORDER BY n) FROM db38_guest_page, jsonb_array_elements(page -> 'photos') WITH ORDINALITY AS x (photo, n)),
  pg_temp.ids(ARRAY['blocked', 'stranger', 'followed']),
  'a guest''s grid: public posts by public accounts only, newest first');
SELECT is((SELECT ARRAY[page -> 'followed_went', page -> 'saved', page -> 'been_here'] FROM db38_guest_page),
  ARRAY['null'::jsonb, 'null'::jsonb, 'null'::jsonb], 'a guest has no followed people or saved state');
SELECT is((SELECT page -> 'summary' -> 'worth_10' FROM db38_guest_page), '8'::jsonb, 'and the same public summary');

-- The place's posts.
SELECT pg_temp.as_member(1);
CREATE TEMP TABLE db38_walk AS SELECT * FROM pg_temp.walk(pg_temp.id('a'), 'newest');
SELECT is(
  (SELECT array_agg((item ->> 'id')::uuid ORDER BY n) FROM db38_walk WHERE n <= 8),
  pg_temp.ids(ARRAY['private_followed', 'list_in', 'friend', 'followed', 'own', 'own_only_me', 'team', 'stranger']),
  'my own and followed people''s posts first, newest first (a list I''m on included); then everyone else''s');
SELECT ok(
  (SELECT bool_and((item ->> 'followed')::boolean = (n <= 6)) FROM db38_walk),
  'each post says whether it is in the followed part');
SELECT is((SELECT count(*) FROM db38_walk), 33::bigint, 'all of them across pages: 6 followed, 2 others today and 25 older');
SELECT is((SELECT count(DISTINCT item ->> 'id') FROM db38_walk), 33::bigint, 'no post twice');
SELECT is(pg_temp.sorted(ARRAY(SELECT (item ->> 'id')::uuid FROM db38_walk)), pg_temp.allowed(pg_temp.m(1), pg_temp.id('a')),
  'exactly what can_view lets me see: no blocked or banned author, private account I don''t follow, one-way friends-only post, list I''m not on, someone else''s only-me post, or hidden, removed or scheduled post');
SELECT ok(NOT EXISTS (SELECT 1 FROM db38_walk WHERE item ->> 'id' = pg_temp.id('muted')::text),
  'a muted person''s public post is hidden from me here too (F-06)');
SELECT is(
  (SELECT jsonb_build_object('author', item -> 'author' ->> 'username', 'verdict', item -> 'verdict', 'price', item -> 'price_bucket',
     'published_on', item -> 'published_on')
   FROM db38_walk WHERE item ->> 'id' = pg_temp.id('friend')::text),
  jsonb_build_object('author', 'db38_3', 'verdict', 'worth_it', 'price', '10k_20k', 'published_on', current_date),
  'a post shows its own verdict and price and its date, with no minimum number of people (FR-PLC-12)');
SELECT is((SELECT item -> 'author' -> 'is_team' FROM db38_walk WHERE item ->> 'id' = pg_temp.id('team')::text), 'true'::jsonb,
  'a team account''s post carries the badge for "NOW team · visited [date]" (FR-PLC-06)');
SELECT is(jsonb_array_length(api.get_place_posts(pg_temp.id('a'), NULL, NULL) -> 'posts'), 20, '20 posts a page; no order means newest');
SELECT is(
  (pg_temp.walk_ids(pg_temp.id('a'), 'liked'))[7:10],
  pg_temp.ids(ARRAY['stranger', 'old_20', 'team', 'old_1']),
  'most liked: the followed part first, then by weighted public likes, then newest');
SELECT is(cardinality(pg_temp.walk_ids(pg_temp.id('a'), 'liked')), 33, 'most liked has the same posts');

SELECT pg_temp.as_member(4);
SELECT is(pg_temp.sorted(pg_temp.walk_ids(pg_temp.id('a'), 'newest')), pg_temp.allowed(pg_temp.m(4), pg_temp.id('a')),
  'for a stranger, exactly what can_view allows (their own posts first)');
SELECT pg_temp.as_member(6);
SELECT is(pg_temp.sorted(pg_temp.walk_ids(pg_temp.id('a'), 'liked')), pg_temp.allowed(pg_temp.m(6), pg_temp.id('a')),
  'for someone the reader blocked, exactly what can_view allows: none of the reader''s posts');
SELECT pg_temp.as_guest();
SELECT is(pg_temp.sorted(pg_temp.walk_ids(pg_temp.id('a'), 'newest')), pg_temp.allowed(NULL, pg_temp.id('a')),
  'for a guest, exactly the public projection');
SELECT pg_temp.nobody();
SELECT is(
  pg_temp.sorted(ARRAY(SELECT post_id FROM private.place_visible_posts(pg_temp.m(1), pg_temp.id('a'), false, 100))),
  pg_temp.allowed(pg_temp.m(1), pg_temp.id('a')),
  'the shared helper the page and card use matches can_view too');

-- Cursors.
SELECT pg_temp.as_member(1);
CREATE TEMP TABLE db38_cursor AS SELECT api.get_place_posts(pg_temp.id('a'), 'newest', NULL) ->> 'next' AS c;
SELECT throws_ok(format('SELECT api.get_place_posts(%L, %L, %L)', pg_temp.id('a'), 'liked', (SELECT c FROM db38_cursor)),
  'PT400', NULL, 'a cursor works only for the order it was made for');
SELECT throws_ok(format('SELECT api.get_place_posts(%L, %L, %L)', pg_temp.id('b'), 'newest', (SELECT c FROM db38_cursor)),
  'PT400', NULL, 'and only for the place it was made for');
SELECT pg_temp.as_member(4);
SELECT throws_ok(format('SELECT api.get_place_posts(%L, %L, %L)', pg_temp.id('a'), 'newest', (SELECT c FROM db38_cursor)),
  'PT400', NULL, 'and only for the member it was made for');
SELECT pg_temp.as_guest();
CREATE TEMP TABLE db38_guest_cursor AS SELECT api.get_place_posts(pg_temp.id('a'), 'newest', NULL) ->> 'next' AS c;
SELECT pg_temp.as_member(1);
SELECT throws_ok(format('SELECT api.get_place_posts(%L, %L, %L)', pg_temp.id('a'), 'newest', (SELECT c FROM db38_guest_cursor)),
  'PT400', NULL, 'a guest''s cursor is no use to a member');
SELECT pg_temp.as_member(4);
SELECT throws_ok(format('SELECT api.get_place_posts(%L, %L, NULL)', pg_temp.id('a'), 'best'), 'PT400', NULL, 'an unknown order is refused');

-- The preview card.
SELECT pg_temp.as_member(1);
SELECT is((api.get_place_preview(pg_temp.id('a')) -> 'photo' ->> 'post')::uuid, pg_temp.id('friend'),
  'the best photo for me comes from a friend first (AD-11)');
SELECT is(api.get_place_preview(pg_temp.id('a')) -> 'newest_post', 'null'::jsonb, 'with a summary, no single post stands in for it');
SELECT is(
  api.get_place_preview(pg_temp.id('b')) - 'place' - 'photo' - 'followed_went' - 'saved',
  jsonb_build_object(
    'summary', jsonb_build_object('worth_10', NULL, 'raters', NULL, 'posts', NULL, 'price', NULL,
      'tags', '{"vibe": [], "practical": []}'::jsonb),
    'newest_post', jsonb_build_object(
      'id', pg_temp.id('b_friend'), 'author', jsonb_build_object('username', 'db38_3', 'display_name', NULL, 'is_team', false),
      'verdict', 'mid', 'price_bucket', 'under_10k', 'published_on', current_date - 1, 'visited_month', NULL, 'people', 1)),
  'below the threshold: no summary, and the newest post I may see as one person''s post (FR-MAP-12), not a newer one I may not');
SELECT is(
  (SELECT array_agg(person ->> 'username') FROM jsonb_array_elements(api.get_place_preview(pg_temp.id('b')) -> 'followed_went' -> 'people') AS person),
  ARRAY['db38_3'],
  'people you follow went counts only posts I may see: not someone I follow one way whose post there is friends-only');
SELECT is((api.get_place_preview(pg_temp.id('m')) -> 'place' ->> 'id')::uuid, pg_temp.id('a'),
  'a merged place''s card shows the place it was merged into');
SELECT is(api.get_place(pg_temp.pid('m')) -> 'place' ->> 'public_id', pg_temp.pid('a'), 'and so does its old share link');
SELECT pg_temp.as_guest();
SELECT is((api.get_place_preview(pg_temp.id('a')) -> 'photo' ->> 'post')::uuid, pg_temp.id('blocked'),
  'a guest''s photo: the newest public post with one');
SELECT is((api.get_place_preview(pg_temp.id('b')) -> 'newest_post' ->> 'id')::uuid, pg_temp.id('b_old'),
  'a guest never gets a friends-only post as the stand-in');

-- Places the caller may not see.
SELECT pg_temp.as_member(1);
SELECT ok(
  api.get_place_preview(pg_temp.id('p')) -> 'place' ->> 'status' = 'pending'
    AND pg_temp.walk_ids(pg_temp.id('p'), 'newest') = ARRAY[pg_temp.id('p_post')],
  'my friend''s unchecked place, with its posts I may see');
SELECT throws_ok(format('SELECT api.get_place_preview(%L)', pg_temp.id('x')), 'PT404', NULL,
  'a stranger''s unchecked place is not found');
SELECT throws_ok(format('SELECT api.get_place(%L)', pg_temp.pid('x')), 'PT404', NULL, 'not by its share link either');
SELECT throws_ok(format('SELECT api.get_place_posts(%L, NULL, NULL)', pg_temp.id('x')), 'PT404', NULL, 'nor its posts');
SELECT throws_ok(format('SELECT api.get_place_preview(%L)', pg_temp.id('r')), 'PT404', NULL, 'a rejected place is not found');
SELECT throws_ok($$SELECT api.get_place('AAAAAAAAAAAA')$$, 'PT404', NULL, 'nor is a place that doesn''t exist, the same way');
SELECT throws_ok($$SELECT api.get_place('not an id')$$, 'PT400', NULL, 'a malformed ID is refused');
SELECT pg_temp.as_guest();
SELECT throws_ok(format('SELECT api.get_place_posts(%L, NULL, NULL)', pg_temp.id('p')), 'PT404', NULL,
  'a guest never sees an unchecked place');
SELECT throws_ok(format('SELECT api.get_place(%L)', pg_temp.pid('p')), 'PT404', NULL, 'nor its page');
SELECT throws_ok(format('SELECT api.get_place_preview(%L)', pg_temp.id('p')), 'PT404', NULL, 'nor its card');
SELECT set_config('request.headers', '', true);
SELECT throws_ok(format('SELECT api.get_place(%L)', pg_temp.pid('a')), 'PT404', NULL,
  'a guest straight from the public key is refused');

SELECT * FROM finish();
ROLLBACK;
