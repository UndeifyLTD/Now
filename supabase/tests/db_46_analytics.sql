-- DB-46 analytics: pseudonymous events only (AD-15, NFR-MAINT-02), no free text, never breaking a
-- feature; server facts from triggers; phone and share-page events capped; the weekly report's
-- measures leave out team accounts (FR-TEAM-03); beta rows deleted, reports kept (NFR-PRIV-07).
BEGIN;
SELECT plan(43);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';

INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000046' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000046' || lpad(n::text, 2, '0')
FROM generate_series(1, 4) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000047' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000046' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 4) AS n;
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
-- Members 1 and 2 joined 20 days ago, 4 just now; 3 is a team account.
INSERT INTO app.members (id, username, cohort, is_team, created_at)
SELECT ('00000000-0000-4000-8000-0000000046' || lpad(n::text, 2, '0'))::uuid, 'db46_' || n,
       CASE WHEN n = 3 THEN 'team' ELSE 'member' END, n = 3,
       CASE WHEN n = 4 THEN now() ELSE now() - interval '20 days' END
FROM generate_series(1, 4) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db46_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000046' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.aid(p_n int) RETURNS text LANGUAGE sql AS $$
  SELECT private.analytics_id(pg_temp.m(p_n));
$$;
CREATE FUNCTION pg_temp.as_member(p_n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object(
    'sub', pg_temp.m(p_n), 'session_id', ('00000000-0000-4000-8000-0000000047' || lpad(p_n::text, 2, '0'))::uuid, 'role', 'authenticated'
  )::text, true);
$$;
CREATE FUNCTION pg_temp.events(p_name text) RETURNS bigint LANGUAGE sql AS $$
  SELECT count(*) FROM analytics.events WHERE name = p_name;
$$;
DELETE FROM analytics.events;

SELECT ok(
  NOT has_table_privilege('authenticated', 'analytics.events', 'SELECT')
    AND NOT has_table_privilege('anon', 'analytics.weekly_reports', 'SELECT')
    AND NOT has_function_privilege('authenticated', 'private.log_event(text,jsonb,uuid)', 'EXECUTE')
    AND NOT has_function_privilege('service_role', 'private.weekly_report(date)', 'EXECUTE')
    AND has_function_privilege('anon', 'api.log_ui_events(jsonb)', 'EXECUTE')
    AND has_function_privilege('anon', 'api.log_share_page_open(boolean)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'api.log_share_page_open(boolean)', 'EXECUTE'),
  'nobody reads analytics from the API; only the two logging calls are open'
);

-- The pseudonymous ID.
SELECT ok(pg_temp.aid(1) ~ '^[0-9a-f]{64}$' AND pg_temp.aid(1) <> pg_temp.aid(2), 'each member has their own keyed hash');
SELECT is(pg_temp.aid(1), private.analytics_id(pg_temp.m(1)), 'and always the same one');

-- log_event.
SELECT private.log_event('profile_updated', '{"username_changed": true}', pg_temp.m(1));
SELECT is(
  (SELECT row(analytics_id = pg_temp.aid(1), cohort, props, on_date = private.lagos_date(), at IS NOT NULL)::text
   FROM analytics.events WHERE name = 'profile_updated'),
  row(true, 'member', '{"username_changed": true}'::jsonb, true, true)::text,
  'an event carries the hash, cohort, date and (in the beta) time'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM analytics.events WHERE row(analytics.events.*)::text LIKE '%' || pg_temp.m(1) || '%'),
  'and never the member ID'
);
SELECT lives_ok($$SELECT private.log_event('made_up_event', '{}')$$, 'an unknown event raises nothing');
SELECT is(pg_temp.events('made_up_event'), 0::bigint, 'and is dropped');
SELECT private.log_event('profile_updated', '{"note": "I live at 12 Admiralty Way"}', pg_temp.m(1));
SELECT private.log_event('profile_updated', '{"a": {"nested": true}}', pg_temp.m(1));
SELECT is(pg_temp.events('profile_updated'), 1::bigint, 'free text and nested values are never stored');
SELECT pg_temp.as_member(2);
SELECT set_config('request.headers', '{"x-now-platform": "Android"}', true);
SELECT private.log_event('post_created', '{"photos": 2, "location_matches": 1, "location_far_away": 0}');
SELECT is(
  (SELECT row(analytics_id = pg_temp.aid(2), props ->> 'platform')::text FROM analytics.events WHERE name = 'post_created'),
  '(t,android)', 'left out, the member is whoever is signed in; the phone''s platform is added'
);
SELECT set_config('request.headers', '', true);
SELECT set_config('request.jwt.claims', '', true);
SELECT set_config('now.bulk_mode', 'on', true);
SELECT private.log_event('profile_updated', '{}', pg_temp.m(1));
SELECT set_config('now.bulk_mode', 'off', true);
SELECT is(pg_temp.events('profile_updated'), 1::bigint, 'a bulk job with nobody signed in logs nothing');
UPDATE analytics.settings SET exact_times = false;
SELECT ok(NOT EXISTS (SELECT 1 FROM analytics.events WHERE at IS NOT NULL), 'turning exact times off clears those kept');
SELECT private.log_event('profile_updated', '{}', pg_temp.m(4));
SELECT ok(
  (SELECT at IS NULL AND on_date IS NOT NULL FROM analytics.events WHERE name = 'profile_updated' AND analytics_id = pg_temp.aid(4)),
  'and new events have the date only'
);
UPDATE analytics.settings SET exact_times = true;

