-- DB-32 api.create_post: the acting-member guard (EC-61), retries that never post twice, photos
-- claimed once and only the member's own (FR-POST-01, FR-POST-20), the rating (FR-POST-02, 11),
-- text and tags (FR-POST-04, 05), audiences, places the member can see (FR-PLC-07), past visits
-- (FR-POST-15), the timer (FR-POST-07, 19), and no time in any answer (NFR-PRIV-11).
BEGIN;
SELECT plan(62);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'create_post';

INSERT INTO auth.users (id, aud, role, phone)
VALUES
  ('00000000-0000-4000-8000-000000003201', 'authenticated', 'authenticated', '2348000003201'),
  ('00000000-0000-4000-8000-000000003202', 'authenticated', 'authenticated', '2348000003202');
INSERT INTO auth.sessions (id, user_id, created_at)
VALUES
  ('00000000-0000-4000-8000-0000000032a1', '00000000-0000-4000-8000-000000003201', now()),
  ('00000000-0000-4000-8000-0000000032a2', '00000000-0000-4000-8000-000000003202', now());
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username)
VALUES ('00000000-0000-4000-8000-000000003201', 'db32_poster'), ('00000000-0000-4000-8000-000000003202', 'db32_other');
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
VALUES ('00000000-0000-4000-8000-000000003201', true, 1), ('00000000-0000-4000-8000-000000003202', true, 1);

INSERT INTO app.places (id, name, category_id, geom, source, status, added_by)
VALUES
  ('00000000-0000-4000-8000-0000000032b1', 'DB-32 Live', 'restaurant',
   extensions.ST_SetSRID(extensions.ST_MakePoint(3.47, 6.44), 4326), 'team', 'live', NULL),
  ('00000000-0000-4000-8000-0000000032b2', 'DB-32 Closed', 'restaurant',
   extensions.ST_SetSRID(extensions.ST_MakePoint(3.48, 6.44), 4326), 'team', 'closed', NULL),
  ('00000000-0000-4000-8000-0000000032b3', 'DB-32 Their Pending', 'restaurant',
   extensions.ST_SetSRID(extensions.ST_MakePoint(3.49, 6.44), 4326), 'member', 'pending', '00000000-0000-4000-8000-000000003202'),
  ('00000000-0000-4000-8000-0000000032b4', 'DB-32 My Pending', 'restaurant',
   extensions.ST_SetSRID(extensions.ST_MakePoint(3.50, 6.44), 4326), 'member', 'pending', '00000000-0000-4000-8000-000000003201');
INSERT INTO app.audience_lists (id, owner_id, name)
VALUES
  ('00000000-0000-4000-8000-0000000032d1', '00000000-0000-4000-8000-000000003201', 'Mine'),
  ('00000000-0000-4000-8000-0000000032d2', '00000000-0000-4000-8000-000000003202', 'Theirs');

-- Photos waiting for a post: 1-30 are the poster's, 31 the other member's.
INSERT INTO app.photos (id, owner_id)
SELECT ('00000000-0000-4000-8000-00000032f0' || lpad(n::text, 2, '0'))::uuid,
       CASE WHEN n <= 30 THEN '00000000-0000-4000-8000-000000003201' ELSE '00000000-0000-4000-8000-000000003202' END::uuid
FROM generate_series(1, 31) AS n;

