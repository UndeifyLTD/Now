-- DB-57 state helpers: post hide, keep and remove (RV3-02, NFR-REL-08), held edits approved only as
-- read, comments hidden between blocked members, bans, cohorts, sanctions (FR-MOD-04, FR-MOD-08),
-- rating status (FR-POST-16), founder settings, health facts; each logged when it takes access away
-- (rule 9), none callable from the API.
BEGIN;
SELECT plan(54);

-- Posts are fixtures here: bulk mode with no member signed in (DB-34).
SELECT set_config('now.bulk_mode', 'on', true);

INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000057' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000057' || lpad(n::text, 2, '0')
FROM generate_series(1, 4) AS n;
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-0000000057' || lpad(n::text, 2, '0'))::uuid, 'db57_' || n FROM generate_series(1, 4) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db57_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000057' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.p(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000058' || lpad(p_n::text, 2, '0'))::uuid;
$$;
INSERT INTO app.places (id, name, category_id, geom, source, status)
VALUES ('00000000-0000-4000-8000-0000000057a1', 'Helpers Place', 'restaurant',
        extensions.ST_SetSRID(extensions.ST_MakePoint(3.47, 6.44), 4326), 'team', 'live');
-- A post by p_author in p_status, two hours old.
CREATE FUNCTION pg_temp.post(p_n int, p_author int, p_status text) RETURNS uuid LANGUAGE sql AS $$
  INSERT INTO app.posts (id, client_id, author_id, place_id, audience, status, held_reason, publish_at, published_on, day_rank, created_at)
  VALUES (pg_temp.p(p_n), pg_temp.p(p_n), pg_temp.m(p_author), '00000000-0000-4000-8000-0000000057a1', 'public', p_status,
          CASE WHEN p_status = 'held' THEN 'risky_words' END, now() - interval '2 hours',
          CASE WHEN p_status IN ('live', 'hidden') THEN DATE '2026-10-20' END,
          CASE WHEN p_status IN ('live', 'hidden') THEN 42 END, now() - interval '2 hours')
  RETURNING id;
$$;
CREATE FUNCTION pg_temp.logged(p_kind text, p_id uuid) RETURNS bigint LANGUAGE sql AS $$
  SELECT count(*) FROM app.revocation_log WHERE kind = p_kind AND ids = ARRAY[p_id];
$$;

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY[
      'private.set_post_state(uuid,text)', 'private.approve_held_edit(uuid,text)', 'private.hide_comments_between(uuid,uuid)',
      'private.set_member_status(uuid,text)', 'private.mark_cohort(uuid,text,boolean)',
      'private.apply_sanction(uuid,text,timestamptz)', 'private.set_rating_status(uuid,text)',
      'private.set_app_config(text,jsonb)', 'private.health_facts()'
    ]) AS f(signature)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_function_privilege(r.role_name, f.signature, 'EXECUTE')
  ),
  'API roles can''t run any state helper'
);

