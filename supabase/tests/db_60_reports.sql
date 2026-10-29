-- DB-60 reports (F-15): only what the reporter can see, one item per target, 20 a day, safety
-- reports alert the founders, and the safety hide needs 2 established accounts (RV1-26, T-16).
BEGIN;
SELECT plan(48);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'report';

-- Members 1, 2, 5 and 6 are established (30 days old); 3 posts; 4 is 2 days old; 7 is banned.
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000060' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000060' || lpad(n::text, 2, '0')
FROM generate_series(1, 7) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000061' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000060' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 7) AS n;
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username, created_at, status)
SELECT ('00000000-0000-4000-8000-0000000060' || lpad(n::text, 2, '0'))::uuid, 'db60_' || n,
       now() - CASE WHEN n = 4 THEN interval '2 days' ELSE interval '30 days' END,
       CASE WHEN n = 7 THEN 'banned' ELSE 'active' END
FROM generate_series(1, 7) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db60_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000060' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.as_member(p_n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object(
    'sub', pg_temp.m(p_n), 'session_id', ('00000000-0000-4000-8000-0000000061' || lpad(p_n::text, 2, '0'))::uuid, 'role', 'authenticated'
  )::text, true);
$$;
CREATE FUNCTION pg_temp.id(p_label text) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT md5('db60:' || p_label)::uuid
$$;
CREATE FUNCTION pg_temp.item(p_ref uuid) RETURNS uuid LANGUAGE sql AS $$
  SELECT id FROM app.moderation_items WHERE ref = p_ref AND status = 'open'
$$;

-- A live place, and a pending one member 3 added.
INSERT INTO app.places (id, name, category_id, geom, source, status, added_by)
VALUES
  (pg_temp.id('live'), 'DB-60 place', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.47, 6.44), 4326), 'team', 'live', NULL),
  (pg_temp.id('pending'), 'DB-60 pending', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.48, 6.44), 4326), 'member', 'pending', pg_temp.m(3));

-- Member 3's posts: public ones for each test, one for friends only (nobody is their friend),
-- one on a list with a comment, and member 1's own.
SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, status, publish_at, published_on, day_rank)
SELECT pg_temp.id(label), pg_temp.id(label), pg_temp.m(author), pg_temp.id('live'), audience, 'live', now(), current_date, 0
FROM (VALUES ('public', 3, 'public'), ('hide', 3, 'public'),
             ('photo_post', 3, 'public'), ('friends', 3, 'friends'), ('own', 1, 'public')) AS p (label, author, audience);
SELECT set_config('now.bulk_mode', '', true);
INSERT INTO app.photos (id, owner_id, status) VALUES (pg_temp.id('photo'), pg_temp.m(3), 'attached'), (pg_temp.id('avatar'), pg_temp.m(3), 'attached');
INSERT INTO app.post_photos (post_id, photo_id, position, location_result) VALUES (pg_temp.id('photo_post'), pg_temp.id('photo'), 1, 'unknown');
UPDATE app.members SET photo_id = pg_temp.id('avatar') WHERE id = pg_temp.m(3);
INSERT INTO app.comments (id, post_id, author_id, text, status) VALUES
  (pg_temp.id('comment'), pg_temp.id('public'), pg_temp.m(2), 'rude words', 'live'),
  (pg_temp.id('held_comment'), pg_temp.id('public'), pg_temp.m(2), 'held words', 'held');

