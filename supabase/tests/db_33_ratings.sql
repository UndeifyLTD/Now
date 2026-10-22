-- DB-33 ratings: one rating per member per place every 30 days (FR-POST-11) with a verdict on
-- every post (FR-POST-02); pending until the post is live; counted only while its source exists;
-- the 30-day clock keeps running after a post is deleted (EC-09); no way in for the API roles.
BEGIN;
SELECT plan(37);

-- These tests make posts live directly, as fixtures: bulk mode with no member signed in is the
-- one way past the publish-step guard besides publish_post (DB-34).
SELECT set_config('now.bulk_mode', 'on', true);

INSERT INTO auth.users (id, aud, role, phone)
VALUES
  ('00000000-0000-4000-8000-000000003301', 'authenticated', 'authenticated', '2348000003301'),
  ('00000000-0000-4000-8000-000000003302', 'authenticated', 'authenticated', '2348000003302');
INSERT INTO app.members (id, username)
VALUES ('00000000-0000-4000-8000-000000003301', 'db33_rater'), ('00000000-0000-4000-8000-000000003302', 'db33_other');
INSERT INTO app.places (id, name, category_id, geom, source, status)
VALUES
  ('00000000-0000-4000-8000-0000000033a1', 'DB-33 Spot', 'restaurant',
   extensions.ST_SetSRID(extensions.ST_MakePoint(3.47, 6.44), 4326), 'team', 'live'),
  ('00000000-0000-4000-8000-0000000033a2', 'DB-33 Bar', 'bar',
   extensions.ST_SetSRID(extensions.ST_MakePoint(3.48, 6.44), 4326), 'team', 'live');
-- Posts 1-3 are the rater's, 4-5 the other member's, all at the first place.
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, publish_at)
SELECT ('00000000-0000-4000-8000-0000000033b' || n)::uuid, ('00000000-0000-4000-8000-0000000033c' || n)::uuid,
       CASE WHEN n <= 3 THEN '00000000-0000-4000-8000-000000003301' ELSE '00000000-0000-4000-8000-000000003302' END::uuid,
       '00000000-0000-4000-8000-0000000033a1', 'public', now()
FROM generate_series(1, 5) AS n;

CREATE FUNCTION pg_temp.db33_take(p_post text, p_verdict text, p_price text DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $$
  SELECT private.take_rating(
    '00000000-0000-4000-8000-000000003301', '00000000-0000-4000-8000-0000000033a1', p_verdict, p_price, 'post',
    ('00000000-0000-4000-8000-0000000033b' || p_post)::uuid
  );
$$;
CREATE FUNCTION pg_temp.db33_rating(p_id jsonb) RETURNS app.ratings LANGUAGE sql AS $$
  SELECT * FROM app.ratings WHERE id = (p_id ->> 'rating')::uuid;
$$;
CREATE FUNCTION pg_temp.db33_counts() RETURNS boolean LANGUAGE sql AS $$
  SELECT private.rating_counts('00000000-0000-4000-8000-000000003301', '00000000-0000-4000-8000-0000000033a1', 'post',
                               '00000000-0000-4000-8000-0000000033b1');
$$;

-- Closed to the API roles.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_table_privilege(r.role_name, 'app.ratings', 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  ),
  'API roles have no rights on ratings'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY[
      'private.ratings_guard()', 'private.rating_counts(uuid,uuid,text,uuid)',
      'private.take_rating(uuid,uuid,text,text,text,uuid)', 'private.activate_post_rating(uuid)'
    ]) AS f(signature)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_function_privilege(r.role_name, f.signature, 'EXECUTE')
  ),
  'API roles can''t run the rating helpers'
);

-- A first rating is pending.
CREATE TEMP TABLE db33_first AS SELECT pg_temp.db33_take('1', 'worth_it', '10k_20k') AS r;
SELECT is((SELECT (r ->> 'reused')::boolean FROM db33_first), false, 'a first rating is new');
SELECT is((SELECT (pg_temp.db33_rating(r)).status FROM db33_first), 'pending', 'and pending until its post is live');
SELECT is(
  (SELECT (r ->> 'rated_on')::date FROM db33_first), private.lagos_date(now()), 'the answer carries a date, never a time'
);
SELECT ok(
  (SELECT NOT (r ? 'created_at') AND NOT (r ? 'active_from') FROM db33_first), 'and no exact time'
);