CREATE FUNCTION pg_temp.db32_photo(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-00000032f0' || lpad(p_n::text, 2, '0'))::uuid;
$$;
-- What the img function hands back, signed with the real receipt key (as in the DB-51 tests).
CREATE FUNCTION pg_temp.db32_receipt(p_n int, p_owner text DEFAULT '3201') RETURNS text LANGUAGE sql AS $$
  SELECT private.sign_photo_token(
    concat_ws('|', 'r1', pg_temp.db32_photo(p_n), '00000000-0000-4000-8000-00000000' || p_owner,
              extract(epoch FROM now())::bigint + 3600, k.tag),
    k.secret
  )
  FROM private.photo_keys('photo_receipt_key') AS k;
$$;
CREATE FUNCTION pg_temp.db32_photos(VARIADIC p_ns int[]) RETURNS jsonb LANGUAGE sql AS $$
  SELECT jsonb_agg(jsonb_build_object('receipt', pg_temp.db32_receipt(n), 'location_result', 'matches') ORDER BY ord)
  FROM unnest(p_ns) WITH ORDINALITY AS t(n, ord);
$$;
CREATE FUNCTION pg_temp.db32_as(p_user text) RETURNS void LANGUAGE sql AS $$
  SELECT set_config(
    'request.jwt.claims',
    json_build_object(
      'sub', '00000000-0000-4000-8000-00000000' || p_user,
      'session_id', '00000000-0000-4000-8000-0000000032a' || right(p_user, 1),
      'role', 'authenticated'
    )::text,
    true
  );
$$;
-- A post with sensible defaults; each test changes what it is about.
CREATE FUNCTION pg_temp.db32_post(
  p_client text, p_photos jsonb, p_place text DEFAULT 'b1', p_text text DEFAULT NULL, p_audience text DEFAULT 'public',
  p_list text DEFAULT NULL, p_timer text DEFAULT 'default', p_post_now boolean DEFAULT false, p_visited date DEFAULT NULL,
  p_verdict text DEFAULT 'worth_it', p_acting text DEFAULT '3201', p_tags text[] DEFAULT NULL, p_minutes int DEFAULT NULL
) RETURNS jsonb LANGUAGE sql AS $$
  SELECT api.create_post(
    ('00000000-0000-4000-8000-00000000' || p_acting)::uuid,
    ('00000000-0000-4000-8000-0000000032' || p_client)::uuid,
    ('00000000-0000-4000-8000-0000000032' || p_place)::uuid,
    p_photos, p_verdict, NULL, p_tags, p_text, p_audience,
    ('00000000-0000-4000-8000-0000000032' || p_list)::uuid,
    NULL, p_timer, p_minutes, p_post_now, p_visited
  );
$$;

SELECT pg_temp.db32_as('3201');

-- A first post.
CREATE TEMP TABLE db32_first AS
SELECT pg_temp.db32_post('c1', pg_temp.db32_photos(1, 2), p_text => '  Suya was hot. ', p_tags => ARRAY['parking', 'chill', 'parking']) AS r;
SELECT is((SELECT r ->> 'status' FROM db32_first), 'scheduled', 'a member posts; it waits for their timer');
SELECT is(
  (SELECT r -> 'rating' FROM db32_first) - 'rated_on',
  '{"reused": false, "verdict": "worth_it", "price_bucket": null}'::jsonb,
  'with a new rating'
);
SELECT ok(
  (SELECT NOT (r ? 'publish_at') AND NOT (r -> 'rating' ? 'created_at') FROM db32_first),
  'the answer carries no time'
);
CREATE TEMP TABLE db32_post1 AS SELECT * FROM app.posts WHERE id = (SELECT (r ->> 'post')::uuid FROM db32_first);
SELECT is(
  (SELECT row(author_id, place_id, text, tags, audience, status)::text FROM db32_post1),
  '(00000000-0000-4000-8000-000000003201,00000000-0000-4000-8000-0000000032b1,"Suya was hot.","{chill,parking}",public,scheduled)',
  'stored with the author from the token, trimmed text and each tag once'
);
SELECT ok(
  (SELECT publish_at >= now() + interval '1 hour' AND publish_at <= now() + interval '105 minutes'
     AND extract(epoch FROM publish_at)::bigint % 900 = 0 FROM db32_post1),
  'the default timer is 60-105 minutes, on a quarter-hour'
);
SELECT is(
  (SELECT array_agg(row(position, location_result)::text ORDER BY position) FROM app.post_photos
   WHERE post_id = (SELECT id FROM db32_post1)),
  ARRAY['(1,matches)', '(2,matches)'],
  'its photos in order, with their location results'
);
SELECT is(
  (SELECT array_agg(status) FROM app.photos WHERE id IN (pg_temp.db32_photo(1), pg_temp.db32_photo(2))),
  ARRAY['attached', 'attached'],
  'and the photos are claimed'
);

-- A retry never posts twice.
CREATE TEMP TABLE db32_retry AS SELECT pg_temp.db32_post('c1', pg_temp.db32_photos(1, 2)) AS r;
SELECT is(
  (SELECT row(r ->> 'status', r ->> 'post', r ->> 'duplicate')::text FROM db32_retry),
  (SELECT row('scheduled', id::text, 'true')::text FROM db32_post1),
  'a retry with the same client ID answers with the first post'
);
SELECT is(
  (SELECT count(*) FROM app.posts WHERE author_id = '00000000-0000-4000-8000-000000003201'), 1::bigint,
  'and makes nothing new'
);
SELECT pg_temp.db32_as('3202');
SELECT ok(
  (pg_temp.db32_post('c1', jsonb_build_array(jsonb_build_object('receipt', pg_temp.db32_receipt(31, '3202'), 'location_result', 'unknown')),
                     p_acting => '3202') ->> 'post') <> (SELECT id::text FROM db32_post1),
  'another member using the same client ID gets their own post'
);
SELECT pg_temp.db32_as('3201');

-- The acting member (EC-61).
SELECT is(
  pg_temp.db32_post('c2', pg_temp.db32_photos(3), p_acting => '3202') ->> 'status', 'wrong_member',
  'a post queued by another member on this phone is refused'
);
SELECT is(
  (SELECT status FROM app.photos WHERE id = pg_temp.db32_photo(3)), 'ticketed', 'and claims nothing'
);

-- Photos.
SELECT throws_ok(
  format('SELECT api.create_post(%L, %L, %L, %L, %L, NULL, NULL, NULL, %L, NULL, NULL, %L, NULL, false, NULL)',
    '00000000-0000-4000-8000-000000003201', '00000000-0000-4000-8000-0000000032c3', '00000000-0000-4000-8000-0000000032b1',
    jsonb_build_array(jsonb_build_object('receipt', pg_temp.db32_receipt(31, '3202'), 'location_result', 'matches')),
    'worth_it', 'public', 'default'),
  'PT400', NULL, 'another member''s photo can''t be posted'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c3', pg_temp.db32_photos(1))$$, 'PT400', NULL, 'a receipt works once'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c3', pg_temp.db32_photos(3, 1))$$, 'PT400', NULL, 'one used receipt refuses the whole post'
);
SELECT is(
  (SELECT row((SELECT status FROM app.photos WHERE id = pg_temp.db32_photo(3)),
              (SELECT count(*) FROM app.posts WHERE client_id = '00000000-0000-4000-8000-0000000032c3'))::text),
  '(ticketed,0)',
  'and leaves no post and no claimed photo behind'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c3', '[]'::jsonb)$$, 'PT400', NULL, 'a post needs a photo'
);
SELECT throws_ok($$SELECT pg_temp.db32_post('c3', '{}'::jsonb)$$, 'PT400', NULL, 'photos come as a list');
SELECT throws_ok($$SELECT pg_temp.db32_post('c3', '"x"'::jsonb)$$, 'PT400', NULL, 'never as anything else');
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c3', pg_temp.db32_photos(3, 4, 5, 6, 7, 8))$$, 'PT400', NULL, 'at most 5 photos'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c3', jsonb_build_array(jsonb_build_object('receipt', pg_temp.db32_receipt(3), 'location_result', '6.44,3.47')))$$,
  'PT400', NULL, 'only matches, far away or unknown leave the phone'
);