-- Server facts from triggers.
INSERT INTO app.places (id, name, category_id, geom, source, status, added_by) VALUES
  ('00000000-0000-4000-8000-0000000048a1', 'Analytics Spot', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.41, 6.44), 4326), 'team', 'live', NULL),
  ('00000000-0000-4000-8000-0000000048a2', 'Analytics Two', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.42, 6.44), 4326), 'team', 'live', NULL),
  ('00000000-0000-4000-8000-0000000048a3', 'Analytics Three', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.43, 6.44), 4326), 'member', 'pending', pg_temp.m(1));
SELECT is(
  (SELECT analytics_id FROM analytics.events WHERE name = 'place_added'), pg_temp.aid(1), 'a member adding a place is counted'
);
UPDATE app.places SET status = 'live' WHERE id = '00000000-0000-4000-8000-0000000048a3';
SELECT is(
  (SELECT row(count(*), bool_and(analytics_id IS NULL))::text FROM analytics.events WHERE name = 'place_approved'),
  '(1,t)', 'its approval too, as nobody''s event'
);
INSERT INTO app.saves (member_id, place_id)
SELECT pg_temp.m(1), id FROM app.places WHERE id::text LIKE '00000000-0000-4000-8000-0000000048a%';
SELECT is(
  (SELECT count(*) FROM analytics.events WHERE name = 'save_created' AND analytics_id = pg_temp.aid(1)), 3::bigint, 'saves are counted'
);
DELETE FROM app.saves WHERE member_id = pg_temp.m(1) AND place_id = '00000000-0000-4000-8000-0000000048a3';
INSERT INTO app.saves (member_id, place_id) VALUES (pg_temp.m(1), '00000000-0000-4000-8000-0000000048a3');
SELECT is(pg_temp.events('save_removed'), 1::bigint, 'and unsaves');
INSERT INTO app.places (id, name, category_id, geom, source, status)
VALUES ('00000000-0000-4000-8000-0000000048a4', 'Analytics Gone', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.44, 6.44), 4326), 'team', 'live');
INSERT INTO app.saves (member_id, place_id) VALUES (pg_temp.m(1), '00000000-0000-4000-8000-0000000048a4');
DELETE FROM app.places WHERE id = '00000000-0000-4000-8000-0000000048a4';
SELECT is(pg_temp.events('save_removed'), 1::bigint, 'a save removed with its place is nobody''s act');
INSERT INTO app.been_here (member_id, place_id, source) VALUES (pg_temp.m(1), '00000000-0000-4000-8000-0000000048a1', 'did_you_go');
SELECT is(
  (SELECT props FROM analytics.events WHERE name = 'been_here_tapped'), '{"from_did_you_go": true}'::jsonb, '"Been here", and where it came from'
);
INSERT INTO app.follows (follower_id, followed_id) VALUES (pg_temp.m(1), pg_temp.m(2));
INSERT INTO app.follows (follower_id, followed_id) VALUES (pg_temp.m(2), pg_temp.m(1));
INSERT INTO app.follows (follower_id, followed_id) VALUES (pg_temp.m(1), pg_temp.m(3)), (pg_temp.m(1), pg_temp.m(4));
SELECT is(
  (SELECT props FROM analytics.events WHERE name = 'follow_created' AND analytics_id = pg_temp.aid(2)),
  '{"became_friends": true}'::jsonb, 'a follow back is counted as becoming friends'
);
INSERT INTO app.invites (code, inviter_id, expires_at, used_by, used_at)
VALUES ('db46invitecode01', pg_temp.m(1), now() + interval '7 days', pg_temp.m(2), now());
SELECT is((SELECT analytics_id FROM analytics.events WHERE name = 'invite_link_created'), pg_temp.aid(1), 'an invite link is counted');
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, publish_at, status, held_reason)
VALUES ('00000000-0000-4000-8000-0000000049b1', '00000000-0000-4000-8000-0000000049c1', pg_temp.m(1),
        '00000000-0000-4000-8000-0000000048a1', 'public', now() + interval '1 hour', 'held', 'risky_words');
