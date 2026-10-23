-- DB-44 notifications: a row first and a push carrying only its ID (NFR-SEC-18); switches
-- (FR-NOT-02), quiet hours except security messages, one "posted near you" a day; every read and
-- every push checks again that the member may still see it (T-23); safety alerts to the founders;
-- nothing reachable by guests or straight from the API.
BEGIN;
SELECT plan(70);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'notification_settings';

INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000044' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000044' || lpad(n::text, 2, '0')
FROM generate_series(1, 5) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000045' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000044' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 5) AS n;
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-0000000044' || lpad(n::text, 2, '0'))::uuid, 'db44_' || n FROM generate_series(1, 5) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db44_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000044' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.as_member(p_n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object(
    'sub', pg_temp.m(p_n), 'session_id', ('00000000-0000-4000-8000-0000000045' || lpad(p_n::text, 2, '0'))::uuid, 'role', 'authenticated'
  )::text, true);
$$;
-- Made-up Expo push tokens for the tests.
CREATE FUNCTION pg_temp.tok(p_tag text) RETURNS text LANGUAGE sql AS $$
  SELECT 'ExponentPushToken[db44' || p_tag || ']';
$$;
CREATE FUNCTION pg_temp.as_server() RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', '', true);
$$;
-- A real time zone where it is now the given hour, so quiet hours can be tested at any time of day.
CREATE FUNCTION pg_temp.zone_at(p_hour int) RETURNS text LANGUAGE sql AS $$
  SELECT zone FROM (
    SELECT 'Etc/GMT' || CASE WHEN off > 0 THEN '-' || off WHEN off < 0 THEN '+' || (-off) ELSE '' END AS zone
    FROM generate_series(-12, 14) AS off
  ) AS zones
  WHERE extract(hour FROM now() AT TIME ZONE zone) = p_hour
  LIMIT 1;
$$;
UPDATE app.member_private SET time_zone = pg_temp.zone_at(12) WHERE member_id IN (SELECT id FROM app.members WHERE username LIKE 'db44_%');
CREATE FUNCTION pg_temp.notes(p_member int) RETURNS bigint LANGUAGE sql AS $$
  SELECT count(*) FROM app.notifications WHERE member_id = pg_temp.m(p_member);
$$;
CREATE FUNCTION pg_temp.queued() RETURNS bigint LANGUAGE sql AS $$
  SELECT count(*) FROM pgmq.q_push;
$$;