-- Verdict, rating and text.
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c3', pg_temp.db32_photos(3), p_verdict => 'amazing')$$, 'PT400', NULL, 'the verdict is required and fixed'
);
CREATE TEMP TABLE db32_again AS SELECT pg_temp.db32_post('c4', pg_temp.db32_photos(4), p_verdict => 'no') AS r;
SELECT is(
  (SELECT row(r ->> 'status', r -> 'rating' ->> 'reused', r -> 'rating' ->> 'verdict')::text FROM db32_again),
  '(scheduled,true,worth_it)',
  'a second post at the place within 30 days keeps the locked rating'
);
SELECT is(
  pg_temp.db32_post('c5', pg_temp.db32_photos(5), p_text => 'Nice' || chr(8203)) ->> 'status', 'text_invalid',
  'text with hidden characters is refused'
);
SELECT is(
  pg_temp.db32_post('c5', pg_temp.db32_photos(5), p_text => repeat('a', 501)) ->> 'status', 'text_invalid',
  'text over 500 characters is refused'
);
SELECT is(
  (SELECT status FROM app.photos WHERE id = pg_temp.db32_photo(5)), 'ticketed', 'a refused post claims no photo'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c5', pg_temp.db32_photos(5), p_tags => ARRAY['owambe'])$$, 'PT400', NULL, 'an unknown tag is a bad request'
);

-- Audiences.
CREATE TEMP TABLE db32_list AS SELECT pg_temp.db32_post('c6', pg_temp.db32_photos(6), p_audience => 'list', p_list => 'd1') AS r;
SELECT is(
  (SELECT row(audience, list_id)::text FROM app.posts WHERE id = (SELECT (r ->> 'post')::uuid FROM db32_list)),
  '(list,00000000-0000-4000-8000-0000000032d1)',
  'a post to one of the member''s lists'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c7', pg_temp.db32_photos(7), p_audience => 'list', p_list => 'd2')$$, 'PT404', NULL,
  'never to another member''s list'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c7', pg_temp.db32_photos(7), p_audience => 'list')$$, 'PT400', NULL, 'a list audience names the list'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c7', pg_temp.db32_photos(7), p_audience => 'picked')$$, 'PT400', NULL,
  '"Choose people" needs the people (E19, db_32_post_picks)'
);
SELECT throws_ok(
  format('SELECT api.create_post(%L, %L, %L, %L, %L, NULL, NULL, NULL, %L, NULL, %L, %L, NULL, false, NULL)',
    '00000000-0000-4000-8000-000000003201', '00000000-0000-4000-8000-0000000032c7', '00000000-0000-4000-8000-0000000032b1',
    pg_temp.db32_photos(7), 'worth_it', 'friends', ARRAY['00000000-0000-4000-8000-000000003202']::uuid[], 'default'),
  'PT400', NULL, 'picks go only with "Choose people"'
);
SELECT is(
  pg_temp.db32_post('c7', pg_temp.db32_photos(7), p_audience => 'only_me') ->> 'status', 'scheduled', 'an Only me post'
);