-- Posts: hide, keep, remove.
SELECT pg_temp.post(1, 1, 'live');
INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
VALUES (pg_temp.m(2), pg_temp.p(1), pg_temp.m(1), DATE '2026-10-20', 42);
-- From here the publish-step guard is on: keep must pass it by itself.
SELECT set_config('now.bulk_mode', '', true);
SELECT is(private.set_post_state(pg_temp.p(1), 'hide'), 'hidden', 'staff hide a live post');
SELECT is(pg_temp.logged('post_hidden', pg_temp.p(1)), 1::bigint, 'and the hide is logged');
SELECT is(
  (SELECT count(*) FROM app.feed_items WHERE post_id = pg_temp.p(1)), 1::bigint, 'its inbox rows stay, so keep can restore it'
);
SELECT throws_ok(
  format('UPDATE app.posts SET status = %L WHERE id = %L', 'live', pg_temp.p(1)), '23514', NULL,
  'with the guard on, a hidden post can''t be made live by hand'
);
SELECT is(private.set_post_state(pg_temp.p(1), 'keep'), 'live', 'keep returns it to live through the guard');
SELECT is(
  (SELECT row(published_on, day_rank)::text FROM app.posts WHERE id = pg_temp.p(1)), '(2026-10-20,42)',
  'exactly as it was: same date and rank'
);
SELECT throws_ok(format('SELECT private.set_post_state(%L, %L)', pg_temp.p(1), 'keep'), 'PT400', NULL, 'keep only works on a hidden post');
SELECT set_config('now.bulk_mode', 'on', true);
SELECT pg_temp.post(2, 1, 'scheduled');
SELECT pg_temp.post(7, 4, 'hidden');
SELECT set_config('now.bulk_mode', '', true);
UPDATE app.members SET status = 'pending_deletion' WHERE id = pg_temp.m(4);
SELECT throws_ok(
  format('SELECT private.set_post_state(%L, %L)', pg_temp.p(7), 'keep'), 'PT400', NULL, 'keep refuses a post whose author isn''t active'
);
SELECT throws_ok(format('SELECT private.set_post_state(%L, %L)', pg_temp.p(2), 'hide'), 'PT400', NULL, 'a post not yet live can''t be hidden');
SELECT throws_ok(format('SELECT private.set_post_state(%L, %L)', pg_temp.p(2), 'publish'), 'PT400', NULL, 'an unknown action is a bad request');
SELECT is(private.set_post_state(pg_temp.p(1), 'remove'), 'removed', 'staff remove a post');
SELECT ok(
  pg_temp.logged('post_removed', pg_temp.p(1)) = 1 AND NOT EXISTS (SELECT 1 FROM app.feed_items WHERE post_id = pg_temp.p(1)),
  'the removal is logged and its inbox rows go'
);
SELECT throws_ok(format('SELECT private.set_post_state(%L, %L)', pg_temp.p(1), 'keep'), 'PT400', NULL, 'a removed post stays removed');
SELECT set_config('now.bulk_mode', 'on', true);
SELECT pg_temp.post(3, 1, 'held');
SELECT is(private.set_post_state(pg_temp.p(3), 'remove'), 'removed', 'a held post can be removed');
SELECT is((SELECT held_reason FROM app.posts WHERE id = pg_temp.p(3)), NULL, 'and loses its hold reason');
SELECT throws_ok(
  format('SELECT private.set_post_state(%L, %L)', '00000000-0000-4000-8000-0000000058ff', 'hide'), 'PT404', NULL, 'a missing post is not found'
);

-- Held edits: approved only as read.
SELECT pg_temp.post(4, 1, 'live');
UPDATE app.posts SET text = 'Original words.', pending_text = 'An edited scam claim.' WHERE id = pg_temp.p(4);
SELECT throws_ok(
  format('SELECT private.approve_held_edit(%L, %L)', pg_temp.p(4), encode(extensions.digest('Something else.', 'sha256'), 'hex')),
  'PT400', NULL, 'an edit that isn''t the text the staff member read is never approved'
);
SELECT lives_ok(
  format('SELECT private.approve_held_edit(%L, %L)', pg_temp.p(4), encode(extensions.digest('An edited scam claim.', 'sha256'), 'hex')),
  'the text they read is approved'
);
SELECT is(
  (SELECT row(text, pending_text)::text FROM app.posts WHERE id = pg_temp.p(4)), '("An edited scam claim.",)',
  'and replaces the old text'
);
INSERT INTO app.comments (id, post_id, author_id, text, pending_text)
VALUES ('00000000-0000-4000-8000-0000000059c1', pg_temp.p(4), pg_temp.m(2), 'Nice.', 'Nice, but a scam?');
SELECT lives_ok(
  format('SELECT private.approve_held_edit(%L, %L)', '00000000-0000-4000-8000-0000000059c1', encode(extensions.digest('Nice, but a scam?', 'sha256'), 'hex')),
  'a held comment edit is approved the same way'
);
SELECT throws_ok(
  format('SELECT private.approve_held_edit(%L, %L)', pg_temp.p(4), encode(extensions.digest('x', 'sha256'), 'hex')),
  'PT404', NULL, 'with no held edit there is nothing to approve'
);

