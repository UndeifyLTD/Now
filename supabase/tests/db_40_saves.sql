-- DB-40 saves, "Been here" and "Did you go?": owner-only (NFR-PRIV-03), only places the member can
-- see (FR-PLC-07), asked once 3-5 days after a save (FR-SAVE-03), a "Did you go?" rating that
-- counts for nothing in public (P16), and nothing for guests.
BEGIN;
SELECT plan(37);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'saves';

INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000040' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000040' || lpad(n::text, 2, '0')
FROM generate_series(1, 3) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000041' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000040' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 3) AS n;
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-0000000040' || lpad(n::text, 2, '0'))::uuid, 'db40_' || n FROM generate_series(1, 3) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db40_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000040' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.as_member(p_n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object(
    'sub', pg_temp.m(p_n), 'session_id', ('00000000-0000-4000-8000-0000000041' || lpad(p_n::text, 2, '0'))::uuid, 'role', 'authenticated'
  )::text, true);
$$;
-- Places 01-60 are live; 61 is another member's unchecked place; 62 member 1's own; 63 closed.
INSERT INTO app.places (id, name, category_id, geom, source, status, added_by)
SELECT ('00000000-0000-4000-8000-0000000042' || lpad(n::text, 2, '0'))::uuid, 'Saved ' || n, 'restaurant',
       extensions.ST_SetSRID(extensions.ST_MakePoint(3.40 + n / 1000.0, 6.44), 4326),
       CASE WHEN n IN (61, 62) THEN 'member' ELSE 'team' END,
       CASE WHEN n IN (61, 62) THEN 'pending' WHEN n = 63 THEN 'closed' ELSE 'live' END,
       CASE n WHEN 61 THEN pg_temp.m(2) WHEN 62 THEN pg_temp.m(1) END