-- Places.
SELECT is(
  pg_temp.db32_post('c8', pg_temp.db32_photos(8), p_place => 'b2') ->> 'status', 'place_closed', 'a closed place takes no new posts'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c8', pg_temp.db32_photos(8), p_place => 'b3')$$, 'PT404', NULL,
  'someone else''s unchecked place is not found'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('c8', pg_temp.db32_photos(8), p_place => 'ff')$$, 'PT404', NULL, 'nor is a missing one'
);
INSERT INTO app.follows (follower_id, followed_id)
VALUES ('00000000-0000-4000-8000-000000003201', '00000000-0000-4000-8000-000000003202'),
       ('00000000-0000-4000-8000-000000003202', '00000000-0000-4000-8000-000000003201');
SELECT is(
  pg_temp.db32_post('db', pg_temp.db32_photos(17), p_place => 'b3') ->> 'status', 'scheduled',
  'a friend of the adder can post at their unchecked place (FR-PLC-07)'
);
SELECT is(
  pg_temp.db32_post('c8', pg_temp.db32_photos(8), p_place => 'b4') ->> 'status', 'scheduled',
  'a member posts at the place they added'
);

-- Past visits (FR-POST-15).
SELECT is(
  pg_temp.db32_post('c9', pg_temp.db32_photos(9), p_visited => (date_trunc('month', private.lagos_date()::timestamp) - interval '2 months')::date) ->> 'status',
  'scheduled',
  'a visit two months ago'
);
SELECT throws_ok(
  format('SELECT pg_temp.db32_post(%L, pg_temp.db32_photos(10), p_visited => %L)', 'ca',
         (date_trunc('month', private.lagos_date()::timestamp) - interval '4 months')::date),
  'PT400', NULL, 'not one older than 3 months'
);
SELECT throws_ok(
  format('SELECT pg_temp.db32_post(%L, pg_temp.db32_photos(10), p_visited => %L)', 'ca',
         (date_trunc('month', private.lagos_date()::timestamp) + interval '1 month')::date),
  'PT400', NULL, 'nor one in the future'
);
SELECT throws_ok(
  format('SELECT pg_temp.db32_post(%L, pg_temp.db32_photos(10), p_visited => %L)', 'ca',
         (date_trunc('month', private.lagos_date()::timestamp) + interval '14 days')::date),
  'PT400', NULL, 'a visit is a month, not a day'
);

-- The timer.
CREATE TEMP TABLE db32_now AS SELECT pg_temp.db32_post('cb', pg_temp.db32_photos(11), p_post_now => true) AS r;
SELECT ok(
  (SELECT publish_at <= now() FROM app.posts WHERE id = (SELECT (r ->> 'post')::uuid FROM db32_now)),
  '"Post now" is due at once'
);
CREATE TEMP TABLE db32_morning AS SELECT pg_temp.db32_post('cc', pg_temp.db32_photos(12), p_timer => 'tomorrow_morning') AS r;
SELECT ok(
  (SELECT timezone('Africa/Lagos', publish_at)::date
        = private.lagos_date() + CASE WHEN timezone('Africa/Lagos', now())::time < time '05:00' THEN 0 ELSE 1 END
      AND timezone('Africa/Lagos', publish_at)::time BETWEEN time '08:00' AND time '08:30'
   FROM app.posts WHERE id = (SELECT (r ->> 'post')::uuid FROM db32_morning)),
  '"tomorrow morning" is 08:00-08:30 Lagos time the next morning (the same day before 05:00)'
);
SELECT is(
  pg_temp.db32_post('cd', pg_temp.db32_photos(13), p_timer => 'tonight') ->> 'status',
  CASE WHEN timezone('Africa/Lagos', now())::time < time '21:00' THEN 'scheduled' ELSE 'timer_unavailable' END,
  '"tonight" is offered only before 21:00 Lagos time'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('ce', pg_temp.db32_photos(14), p_timer => 'next_week')$$, 'PT400', NULL, 'an unknown timer is a bad request'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.posts WHERE author_id = '00000000-0000-4000-8000-000000003201'
              AND publish_at > now() + interval '1 minute' AND extract(epoch FROM publish_at)::bigint % 900 <> 0),
  'every timed post goes out on a quarter-hour'
);