-- Comments between two members who block each other (DB-23).
SELECT pg_temp.post(5, 2, 'live');
INSERT INTO app.comments (id, post_id, author_id, text)
VALUES
  ('00000000-0000-4000-8000-0000000059c2', pg_temp.p(4), pg_temp.m(2), 'On member 1''s post.'),
  ('00000000-0000-4000-8000-0000000059c3', pg_temp.p(5), pg_temp.m(1), 'On member 2''s post.'),
  ('00000000-0000-4000-8000-0000000059c4', pg_temp.p(4), pg_temp.m(3), 'Someone else.');
SELECT is(private.hide_comments_between(pg_temp.m(1), pg_temp.m(2)), 3, 'each one''s comments on the other''s posts are hidden, both ways');
SELECT is(
  (SELECT status FROM app.comments WHERE id = '00000000-0000-4000-8000-0000000059c4'), 'live', 'a third person''s comment stays'
);
SELECT is(pg_temp.logged('comment_hidden', '00000000-0000-4000-8000-0000000059c3'), 1::bigint, 'each hidden comment is logged');
SELECT throws_ok(format('SELECT private.hide_comments_between(%L, %L)', pg_temp.m(1), pg_temp.m(1)), 'PT400', NULL, 'between two different members');

-- Bans.
SELECT lives_ok(format('SELECT private.set_member_status(%L, %L)', pg_temp.m(3), 'banned'), 'staff ban a member');
SELECT ok(
  (SELECT status = 'banned' FROM app.members WHERE id = pg_temp.m(3)) AND pg_temp.logged('account_banned', pg_temp.m(3)) = 1,
  'the ban is logged'
);
SELECT throws_ok(format('SELECT private.set_member_status(%L, %L)', pg_temp.m(3), 'banned'), 'PT400', NULL, 'a banned member can''t be banned again');
SELECT lives_ok(format('SELECT private.set_member_status(%L, %L)', pg_temp.m(3), 'active'), 'and can be unbanned');
UPDATE app.members SET status = 'pending_deletion' WHERE id = pg_temp.m(4);
SELECT throws_ok(
  format('SELECT private.set_member_status(%L, %L)', pg_temp.m(4), 'active'), 'PT400', NULL, 'a deletion in progress belongs to DB-14'
);

-- Cohorts.
SELECT lives_ok(format('SELECT private.mark_cohort(%L, %L, true)', pg_temp.m(2), 'team'), 'staff mark a team account');
SELECT throws_ok(
  format('SELECT private.mark_cohort(%L, %L, true)', pg_temp.m(2), 'founding_poster'), 'PT400', NULL, 'the badge always agrees with the cohort'
);

-- Sanctions.
SELECT is((private.apply_sanction(pg_temp.m(1), 'strike')) ->> 'strikes', '1', 'a strike is counted');
SELECT is(
  private.apply_sanction(pg_temp.m(1), 'pause_posting', now() + interval '7 days') ->> 'posting_paused_until',
  private.lagos_date(now() + interval '7 days')::text,
  'posting is paused until a date'
);
SELECT throws_ok(
  format('SELECT private.apply_sanction(%L, %L, %L)', pg_temp.m(1), 'pause_posting', now() - interval '1 day'), 'PT400', NULL,
  'a pause must end in the future'
);
SELECT is(private.apply_sanction(pg_temp.m(1), 'lift_pause') -> 'posting_paused_until', 'null'::jsonb, 'and can be lifted');

-- A rating restriction keeps a member's ratings out of the totals.
SELECT pg_temp.post(6, 2, 'live');
INSERT INTO app.ratings (id, member_id, place_id, verdict, source, source_id, status, active_from, created_at)
VALUES ('00000000-0000-4000-8000-0000000059a1', pg_temp.m(2), '00000000-0000-4000-8000-0000000057a1', 'worth_it', 'post', pg_temp.p(6),
        'active', now() - interval '2 hours', now() - interval '2 hours');