-- Within 30 days the rating is reused and its verdict locked (FR-POST-11).
CREATE TEMP TABLE db33_second AS SELECT pg_temp.db33_take('2', 'no', 'under_10k') AS r;
SELECT is((SELECT (r ->> 'reused')::boolean FROM db33_second), true, 'a second post within 30 days reuses the rating');
SELECT is(
  (SELECT r ->> 'rating' FROM db33_second), (SELECT r ->> 'rating' FROM db33_first), 'the same rating'
);
SELECT is(
  (SELECT row(r ->> 'verdict', r ->> 'price_bucket')::text FROM db33_second), '(worth_it,10k_20k)',
  'with its verdict and price locked'
);
SELECT is(
  (SELECT count(*) FROM app.ratings WHERE member_id = '00000000-0000-4000-8000-000000003301'), 1::bigint,
  'so there is one rating for the place'
);
SELECT throws_ok(
  $$INSERT INTO app.ratings (member_id, place_id, verdict, source, source_id)
    VALUES ('00000000-0000-4000-8000-000000003301', '00000000-0000-4000-8000-0000000033a1', 'mid', 'post',
            '00000000-0000-4000-8000-0000000033b3')$$,
  '23505', NULL, 'a second pending or active rating for one place is refused outright'
);

-- Counting while the source exists.
SELECT is(pg_temp.db33_counts(), false, 'a rating counts nothing while none of the member''s posts there is live');
UPDATE app.posts SET status = 'live', published_on = current_date, day_rank = 1 WHERE id = '00000000-0000-4000-8000-0000000033b1';
SELECT is(private.activate_post_rating('00000000-0000-4000-8000-0000000033b1'), true, 'publishing activates the rating');
SELECT ok(
  (SELECT status = 'active' AND active_from IS NOT NULL FROM pg_temp.db33_rating((SELECT r FROM db33_first))),
  'it is active from now'
);
SELECT is(private.activate_post_rating('00000000-0000-4000-8000-0000000033b1'), false, 'activating twice changes nothing');
SELECT is(pg_temp.db33_counts(), true, 'it counts while a post there is live');
UPDATE app.posts SET status = 'hidden' WHERE id = '00000000-0000-4000-8000-0000000033b1';
SELECT is(pg_temp.db33_counts(), false, 'a hidden post counts for nothing');
SELECT is(
  private.rating_counts('00000000-0000-4000-8000-000000003301', '00000000-0000-4000-8000-0000000033a1', 'did_you_go',
                        '00000000-0000-4000-8000-0000000033b1'),
  false,
  '"Did you go?" ratings count nothing until DB-40 (fails closed)'
);

-- The post is deleted: the rating stops counting, but the 30-day clock runs on (EC-09).
UPDATE app.posts SET status = 'deleted', deleted_on = current_date WHERE id = '00000000-0000-4000-8000-0000000033b1';
CREATE TEMP TABLE db33_after_delete AS SELECT pg_temp.db33_take('3', 'no') AS r;
SELECT is(
  (SELECT row((r ->> 'reused')::boolean, r ->> 'verdict')::text FROM db33_after_delete), '(t,worth_it)',
  'a new post within 30 days of a deleted one still reuses its locked rating'
);
SELECT is(pg_temp.db33_counts(), false, 'the deleted post''s rating counts nothing');
UPDATE app.posts SET status = 'live', published_on = current_date, day_rank = 3 WHERE id = '00000000-0000-4000-8000-0000000033b3';
SELECT is(pg_temp.db33_counts(), true, 'and counts again once the new post is live');

-- After 30 days a new rating replaces the old one.
UPDATE app.ratings SET created_at = now() - interval '31 days' WHERE member_id = '00000000-0000-4000-8000-000000003301';
CREATE TEMP TABLE db33_later AS SELECT pg_temp.db33_take('2', 'mid') AS r;
SELECT is(
  (SELECT row((r ->> 'reused')::boolean, r ->> 'verdict', (pg_temp.db33_rating(r)).status)::text FROM db33_later),
  '(f,mid,pending)',
  'after 30 days a post makes a new pending rating'
);
SELECT is(
  (SELECT (pg_temp.db33_rating(r)).status FROM db33_first), 'superseded', 'and the old one is superseded'
);
SELECT throws_ok(
  format('UPDATE app.ratings SET status = %L WHERE id = %L', 'active', (SELECT r ->> 'rating' FROM db33_first)),
  '23514', NULL, 'a superseded rating stays superseded'
);