SELECT is((SELECT props FROM analytics.events WHERE name = 'post_held'), '{"reason": "risky_words"}'::jsonb, 'a held post is counted with its reason');

-- Phone events.
SELECT pg_temp.as_member(1);
SELECT is(
  api.log_ui_events('[{"name": "app_opened"}, {"name": "app_opened"}, {"name": "share_in_received", "props": {"source": "tiktok", "platform": "ios", "lat": 6.44}},
    {"name": "post_published"}, {"name": "share_link_created", "props": "not an object"}, "junk"]') ->> 'accepted',
  '3', 'the day''s first app open and the share events are kept; server-only events and junk are dropped'
);
SELECT is(
  (SELECT jsonb_agg(props ORDER BY name) FROM analytics.events WHERE name IN ('share_in_received', 'share_link_created')),
  '[{"source": "tiktok"}, {}]'::jsonb, 'with only the properties allowed for each, never a platform or number the phone made up'
);
SELECT is(api.log_ui_events('[{"name": "app_opened"}]') ->> 'accepted', '0', 'one app open a day');
SELECT throws_ok($$SELECT api.log_ui_events('{}')$$, 'PT400', NULL, 'a batch is a list');
SELECT throws_ok(
  format('SELECT api.log_ui_events(%L)', (SELECT jsonb_agg('{"name": "app_opened"}'::jsonb) FROM generate_series(1, 21))),
  'PT400', NULL, 'of at most 20'
);
UPDATE app.rate_limits SET max_count = 1 WHERE action = 'ui_events';
SELECT throws_ok($$SELECT api.log_ui_events('[{"name": "app_opened"}]')$$, 'PT429', NULL, 'and the calls are rate-limited');

-- Guests and share pages, only through the edge function.
CREATE TEMP TABLE db46_key AS SELECT secret FROM private.edge_keys() ORDER BY tag DESC LIMIT 1;
SELECT set_config('request.jwt.claims', '{"role": "anon"}', true);
SELECT throws_ok($$SELECT api.log_share_page_open(true)$$, 'PT404', NULL, 'a share-page open straight from the public key is refused');
SELECT set_config('request.headers', jsonb_build_object('x-now-edge-key', (SELECT secret FROM db46_key))::text, true);
SELECT api.log_share_page_open(true);
SELECT is(
  (SELECT row(analytics_id IS NULL, cohort IS NULL, props)::text FROM analytics.events WHERE name = 'share_page_opened'),
  row(true, true, '{"has_app": true}'::jsonb)::text, 'through the edge function it is counted with no identity'
);
SELECT is(
  api.log_ui_events('[{"name": "app_opened"}, {"name": "app_opened"}, {"name": "share_in_received"}]') ->> 'accepted', '1',
  'a guest''s app open is counted once a call, nothing else'
);
SELECT is(
  (SELECT props FROM analytics.events WHERE name = 'app_opened' AND analytics_id IS NULL), '{"is_member": false}'::jsonb,
  'marked as a guest'
);
SELECT set_config('request.headers', '', true);
SELECT set_config('request.jwt.claims', '', true);