INSERT INTO app.places (id, name, category_id, geom, source, status)
VALUES ('00000000-0000-4000-8000-000000004701', 'Notified', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.41, 6.44), 4326), 'team', 'live');
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, publish_at)
SELECT ('00000000-0000-4000-8000-0000000046' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000049' || lpad(n::text, 2, '0'))::uuid,
       pg_temp.m(CASE WHEN n <= 2 THEN 1 ELSE 5 END), '00000000-0000-4000-8000-000000004701', 'public', now() + interval '1 hour'
FROM generate_series(1, 4) AS n;
CREATE FUNCTION pg_temp.post(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000046' || lpad(p_n::text, 2, '0'))::uuid;
$$;
DELETE FROM pgmq.q_push;
DELETE FROM pgmq.q_founder_alerts;

-- Nobody reaches the tables or the queues straight from the API.
SELECT ok(
  NOT has_function_privilege('anon', 'api.get_notifications(text)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'admin_api.claim_pushes(integer)', 'EXECUTE')
    AND has_function_privilege('service_role', 'admin_api.claim_pushes(integer)', 'EXECUTE')
    AND NOT has_function_privilege('service_role', 'private.notify(uuid,text,uuid,uuid)', 'EXECUTE')
    AND NOT has_table_privilege('authenticated', 'app.notifications', 'SELECT')
    AND NOT has_table_privilege('authenticated', 'app.push_tokens', 'SELECT')
    AND NOT has_table_privilege('service_role', 'app.founder_alerts', 'SELECT'),
  'guests get nothing, members only their own calls, the server only the queue calls'
);
SELECT ok(
  NOT has_schema_privilege('anon', 'pgmq', 'USAGE')
    AND NOT has_schema_privilege('authenticated', 'pgmq', 'USAGE')
    AND NOT has_schema_privilege('service_role', 'pgmq', 'USAGE')
    AND NOT has_table_privilege('authenticated', 'pgmq.q_push', 'SELECT')
    AND NOT has_table_privilege('anon', 'pgmq.q_founder_alerts', 'SELECT'),
  'and nobody reads the queues'
);

-- A row first; a push only for a member with a phone.
INSERT INTO app.follows (follower_id, followed_id) VALUES (pg_temp.m(2), pg_temp.m(1));
SELECT private.notify(pg_temp.m(1), 'new_follower', pg_temp.m(2));
SELECT is(
  (SELECT row(type, ref, actor_id, seen)::text FROM app.notifications WHERE member_id = pg_temp.m(1)),
  row('new_follower', pg_temp.m(2), pg_temp.m(2), false)::text,
  'a new follower is a notification, with who it was'
);
SELECT is(pg_temp.queued(), 0::bigint, 'with no phone registered, no push');

SELECT pg_temp.as_member(1);
SELECT is(api.register_push_token(pg_temp.tok('aaaaaaaaaaaaaaaa01')) ->> 'status', 'registered', 'a member registers their phone');
SELECT is(api.register_push_token(pg_temp.tok('aaaaaaaaaaaaaaaa01')) ->> 'status', 'registered', 'twice is the same as once');
SELECT is((SELECT count(*) FROM app.push_tokens WHERE member_id = pg_temp.m(1)), 1::bigint, 'one phone');
SELECT throws_ok($$SELECT api.register_push_token('not-a-token')$$, 'PT400', NULL, 'only an Expo push token is taken');
SELECT pg_temp.as_server();

SELECT private.notify(pg_temp.m(1), 'like', pg_temp.post(1), pg_temp.m(2));
INSERT INTO app.likes (post_id, member_id) VALUES (pg_temp.post(1), pg_temp.m(2));
SELECT is(pg_temp.queued(), 1::bigint, 'a like on their post is pushed');
SELECT is(
  (SELECT array_agg(key) FROM pgmq.q_push, jsonb_object_keys(message) AS key),
  ARRAY['notification'], 'and the push carries the notification''s ID and nothing else'
);
SELECT private.notify(pg_temp.m(1), 'like', pg_temp.post(1), pg_temp.m(2));
SELECT is(pg_temp.notes(1), 2::bigint, 'the same like again within a day is not a second notification');
SELECT private.notify(pg_temp.m(1), 'like', pg_temp.post(1), pg_temp.m(1));
SELECT is(pg_temp.notes(1), 2::bigint, 'liking their own post tells them nothing');
SELECT throws_ok(
  format('SELECT private.notify(%L, %L, %L)', pg_temp.m(1), 'followed', pg_temp.m(2)),
  'P0001', 'notify: unknown notification type', 'an unknown type is refused'
);
SELECT throws_ok(
  format('SELECT private.notify(%L, %L, %L)', pg_temp.m(1), 'like', pg_temp.post(1)),
  'P0001', 'notify: like needs who did it', 'a like needs who liked'
);

-- Who gets nothing.
SELECT private.set_member_status(pg_temp.m(4), 'banned');
SELECT private.notify(pg_temp.m(4), 'new_follower', pg_temp.m(2));
SELECT is(pg_temp.notes(4), 0::bigint, 'a banned member gets nothing');
INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES (pg_temp.m(1), pg_temp.m(3), pg_temp.m(1)), (pg_temp.m(3), pg_temp.m(1), pg_temp.m(1));
SELECT private.notify(pg_temp.m(1), 'new_follower', pg_temp.m(3));
SELECT is(pg_temp.notes(1), 2::bigint, 'nor from someone blocked either way');
DELETE FROM app.block_pairs WHERE blocker_id = pg_temp.m(1) AND pg_temp.m(3) IN (a_id, b_id);
SELECT private.notify(pg_temp.m(5), 'new_follower', pg_temp.m(4));
SELECT is(pg_temp.notes(5), 0::bigint, 'nor from a banned member');

-- Switches (FR-NOT-02).
SELECT pg_temp.as_member(1);
SELECT is(
  api.set_notification_prefs(ARRAY['like', 'like', 'follow_request']) -> 'notifications_off',
  '["follow_request", "like"]'::jsonb, 'a member switches types off'
);
SELECT is(api.get_settings() -> 'notifications_off', '["follow_request", "like"]'::jsonb, 'and sees it in their settings');
SELECT throws_ok($$SELECT api.set_notification_prefs(ARRAY['post_held'])$$, 'PT400', NULL, 'a held post can''t be switched off');
SELECT throws_ok($$SELECT api.set_notification_prefs(ARRAY['new_sign_in'])$$, 'PT400', NULL, 'nor a security message');
SELECT throws_ok($$SELECT api.set_notification_prefs(NULL)$$, 'PT400', NULL, 'nor nothing at all');
SELECT pg_temp.as_server();
SELECT private.notify(pg_temp.m(1), 'like', pg_temp.post(2), pg_temp.m(5));
SELECT is(pg_temp.notes(1), 2::bigint, 'a switched-off type makes nothing');
SELECT pg_temp.as_member(1);
SELECT is(api.set_notification_prefs('{}') -> 'notifications_off', '[]'::jsonb, 'an empty list switches everything back on');
SELECT pg_temp.as_server();

-- Quiet hours on the member's own clock, except security messages.
UPDATE app.member_private SET time_zone = pg_temp.zone_at(23) WHERE member_id = pg_temp.m(1);
DELETE FROM pgmq.q_push;
INSERT INTO app.comments (id, post_id, author_id, text) VALUES ('00000000-0000-4000-8000-000000004801', pg_temp.post(1), pg_temp.m(3), 'Nice spot');
SELECT private.notify(pg_temp.m(1), 'comment', '00000000-0000-4000-8000-000000004801');
SELECT is(
  (SELECT actor_id FROM app.notifications WHERE member_id = pg_temp.m(1) AND type = 'comment'), pg_temp.m(3),
  'at 23:00 their time a comment is still a notification, from its author'
);
SELECT is(pg_temp.queued(), 0::bigint, 'but not pushed');
SELECT private.notify(pg_temp.m(1), 'new_sign_in', NULL);
SELECT is(pg_temp.queued(), 1::bigint, 'a security message is pushed even then');
SELECT is(private.in_quiet_hours(pg_temp.zone_at(7), now()), true, '07:00 is quiet');
SELECT is(private.in_quiet_hours(pg_temp.zone_at(8), now()), false, '08:00 is not');
SELECT is(private.in_quiet_hours(pg_temp.zone_at(21), now()), false, 'nor is 21:00');
SELECT is(
  private.member_clock('Mars/Olympus_Mons', '2026-10-23 12:00:00+00'), '2026-10-23 13:00:00'::timestamp,
  'a time zone that isn''t real counts as Lagos'
);
UPDATE app.member_private SET time_zone = pg_temp.zone_at(12) WHERE member_id = pg_temp.m(1);

-- "Posted near you": at most once a day, never from someone muted.
INSERT INTO app.mutes (member_id, muted_id) VALUES (pg_temp.m(2), pg_temp.m(5));
SELECT private.notify(pg_temp.m(2), 'posted_near_you', pg_temp.post(3));
SELECT is(pg_temp.notes(2), 0::bigint, '"posted near you" never comes from someone muted');
SELECT private.notify(pg_temp.m(3), 'posted_near_you', pg_temp.post(3));
SELECT private.notify(pg_temp.m(3), 'posted_near_you', pg_temp.post(4));
SELECT is(pg_temp.notes(3), 1::bigint, 'and at most once a day');

-- The list: newest first, dates only, only what the member may still see.
SELECT private.notify(pg_temp.m(1), 'did_you_go', '00000000-0000-4000-8000-000000004701');
SELECT private.notify(pg_temp.m(1), 'post_held', pg_temp.post(2));
SELECT private.notify(pg_temp.m(1), 'follow_request', pg_temp.m(5));
SELECT private.notify(pg_temp.m(1), 'posted_near_you', pg_temp.post(3));
UPDATE app.notifications
SET created_at = now() - (array_position(
  ARRAY['did_you_go', 'new_sign_in', 'comment', 'like', 'post_held', 'follow_request', 'posted_near_you', 'new_follower'], type
) || ' minutes')::interval
WHERE member_id = pg_temp.m(1);
UPDATE app.notifications SET created_at = now() - interval '91 days' WHERE member_id = pg_temp.m(1) AND type = 'new_follower';

SELECT pg_temp.as_member(1);
CREATE TEMP TABLE db44_first AS SELECT api.get_notifications(NULL) AS r;
SELECT is(
  (SELECT array_agg(item ->> 'type' ORDER BY ord) FROM db44_first, jsonb_array_elements(r -> 'notifications') WITH ORDINALITY AS list(item, ord)),
  ARRAY['did_you_go', 'new_sign_in', 'comment', 'like', 'post_held'],
  'newest first; a follow request no longer waiting, "posted near you" (until can_view) and anything past 90 days left out'
);
SELECT is(
  (SELECT r -> 'notifications' -> 3 FROM db44_first),
  jsonb_build_object(
    'id', (SELECT id FROM app.notifications WHERE member_id = pg_temp.m(1) AND type = 'like'), 'type', 'like',
    'on', private.lagos_date(), 'new', true, 'actor', jsonb_build_object('username', 'db44_2', 'display_name', NULL),
    'post', pg_temp.post(1), 'comment', NULL, 'place', NULL
  ),
  'each with its day, who did it by username, and the post to open'
);
SELECT ok((SELECT r::text NOT LIKE '%' || pg_temp.m(2) || '%' FROM db44_first), 'never a member''s internal ID');
SELECT is(
  (SELECT bool_or((item ->> 'new')::boolean) FROM jsonb_array_elements(api.get_notifications(NULL) -> 'notifications') AS item),
  false, 'opening the list marks them seen'
);
SELECT pg_temp.as_server();

-- Losing access takes the notification away (T-23).
INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES (pg_temp.m(1), pg_temp.m(3), pg_temp.m(3)), (pg_temp.m(3), pg_temp.m(1), pg_temp.m(3));
DELETE FROM app.likes WHERE post_id = pg_temp.post(1) AND member_id = pg_temp.m(2);
SELECT pg_temp.as_member(1);
SELECT is(
  (SELECT count(*) FROM app.notifications WHERE member_id = pg_temp.m(1) AND type IN ('comment', 'like')), 2::bigint,
  'the rows are still there'
);
SELECT is(
  (SELECT array_agg(item ->> 'type' ORDER BY ord) FROM jsonb_array_elements(api.get_notifications(NULL) -> 'notifications') WITH ORDINALITY AS list(item, ord)),
  ARRAY['did_you_go', 'new_sign_in', 'post_held'],
  'a comment from someone who then blocked them, and a like taken back, are gone'
);
SELECT pg_temp.as_server();
DELETE FROM app.block_pairs WHERE blocker_id = pg_temp.m(3);
UPDATE app.comments SET status = 'hidden' WHERE id = '00000000-0000-4000-8000-000000004801';
INSERT INTO app.follows (follower_id, followed_id) VALUES (pg_temp.m(5), pg_temp.m(1));
SELECT private.notify(pg_temp.m(1), 'follow_back', pg_temp.m(5));
UPDATE app.notifications SET created_at = now() - interval '30 seconds' WHERE member_id = pg_temp.m(1) AND type = 'follow_back';
SELECT pg_temp.as_member(1);
SELECT is(
  (SELECT array_agg(item ->> 'type' ORDER BY ord) FROM jsonb_array_elements(api.get_notifications(NULL) -> 'notifications') WITH ORDINALITY AS list(item, ord)),
  ARRAY['follow_back', 'did_you_go', 'new_sign_in', 'post_held'],
  'a hidden comment stays gone after the block is lifted; a follow-back shows'
);
DELETE FROM app.follows WHERE follower_id = pg_temp.m(5) AND followed_id = pg_temp.m(1);
SELECT is(
  (SELECT count(*) FROM jsonb_array_elements(api.get_notifications(NULL) -> 'notifications') AS item WHERE item ->> 'type' = 'follow_back'),
  0::bigint, 'and goes when they stop following'
);
SELECT pg_temp.as_member(2);
SELECT is(api.get_notifications(NULL) -> 'notifications', '[]'::jsonb, 'another member sees none of them');
SELECT pg_temp.as_server();

-- Pages of 50 behind a cursor bound to the member.
INSERT INTO app.notifications (member_id, type, ref, created_at)
SELECT pg_temp.m(5), 'did_you_go', '00000000-0000-4000-8000-000000004701', now() - (n || ' hours')::interval FROM generate_series(1, 60) AS n;
SELECT pg_temp.as_member(5);
CREATE TEMP TABLE db44_page AS SELECT api.get_notifications(NULL) AS r;
SELECT is((SELECT jsonb_array_length(r -> 'notifications') FROM db44_page), 50, '50 a page');
SELECT is(
  jsonb_array_length(api.get_notifications((SELECT r ->> 'next' FROM db44_page)) -> 'notifications'), 10,
  'and the rest behind the cursor'
);
SELECT pg_temp.as_member(1);
SELECT throws_ok(format('SELECT api.get_notifications(%L)', (SELECT r ->> 'next' FROM db44_page)), 'PT400', NULL, 'another member can''t use the cursor');
SELECT pg_temp.as_server();

-- Phones move with whoever signs in, and leave at sign-out.
SELECT pg_temp.as_member(2);
SELECT api.register_push_token(pg_temp.tok('aaaaaaaaaaaaaaaa01'));
SELECT is((SELECT member_id FROM app.push_tokens WHERE token = pg_temp.tok('aaaaaaaaaaaaaaaa01')), pg_temp.m(2), 'a phone registered by another member moves to them');
SELECT is(
  (SELECT ids[1] FROM app.revocation_log WHERE kind = 'push_token_removed' ORDER BY id DESC LIMIT 1), pg_temp.m(1),
  'logged as taken from the first member'
);
SELECT api.register_push_token(pg_temp.tok('bbbbbbbbbbbbbbb' || lpad(n::text, 3, '0'))) FROM generate_series(1, 11) AS n;
SELECT is((SELECT count(*) FROM app.push_tokens WHERE member_id = pg_temp.m(2)), 10::bigint, 'at most 10 phones a member');
SELECT pg_temp.as_member(1);
SELECT is(
  api.remove_push_token((SELECT token FROM app.push_tokens WHERE member_id = pg_temp.m(2) ORDER BY token LIMIT 1)) ->> 'status', 'removed',
  'removing someone else''s phone is a no-op'
);
SELECT is((SELECT count(*) FROM app.push_tokens WHERE member_id = pg_temp.m(2)), 10::bigint, 'and changes nothing');
SELECT pg_temp.as_member(2);
SELECT ok(
  (SELECT bool_and(token <> pg_temp.tok('aaaaaaaaaaaaaaaa01')) FROM app.push_tokens WHERE member_id = pg_temp.m(2))
    AND EXISTS (SELECT 1 FROM app.push_tokens WHERE token = pg_temp.tok('bbbbbbbbbbbbbbb011')),
  'the phone seen longest ago goes first'
);
-- Member 2 has made a dozen changes this hour; a limit of 1 is long used up.
UPDATE app.rate_limits SET max_count = 1 WHERE action = 'notification_settings';
SELECT api.remove_push_token(pg_temp.tok('bbbbbbbbbbbbbbb011'));
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'notification_settings';
SELECT is((SELECT count(*) FROM app.push_tokens WHERE member_id = pg_temp.m(2)), 9::bigint, 'signing out removes this phone, even past the rate limit');
SELECT pg_temp.as_server();

-- The jobs function's side: pushes re-checked when sent.
DELETE FROM pgmq.q_push;
DELETE FROM app.push_tokens;
INSERT INTO app.push_tokens (member_id, token) VALUES (pg_temp.m(1), pg_temp.tok('cccccccccccccccc01'));
INSERT INTO app.likes (post_id, member_id) VALUES (pg_temp.post(2), pg_temp.m(5));
SELECT private.notify(pg_temp.m(1), 'like', pg_temp.post(2), pg_temp.m(5));
SELECT private.notify(pg_temp.m(1), 'follow_back', pg_temp.m(2));
SELECT private.notify(pg_temp.m(1), 'follow_request', pg_temp.m(4));
INSERT INTO app.follow_requests (requester_id, target_id) VALUES (pg_temp.m(3), pg_temp.m(1));
SELECT private.notify(pg_temp.m(1), 'follow_request', pg_temp.m(3));
DELETE FROM app.likes WHERE post_id = pg_temp.post(2) AND member_id = pg_temp.m(5);
SELECT pg_temp.as_member(1);
SELECT api.set_notification_prefs(ARRAY['follow_request']);
SELECT pg_temp.as_server();
SELECT is(pg_temp.queued(), 3::bigint, 'three pushes queued');
CREATE TEMP TABLE db44_claim AS SELECT admin_api.claim_pushes(10) AS r;
SELECT is(
  (SELECT jsonb_agg(item - 'message' - 'notification') FROM db44_claim, jsonb_array_elements(r) AS item),
  jsonb_build_array(jsonb_build_object('type', 'follow_back', 'tokens', jsonb_build_array(pg_temp.tok('cccccccccccccccc01')))),
  'the server gets the type and the phones; a like taken back, or a type switched off, before its push went is dropped'
);
SELECT is(pg_temp.queued(), 1::bigint, 'and the dropped ones leave the queue');
SELECT is(admin_api.finish_pushes(ARRAY[(SELECT (r -> 0 ->> 'message')::bigint FROM db44_claim)]), 1, 'a sent push is confirmed');
SELECT is(pg_temp.queued(), 0::bigint, 'and leaves the queue');
SELECT throws_ok($$SELECT admin_api.claim_pushes(0)$$, 'PT400', NULL, 'a claim needs a size');
SELECT is(admin_api.remove_push_tokens(ARRAY[pg_temp.tok('cccccccccccccccc01')]), 1, 'a dead token is removed');
SELECT is(
  ((SELECT ids FROM app.revocation_log WHERE kind = 'push_token_removed' ORDER BY id DESC LIMIT 1))[1], pg_temp.m(1),
  'and logged'
);

-- Safety alerts to both founders.
SELECT is(
  private.alert_founders('child_safety', '00000000-0000-4000-8000-0000000044ff'),
  private.alert_founders('child_safety', '00000000-0000-4000-8000-0000000044ff'),
  'the same alert twice within an hour is one alert'
);
SELECT is((SELECT count(*) FROM pgmq.q_founder_alerts), 1::bigint, 'queued once');
SELECT throws_ok($$SELECT private.alert_founders('gossip', NULL)$$, 'P0001', 'alert_founders: unknown kind', 'an unknown kind is refused');
SELECT private.alert_founders('threat', ('00000000-0000-4000-8000-0000000043' || lpad(n::text, 2, '0'))::uuid) FROM generate_series(1, 12) AS n;
SELECT is(
  (SELECT array_agg(row(queued, n)::text ORDER BY queued) FROM (SELECT queued, count(*) AS n FROM app.founder_alerts WHERE kind = 'threat' GROUP BY queued) AS counted),
  ARRAY['(f,2)', '(t,10)'], 'at most 10 of a kind an hour are sent; the rest are kept'
);
SELECT is((private.health_facts() ->> 'founder_alerts_held_back_last_day')::integer, 2, 'and the health check counts them');
DELETE FROM pgmq.q_founder_alerts WHERE message ->> 'alert' IN (SELECT id::text FROM app.founder_alerts WHERE kind = 'threat');
CREATE TEMP TABLE db44_alerts AS SELECT admin_api.claim_founder_alerts(10) AS r;
SELECT is(
  (SELECT (r -> 0) - 'message' - 'alert' FROM db44_alerts),
  '{"kind": "child_safety", "ref": "00000000-0000-4000-8000-0000000044ff"}'::jsonb,
  'the server gets the kind and the item to open'
);
SELECT is(admin_api.finish_founder_alerts(ARRAY[(SELECT (r -> 0 ->> 'message')::bigint FROM db44_alerts)]), 1, 'a sent alert is confirmed');
SELECT ok((SELECT sent_at IS NOT NULL FROM app.founder_alerts WHERE kind = 'child_safety'), 'and marked sent');

-- Retention and health.
SELECT is((private.cleanup() ->> 'old_notifications')::integer, 1, 'the daily clean-up removes notifications past 90 days');
SELECT ok(
  private.health_facts() ?& ARRAY['queue_oldest_minutes', 'queue_messages_read_over_5', 'pushes_given_up_last_day', 'founder_alerts_unsent'],
  'the health check sees the queues'
);

SELECT * FROM finish();
ROLLBACK;