SELECT ok(
  NOT has_function_privilege('anon', 'api.report(text, uuid, text, text)', 'EXECUTE')
    AND has_function_privilege('authenticated', 'api.report(text, uuid, text, text)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'private.queue_review(text, uuid, text)', 'EXECUTE')
    AND NOT has_table_privilege('authenticated', 'app.reports', 'SELECT')
    AND NOT has_table_privilege('service_role', 'app.moderation_items', 'SELECT'),
  'only members report, through api.report; nobody reads the tables directly'
);

SELECT pg_temp.as_member(1);

-- A plain report.
SELECT is(api.report('post', pg_temp.id('public'), 'spam', 'keeps posting ads') ->> 'status', 'received', 'a member reports a post they can see');
SELECT ok(
  (SELECT due_at BETWEEN now() + interval '23 hours' AND now() + interval '25 hours' AND NOT safety AND source = 'report'
   FROM app.moderation_items WHERE id = pg_temp.item(pg_temp.id('public'))),
  'it opens an item due within 24 hours'
);
SELECT is(api.report('post', pg_temp.id('public'), 'hate', NULL) ->> 'status', 'received', 'reporting it again is accepted');
SELECT is((SELECT count(*) FROM app.reports WHERE item_id = pg_temp.item(pg_temp.id('public'))), 1::bigint, 'but kept once');
SELECT is((SELECT reason FROM app.reports WHERE item_id = pg_temp.item(pg_temp.id('public'))), 'spam', 'with the first reason');
SELECT pg_temp.as_member(2);
SELECT is(api.report('post', pg_temp.id('public'), 'false_info', NULL) ->> 'status', 'received', 'another member reports it too');
SELECT is((SELECT count(*) FROM app.moderation_items WHERE ref = pg_temp.id('public')), 1::bigint, 'into the same item');
SELECT is((SELECT count(*) FROM app.reports WHERE item_id = pg_temp.item(pg_temp.id('public'))), 2::bigint, 'as a second report');
SELECT is((SELECT status FROM app.posts WHERE id = pg_temp.id('public')), 'live', 'nothing is removed by reports (T-16)');

-- What can't be reported.
SELECT pg_temp.as_member(1);
SELECT throws_ok(format('SELECT api.report(%L, %L, %L, NULL)', 'post', pg_temp.id('public'), 'under_18'), 'PT400', NULL, 'a reason must fit the target');
SELECT throws_ok(format('SELECT api.report(%L, %L, %L, NULL)', 'member', pg_temp.id('public'), 'spam'), 'PT400', NULL, 'an unknown target type is a bad request');
SELECT throws_ok(format('SELECT api.report(%L, %L, %L, NULL)', 'post', pg_temp.id('public'), 'boring'), 'PT400', NULL, 'and an unknown reason');
SELECT throws_ok(format('SELECT api.report(%L, %L, %L, %L)', 'post', pg_temp.id('public'), 'spam', repeat('a', 501)), 'PT400', NULL, 'a note over 500 characters is refused');
SELECT throws_ok(format('SELECT api.report(%L, %L, %L, %L)', 'post', pg_temp.id('public'), 'spam', 'a' || chr(8203) || 'b'), 'PT400', NULL, 'and one with hidden characters');
SELECT throws_ok(format('SELECT api.report(%L, %L, %L, NULL)', 'post', pg_temp.id('own'), 'spam'), 'PT400', NULL, 'nobody reports their own post');
SELECT throws_ok(format('SELECT api.report(%L, %L, %L, NULL)', 'post', pg_temp.id('friends'), 'spam'), 'PT404', NULL, 'a post the member can''t see is not found');
SELECT throws_ok(format('SELECT api.report(%L, %L, %L, NULL)', 'post', pg_temp.id('nothing'), 'spam'), 'PT404', NULL, 'the same as a missing one');
SELECT throws_ok(format('SELECT api.report(%L, %L, %L, NULL)', 'comment', pg_temp.id('held_comment'), 'harassment'), 'PT404', NULL, 'a held comment is not found');
SELECT throws_ok(format('SELECT api.report(%L, %L, %L, NULL)', 'place', pg_temp.id('pending'), 'home_address'), 'PT404', NULL, 'nor another member''s unchecked place');

-- Each kind of target.
SELECT is(api.report('comment', pg_temp.id('comment'), 'harassment', NULL) ->> 'status', 'received', 'a comment can be reported');
SELECT is(api.report('photo', pg_temp.id('photo'), 'in_this_photo', NULL) ->> 'status', 'received', 'so can a post''s photo, by someone in it (FR-MOD-02)');
SELECT is(api.report('photo', pg_temp.id('avatar'), 'sexual', NULL) ->> 'status', 'received', 'and a profile photo');
SELECT is(api.report('profile', pg_temp.m(4), 'under_18', NULL) ->> 'status', 'received', 'a member can be reported as under 18 (FR-MOD-07)');
SELECT is(api.report('profile', pg_temp.m(7), 'threat', NULL) ->> 'status', 'received', 'whatever state the account is in');
SELECT is(api.report('place', pg_temp.id('live'), 'spam', NULL) ->> 'status', 'received', 'and a place');
SELECT is(
  (SELECT array_agg(kind ORDER BY kind) FROM app.moderation_items WHERE source = 'report'),
  ARRAY['comment', 'photo', 'photo', 'place', 'post', 'profile', 'profile'],
  'each target has its own item'
);

-- Safety reports alert the founders at once.
SELECT ok(
  (SELECT safety AND due_at <= now() FROM app.moderation_items WHERE id = pg_temp.item(pg_temp.m(7))),
  'a safety report makes its item due now'
);
SELECT is(
  (SELECT count(*) FROM app.founder_alerts WHERE kind = 'threat' AND ref = pg_temp.item(pg_temp.m(7))),
  1::bigint, 'and alerts both founders, naming only the item'
);
SELECT is(api.report('post', pg_temp.id('public'), 'stalking', NULL) ->> 'status', 'received', 'a safety reason after an ordinary one');
SELECT is((SELECT reason FROM app.reports WHERE item_id = pg_temp.item(pg_temp.id('public')) AND reporter_id = pg_temp.m(1)), 'stalking', 'replaces it, so a threat isn''t lost behind spam');
SELECT is((SELECT count(*) FROM app.founder_alerts WHERE kind = 'stalking'), 1::bigint, 'and alerts the founders');
SELECT is((SELECT status FROM app.posts WHERE id = pg_temp.id('public')), 'live', 'one safety report hides nothing');

-- The safety hide: 2 established accounts.
SELECT pg_temp.as_member(4);
SELECT is(api.report('post', pg_temp.id('hide'), 'threat', NULL) ->> 'status', 'received', 'a 2-day-old account reports a threat');
SELECT pg_temp.as_member(1);
SELECT is(api.report('post', pg_temp.id('hide'), 'threat', NULL) ->> 'status', 'received', 'an established member reports it too');
SELECT is((SELECT status FROM app.posts WHERE id = pg_temp.id('hide')), 'live', 'a young account doesn''t count towards the hide');
SELECT pg_temp.as_member(2);
SELECT is(api.report('photo', pg_temp.id('photo'), 'illegal_image', NULL) ->> 'status', 'received', 'a photo report counts for its post');
SELECT pg_temp.as_member(5);
SELECT is(api.report('post', pg_temp.id('photo_post'), 'child_safety', NULL) ->> 'status', 'received', 'a second established account reports the post');
SELECT is((SELECT status FROM app.posts WHERE id = pg_temp.id('photo_post')), 'hidden', 'so it is hidden pending review');
SELECT is((SELECT action FROM app.moderation_actions WHERE item_id = pg_temp.item(pg_temp.id('photo_post'))), 'safety_hide', 'and the hide is recorded on the item');
SELECT pg_temp.as_member(6);
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'safety_hide';
SELECT is(api.report('post', pg_temp.id('hide'), 'threat', NULL) ->> 'status', 'received', 'with the hide switched off, a second established report');
SELECT is((SELECT status FROM app.posts WHERE id = pg_temp.id('hide')), 'live', 'hides nothing');

-- 20 a day; read-only mode.
UPDATE app.rate_limits SET max_count = 1 WHERE action = 'report';
SELECT throws_ok(format('SELECT api.report(%L, %L, %L, NULL)', 'place', pg_temp.id('live'), 'spam'), 'PT429', NULL, 'reports are rate-limited');
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'read_only';
SELECT is(api.report('place', pg_temp.id('live'), 'spam', NULL) ->> 'status', 'read_only', 'nothing is taken in read-only mode');

-- queue_review, and keeping items 12 months after closing.
INSERT INTO app.review_kinds (kind, due_hours) VALUES ('test_review', 48);
SELECT throws_ok($$SELECT private.queue_review('nonsense', gen_random_uuid(), NULL)$$, 'P0001', NULL, 'queue_review refuses an unknown kind');
SELECT is(
  private.queue_review('test_review', pg_temp.id('r'), 'import match unclear'),
  private.queue_review('test_review', pg_temp.id('r'), 'import match unclear'),
  'the same review while open is one item'
);
UPDATE app.moderation_items SET status = 'closed', closed_at = now() - interval '13 months' WHERE kind IN ('place', 'comment');
UPDATE app.moderation_items SET legal_hold = true WHERE kind = 'comment';
SELECT is(private.purge_moderation(), 1, 'the daily job deletes items closed over 12 months ago, unless on legal hold');
SELECT is(
  (SELECT count(*) FROM app.reports AS report JOIN app.moderation_items AS item ON item.id = report.item_id WHERE item.kind = 'place'),
  0::bigint, 'with their reports'
);

SELECT * FROM finish();
ROLLBACK;