-- A held rating within 30 days is reused too, and stays held; after 30 days it is superseded,
-- so releasing it later (DB-63) can't make a second current rating.
INSERT INTO app.ratings (id, member_id, place_id, verdict, source, source_id, status)
VALUES ('00000000-0000-4000-8000-0000000033d1', '00000000-0000-4000-8000-000000003301',
        '00000000-0000-4000-8000-0000000033a2', 'worth_it', 'post', '00000000-0000-4000-8000-0000000033b2', 'held');
SELECT is(
  private.take_rating('00000000-0000-4000-8000-000000003301', '00000000-0000-4000-8000-0000000033a2', 'no', NULL,
                      'post', '00000000-0000-4000-8000-0000000033b2') ->> 'rating',
  '00000000-0000-4000-8000-0000000033d1',
  'a held rating within 30 days is reused'
);
SELECT is(
  (SELECT status FROM app.ratings WHERE id = '00000000-0000-4000-8000-0000000033d1'), 'held', 'and stays held'
);
UPDATE app.ratings SET created_at = now() - interval '31 days' WHERE id = '00000000-0000-4000-8000-0000000033d1';
CREATE TEMP TABLE db33_after_held AS
SELECT private.take_rating('00000000-0000-4000-8000-000000003301', '00000000-0000-4000-8000-0000000033a2', 'mid', NULL,
                           'post', '00000000-0000-4000-8000-0000000033b2') AS r;
SELECT is(
  (SELECT status FROM app.ratings WHERE id = '00000000-0000-4000-8000-0000000033d1'), 'superseded',
  'after 30 days a new rating supersedes a held one'
);

-- A rating staff removed still blocks a new one for its 30 days.
UPDATE app.ratings SET status = 'removed' WHERE id = (SELECT (r ->> 'rating')::uuid FROM db33_after_held);
SELECT is(
  private.take_rating('00000000-0000-4000-8000-000000003301', '00000000-0000-4000-8000-0000000033a2', 'worth_it', NULL,
                      'post', '00000000-0000-4000-8000-0000000033b2') ->> 'rating',
  (SELECT r ->> 'rating' FROM db33_after_held),
  'a removed rating is reused, not replaced, within 30 days'
);
SELECT is(
  (SELECT count(*) FROM app.ratings WHERE place_id = '00000000-0000-4000-8000-0000000033a2' AND status IN ('pending', 'active')),
  0::bigint,
  'so the place has no current rating from the member'
);

-- Another member rates independently; a later post going live activates the rating even while
-- the post that made it waits (held, say).
CREATE TEMP TABLE db33_other AS
SELECT private.take_rating('00000000-0000-4000-8000-000000003302', '00000000-0000-4000-8000-0000000033a1', 'mid', NULL,
                           'post', '00000000-0000-4000-8000-0000000033b4') AS r;
SELECT is((SELECT r ->> 'reused' FROM db33_other), 'false', 'another member''s rating of the place is their own');
UPDATE app.posts SET status = 'held', held_reason = 'risky_words' WHERE id = '00000000-0000-4000-8000-0000000033b4';
SELECT is(
  private.take_rating('00000000-0000-4000-8000-000000003302', '00000000-0000-4000-8000-0000000033a1', 'no', NULL,
                      'post', '00000000-0000-4000-8000-0000000033b5') ->> 'rating',
  (SELECT r ->> 'rating' FROM db33_other),
  'their second post shares it'
);
SELECT is(private.activate_post_rating('00000000-0000-4000-8000-0000000033b5'), true, 'the second post going live activates it');
SELECT is((SELECT (pg_temp.db33_rating(r)).status FROM db33_other), 'active', 'though the first post is still held');

-- Bad input and guards.
SELECT throws_ok($$SELECT pg_temp.db33_take('2', 'amazing')$$, 'PT400', NULL, 'an unknown verdict is a bad request');
SELECT throws_ok($$SELECT pg_temp.db33_take('2', 'mid', '50k_plus')$$, 'PT400', NULL, 'an unknown price is a bad request');
SELECT throws_ok(
  format('UPDATE app.ratings SET active_from = NULL WHERE id = %L', (SELECT r ->> 'rating' FROM db33_other)),
  '23514', NULL, 'an active rating needs its start'
);
SELECT throws_ok(
  format('UPDATE app.ratings SET member_id = %L WHERE id = %L', '00000000-0000-4000-8000-000000003302',
         '00000000-0000-4000-8000-0000000033d1'),
  '23514', NULL, 'a rating''s member never changes'
);

SELECT * FROM finish();
ROLLBACK;