-- The dial (FR-POST-19 as amended 2026-10-22): the member's own minutes, used exactly.
CREATE TEMP TABLE db32_dial AS SELECT pg_temp.db32_post('d2', pg_temp.db32_photos(18), p_timer => 'custom', p_minutes => 31) AS r;
SELECT is(
  (SELECT publish_at FROM app.posts WHERE id = (SELECT (r ->> 'post')::uuid FROM db32_dial)), now() + interval '31 minutes',
  'a member who dials 31 minutes gets exactly 31 minutes'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('d3', pg_temp.db32_photos(19), p_timer => 'custom', p_minutes => 4)$$, 'PT400', NULL,
  'the dial starts at 5 minutes ("Post now" is below that)'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('d3', pg_temp.db32_photos(19), p_timer => 'custom', p_minutes => 1441)$$, 'PT400', NULL,
  'and ends at 24 hours'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('d3', pg_temp.db32_photos(19), p_timer => 'custom')$$, 'PT400', NULL, 'a custom timer needs its minutes'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('d3', pg_temp.db32_photos(19), p_minutes => 31)$$, 'PT400', NULL, 'minutes go only with the custom timer'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('d3', pg_temp.db32_photos(19), p_timer => 'custom', p_minutes => 31, p_post_now => true)$$, 'PT400', NULL,
  'nor with "Post now"'
);
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('d3', pg_temp.db32_photos(19), p_timer => '1_hour')$$, 'PT400', NULL, 'the old fixed choices are gone'
);

-- DB-62: a post with a risky word waits for a person (FR-POST-06), with its reason.
CREATE TEMP TABLE db32_risky AS
SELECT pg_temp.db32_post('e1', pg_temp.db32_photos(20), p_text => 'Total s.c.a.m, avoid') AS r;
SELECT is((SELECT r ->> 'status' FROM db32_risky), 'held', 'a post with a risky word is held');
SELECT is((SELECT held_reason FROM app.posts WHERE id = (SELECT (r ->> 'post')::uuid FROM db32_risky)), 'risky_words',
  'with the reason risky_words');

-- Pauses, read-only mode, limits and who may call.
UPDATE app.member_private SET posting_paused_until = now() + interval '2 days' WHERE member_id = '00000000-0000-4000-8000-000000003201';
SELECT is(
  pg_temp.db32_post('cf', pg_temp.db32_photos(15)),
  jsonb_build_object('status', 'posting_paused', 'posting_paused_until', private.lagos_date(now() + interval '2 days')),
  'a paused member can''t post, and sees until when as a date'
);
UPDATE app.member_private SET posting_paused_until = NULL WHERE member_id = '00000000-0000-4000-8000-000000003201';
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'read_only';
SELECT is(pg_temp.db32_post('cf', pg_temp.db32_photos(15)) ->> 'status', 'read_only', 'no posts while the app is read-only');
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
DELETE FROM app.rate_buckets WHERE action = 'create_post';
UPDATE app.rate_limits SET max_count = 1 WHERE action = 'create_post';
SELECT is(pg_temp.db32_post('cf', pg_temp.db32_photos(15)) ->> 'status', 'scheduled', 'one post in the window');
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('d0', pg_temp.db32_photos(16))$$, 'PT429', 'too many', 'posts are rate-limited'
);
UPDATE app.members SET status = 'banned' WHERE id = '00000000-0000-4000-8000-000000003202';
SELECT pg_temp.db32_as('3202');
SELECT throws_ok(
  $$SELECT pg_temp.db32_post('d1', pg_temp.db32_photos(16), p_acting => '3202')$$, 'PT401', 'signed out', 'a banned member can''t post'
);
SELECT ok(
  NOT has_function_privilege('anon', 'api.create_post(uuid, uuid, uuid, jsonb, text, text, text[], text, text, uuid, uuid[], text, integer, boolean, date)', 'EXECUTE')
    AND NOT has_function_privilege('service_role', 'api.create_post(uuid, uuid, uuid, jsonb, text, text, text[], text, text, uuid, uuid[], text, integer, boolean, date)', 'EXECUTE'),
  'guests and the service key can''t post'
);

SELECT * FROM finish();
ROLLBACK;