FROM generate_series(1, 63) AS n;
CREATE FUNCTION pg_temp.pl(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000042' || lpad(p_n::text, 2, '0'))::uuid;
$$;

SELECT ok(
  NOT has_function_privilege('anon', 'api.save_place(uuid)', 'EXECUTE')
    AND NOT has_table_privilege('authenticated', 'app.saves', 'SELECT')
    AND NOT has_table_privilege('authenticated', 'app.been_here', 'SELECT'),
  'guests can''t save, and nobody reads the tables directly'
);

SELECT pg_temp.as_member(1);

-- Saving.
SELECT is(api.save_place(pg_temp.pl(1)) ->> 'status', 'saved', 'a member saves a place');
SELECT is(api.save_place(pg_temp.pl(1)) ->> 'status', 'saved', 'saving twice is the same as once');
SELECT is((SELECT count(*) FROM app.saves WHERE member_id = pg_temp.m(1)), 1::bigint, 'one save');
SELECT throws_ok(format('SELECT api.save_place(%L)', pg_temp.pl(61)), 'PT404', NULL, 'another member''s unchecked place is not found');
SELECT is(api.save_place(pg_temp.pl(62)) ->> 'status', 'saved', 'their own unchecked place can be saved');
SELECT is(api.save_place(pg_temp.pl(63)) ->> 'status', 'saved', 'and a closed one');
SELECT is(api.unsave_place(pg_temp.pl(63)) ->> 'status', 'unsaved', 'a save can be undone');
SELECT is(api.unsave_place(pg_temp.pl(63)) ->> 'status', 'unsaved', 'undoing twice is the same as once');

-- Been here.
SELECT is(api.mark_been_here(pg_temp.pl(1), true) ->> 'status', 'been_here', 'one tap marks Been here');
SELECT is(api.mark_been_here(pg_temp.pl(1), false) ->> 'status', 'not_been_here', 'and another unmarks it');
SELECT throws_ok(format('SELECT api.mark_been_here(%L, true)', pg_temp.pl(61)), 'PT404', NULL, 'never on a place the member can''t see');

-- The saved list: newest first, 50 a page, no internal IDs.
INSERT INTO app.saves (member_id, place_id, created_at)
SELECT pg_temp.m(1), pg_temp.pl(n), now() - (n || ' minutes')::interval FROM generate_series(2, 55) AS n;
SELECT api.mark_been_here(pg_temp.pl(2), true);
-- Places 1 and 62 were saved in the same transaction; place 1 a moment earlier, so the order is fixed.
UPDATE app.saves SET created_at = now() - interval '30 seconds' WHERE member_id = pg_temp.m(1) AND place_id = pg_temp.pl(1);
CREATE TEMP TABLE db40_page1 AS SELECT api.get_saved(NULL) AS r;
SELECT is((SELECT jsonb_array_length(r -> 'places') FROM db40_page1), 50, 'the first page has 50 places');
SELECT ok((SELECT r ->> 'next' IS NOT NULL FROM db40_page1), 'with a cursor for the next');
SELECT is(
  (SELECT row(r -> 'places' -> 0 ->> 'id', r -> 'places' -> 0 ->> 'public_id')::text FROM db40_page1),
  (SELECT row(id, public_id)::text FROM app.places WHERE id = pg_temp.pl(62)),
  'newest first, each with the place''s ID and public ID'
);
SELECT ok(
  (SELECT bool_and(item ? 'saved_on' AND NOT item ? 'created_at') FROM db40_page1, jsonb_array_elements(r -> 'places') AS item),
  'with the day saved, never a time'
);
SELECT is(
  (SELECT item ->> 'been_here' FROM db40_page1, jsonb_array_elements(r -> 'places') AS item
   WHERE item ->> 'id' = pg_temp.pl(2)::text),
  'true', 'each place says whether they''ve been'
);
CREATE TEMP TABLE db40_page2 AS SELECT api.get_saved((SELECT r ->> 'next' FROM db40_page1)) AS r;
SELECT is(
  (SELECT row(jsonb_array_length(r -> 'places'), r -> 'next')::text FROM db40_page2), '(6,null)',
  'the second page has the rest and no further cursor'
);
SELECT pg_temp.as_member(2);
SELECT throws_ok(
  format('SELECT api.get_saved(%L)', (SELECT r ->> 'next' FROM db40_page1)), 'PT400', NULL, 'another member can''t use the cursor'
);
SELECT is(api.get_saved(NULL) -> 'places', '[]'::jsonb, 'and sees none of member 1''s saves');
SELECT api.unsave_place(pg_temp.pl(1));
SELECT ok(
  EXISTS (SELECT 1 FROM app.saves WHERE member_id = pg_temp.m(1) AND place_id = pg_temp.pl(1)),
  'nor can they unsave them'
);

-- "Did you go?": asked once, 3-5 days after saving.
SELECT pg_temp.as_member(1);
UPDATE app.saves SET created_at = now() - interval '4 days' WHERE member_id = pg_temp.m(1) AND place_id IN (pg_temp.pl(1), pg_temp.pl(2), pg_temp.pl(3), pg_temp.pl(4));
SELECT throws_ok(
  format('SELECT api.answer_did_you_go(%L, true, NULL, NULL)', pg_temp.pl(1)), 'PT404', NULL, 'an answer before the question is not found'
);
SELECT is(private.ask_did_you_go(), 3, 'saves 4 days old are asked about, except where they already marked Been here');
SELECT is(private.ask_did_you_go(), 0, 'and never twice');
SELECT is(
  (SELECT item ->> 'did_you_go_pending'
   FROM jsonb_array_elements(
     (api.get_saved(NULL) -> 'places') || (api.get_saved(api.get_saved(NULL) ->> 'next') -> 'places')
   ) AS item
   WHERE item ->> 'id' = pg_temp.pl(1)::text),
  'true', 'the saved list shows the question waiting, in case the push never arrived'
);
CREATE TEMP TABLE db40_answer AS SELECT api.answer_did_you_go(pg_temp.pl(1), true, 'worth_it', '10k_20k') AS r;
SELECT is((SELECT r -> 'rating' ->> 'verdict' FROM db40_answer), 'worth_it', 'yes with a verdict records the member''s rating');
SELECT ok(
  (SELECT status = 'active' AND source = 'did_you_go' FROM app.ratings WHERE member_id = pg_temp.m(1) AND place_id = pg_temp.pl(1))
    AND NOT private.rating_counts(pg_temp.m(1), pg_temp.pl(1), 'did_you_go', NULL)
    AND EXISTS (SELECT 1 FROM app.been_here WHERE member_id = pg_temp.m(1) AND place_id = pg_temp.pl(1) AND source = 'did_you_go'),
  'it is current and private: Been here is marked and the rating counts for nothing in public'
);
SELECT throws_ok(
  format('SELECT api.answer_did_you_go(%L, true, NULL, NULL)', pg_temp.pl(1)), 'PT404', NULL, 'a question is answered once'
);
SELECT throws_ok(
  format('SELECT api.answer_did_you_go(%L, false, %L, NULL)', pg_temp.pl(3), 'no'), 'PT400', NULL, 'no verdict with a no'
);
SELECT is(api.answer_did_you_go(pg_temp.pl(3), false, NULL, NULL) ->> 'status', 'answered', 'a plain no is recorded');

-- A private answer never cancels a public vote, and a public post replaces a private answer.
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, publish_at)
VALUES ('00000000-0000-4000-8000-0000000043b1', '00000000-0000-4000-8000-0000000043c1', pg_temp.m(1), pg_temp.pl(4), 'public', now());
INSERT INTO app.ratings (member_id, place_id, verdict, source, source_id, status, active_from, created_at)
VALUES (pg_temp.m(1), pg_temp.pl(4), 'worth_it', 'post', '00000000-0000-4000-8000-0000000043b1', 'active', now() - interval '40 days', now() - interval '40 days');
SELECT is(
  api.answer_did_you_go(pg_temp.pl(4), true, 'no', NULL) -> 'rating' ->> 'verdict', 'worth_it',
  'yes with a verdict leaves a rating from a post alone, even past 30 days'
);
SELECT is(
  (SELECT array_agg(row(source, status)::text) FROM app.ratings WHERE member_id = pg_temp.m(1) AND place_id = pg_temp.pl(4)),
  ARRAY['(post,active)'], 'so the public vote still counts'
);
SELECT is(
  private.take_rating(pg_temp.m(1), pg_temp.pl(1), 'mid', NULL, 'post', '00000000-0000-4000-8000-0000000043b1') ->> 'reused',
  'false', 'a post at a place with a "Did you go?" rating makes its own'
);
SELECT is(
  (SELECT status FROM app.ratings WHERE member_id = pg_temp.m(1) AND place_id = pg_temp.pl(1) AND source = 'did_you_go'),
  'superseded', 'and the private one is superseded'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.been_here WHERE member_id = pg_temp.m(1) AND place_id = pg_temp.pl(3)), 'without Been here'
);

-- Read-only mode, and the job.
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'read_only';
SELECT is(api.save_place(pg_temp.pl(5)) ->> 'status', 'read_only', 'nothing is saved while the app is read-only');
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
SELECT is(
  (SELECT schedule FROM cron.job WHERE jobname = 'ask_did_you_go'), '*/5 17 * * *', '"Did you go?" goes out over 18:00-18:55 Lagos time'
);

SELECT * FROM finish();
ROLLBACK;