-- The weekly report, for the week ending tomorrow.
INSERT INTO analytics.events (name, analytics_id, cohort, props, on_date, at)
SELECT 'follow_created', pg_temp.aid(1), 'member', '{}', private.lagos_date(created_at + interval '1 hour'), created_at + interval '1 hour'
FROM app.members WHERE id = pg_temp.m(1);
INSERT INTO analytics.events (name, analytics_id, cohort, props, on_date, at)
SELECT 'post_published', pg_temp.aid(1), 'member', '{}', private.lagos_date(created_at) + 3, created_at + interval '3 days'
FROM app.members WHERE id = pg_temp.m(1);
INSERT INTO analytics.events (name, analytics_id, cohort, props, on_date)
VALUES ('app_opened', pg_temp.aid(2), 'member', '{}', private.lagos_date() - 2),
       ('app_opened', pg_temp.aid(3), 'team', '{}', private.lagos_date() - 2),
       ('app_opened', pg_temp.aid(3), 'team', '{}', private.lagos_date() - 3),
       ('post_published', pg_temp.aid(3), 'team', '{}', private.lagos_date() - 19);
SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (client_id, author_id, place_id, audience, publish_at, status, published_on, day_rank)
VALUES ('00000000-0000-4000-8000-0000000049c2', pg_temp.m(1), '00000000-0000-4000-8000-0000000048a1', 'public', now(), 'live', private.lagos_date(), 1),
       ('00000000-0000-4000-8000-0000000049c3', pg_temp.m(1), '00000000-0000-4000-8000-0000000048a3', 'public', now(), 'live', private.lagos_date(), 2);
SELECT set_config('now.bulk_mode', 'off', true);
INSERT INTO app.place_stats (place_id, eligible_public_post_count) VALUES ('00000000-0000-4000-8000-0000000048a1', 3)
ON CONFLICT (place_id) DO UPDATE SET eligible_public_post_count = 3;

-- Member 2's follow-back was weeks ago, so this week they only opened the app once.
UPDATE analytics.events SET on_date = private.lagos_date() - 10, at = now() - interval '10 days'
WHERE name = 'follow_created' AND analytics_id = pg_temp.aid(2);
CREATE TEMP TABLE db46_report AS SELECT private.weekly_report(private.lagos_date() + 1) AS r;
SELECT is((SELECT r -> 'activation' FROM db46_report), '{"members": 2, "count": 1, "share": 0.500}'::jsonb,
  'activation: a follow within a day of joining; a team account and someone who joined today left out');
SELECT is((SELECT r -> 'posting' FROM db46_report), '{"members": 2, "count": 1, "share": 0.500}'::jsonb,
  'posting: a post within 14 days of joining');
SELECT is((SELECT r -> 'following' FROM db46_report), '{"members": 3, "count": 1, "share": 0.333}'::jsonb,
  'following: at least 3 people');
SELECT is((SELECT r -> 'saves' FROM db46_report), '{"members": 3, "count": 1, "share": 0.333}'::jsonb,
  'saves: at least 3');
SELECT is((SELECT r -> 'repeat_use' FROM db46_report), '{"members": 2, "count": 1, "share": 0.500}'::jsonb,
  'repeat use: one app open isn''t enough, activity is');
SELECT is((SELECT r -> 'referral' FROM db46_report), '{"members": 3, "count": 1, "share": 0.333}'::jsonb,
  'referral: an invite used');
SELECT is(
  (SELECT r -> 'place_depth' FROM db46_report),
  '{"all": {"members": 2, "count": 1, "share": 0.500}, "member_added": {"members": 1, "count": 0, "share": 0.000}}'::jsonb,
  'place depth, overall and for member-added places'
);
SELECT is(
  (SELECT r -> 'photo_location' -> 'android' FROM db46_report), '{"photos": 2, "matches": 1, "far_away": 0}'::jsonb,
  'photo-location results per platform'
);
SELECT is(
  (SELECT report FROM analytics.weekly_reports WHERE week_end = private.lagos_date() + 1), (SELECT r FROM db46_report),
  'the report is kept'
);

-- The beta's end, and retention.
SELECT ok(private.delete_beta_events(private.lagos_date() + 1) > 0, 'on the data-deletion date the events go');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM analytics.events) AND EXISTS (SELECT 1 FROM analytics.weekly_reports),
  'and the weekly reports stay'
);
INSERT INTO analytics.events (name, on_date) VALUES ('app_opened', private.lagos_date() - 400);
SELECT is((private.cleanup() ->> 'old_events')::integer, 1, 'the daily clean-up removes events past 13 months');

SELECT * FROM finish();
ROLLBACK;