SELECT private.refresh_place_stats(true);
SELECT is((SELECT raters FROM app.place_stats WHERE place_id = '00000000-0000-4000-8000-0000000057a1'), 1, 'the rating counts');
SELECT private.apply_sanction(pg_temp.m(2), 'restrict_rating', now() + interval '14 days');
SELECT private.refresh_place_stats(true);
SELECT is(
  (SELECT raters FROM app.place_stats WHERE place_id = '00000000-0000-4000-8000-0000000057a1'), 0,
  'and stops counting while its member''s rating is restricted'
);

-- Rating status.
SELECT is(private.set_rating_status('00000000-0000-4000-8000-0000000059a1', 'held'), 'held', 'a rating can be held');
SELECT is(private.set_rating_status('00000000-0000-4000-8000-0000000059a1', 'active'), 'active', 'and released');
SELECT private.set_rating_status('00000000-0000-4000-8000-0000000059a1', 'held');
INSERT INTO app.ratings (member_id, place_id, verdict, source, source_id)
VALUES (pg_temp.m(2), '00000000-0000-4000-8000-0000000057a1', 'no', 'post', pg_temp.p(6));
SELECT is(
  private.set_rating_status('00000000-0000-4000-8000-0000000059a1', 'active'), 'superseded',
  'a held rating released after a newer one is superseded, never a second current rating'
);
SELECT throws_ok(
  $$SELECT private.set_rating_status('00000000-0000-4000-8000-0000000059a1', 'active')$$, 'PT400', NULL, 'a superseded rating stays superseded'
);

-- Founder settings.
SELECT is(private.set_app_config('burst_mode', '"hold"'), '"flag"'::jsonb, 'the burst mode changes, returning the old value');
SELECT throws_ok($$SELECT private.set_app_config('burst_mode', '"off"')$$, 'PT400', NULL, 'only to flag or hold');
SELECT throws_ok($$SELECT private.set_app_config('read_only', '"yes"')$$, 'PT400', NULL, 'a switch stays a true or false');
SELECT throws_ok($$SELECT private.set_app_config('no_such_key', 'true')$$, 'PT404', NULL, 'no new keys');
SELECT throws_ok($$SELECT private.set_app_config('place_ranking', '{}')$$, 'PT400', NULL, 'the ranking settings can''t be emptied');
SELECT throws_ok($$SELECT private.set_app_config('place_ranking', 'null')$$, 'PT400', NULL, 'or nulled');
SELECT throws_ok(
  $$SELECT private.set_app_config('ai_limits', '{"per_member_per_day": -1, "daily_budget_usd": 5, "monthly_cap_usd": null}')$$,
  'PT400', NULL, 'a limit can''t go negative'
);
SELECT lives_ok(
  $$SELECT private.set_app_config('ai_limits', '{"per_member_per_day": 30, "daily_budget_usd": 5, "monthly_cap_usd": 20}')$$,
  'a cap can be set'
);
SELECT lives_ok(
  $$SELECT private.set_app_config('ai_limits', '{"per_member_per_day": 30, "daily_budget_usd": 5, "monthly_cap_usd": null}')$$,
  'and switched off again (the feature then fails closed)'
);
SELECT throws_ok(
  $$SELECT private.set_app_config('ai_limits', '{"per_member_per_day": 30, "daily_budget_usd": null, "monthly_cap_usd": null}')$$,
  'PT400', NULL, 'but a daily budget stays a number'
);

-- Health facts: counts only.
SELECT ok(
  (SELECT (f ->> 'posts_overdue')::int >= 1 AND f ? 'cron_failures_last_hour' AND f ? 'database_bytes'
   FROM (SELECT private.health_facts() AS f) AS facts),
  'health facts count an overdue post and the cron and database facts'
);

SELECT * FROM finish();
ROLLBACK;
