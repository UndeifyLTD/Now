-- DB-48 place merge: posts move, one current rating per member (the newer, keeping the earlier
-- creation time), one save and one "Been here" per member, old IDs resolve to the survivor, the
-- import's links follow it, and the record undoes it all (EC-37, FR-PLC-19).
BEGIN;
SELECT plan(42);

INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000048' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000048' || lpad(n::text, 2, '0')
FROM generate_series(1, 3) AS n;
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-0000000048' || lpad(n::text, 2, '0'))::uuid, 'db48_' || n FROM generate_series(1, 3) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db48_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000048' || lpad(p_n::text, 2, '0'))::uuid;
$$;
-- A is the duplicate, B the survivor, C was merged into A long ago, P is member 1's new place.
CREATE FUNCTION pg_temp.pl(p_tag text) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-00000000490' || CASE p_tag WHEN 'A' THEN '1' WHEN 'B' THEN '2' WHEN 'C' THEN '3' WHEN 'D' THEN '5' WHEN 'E' THEN '6' ELSE '4' END)::uuid;
$$;
INSERT INTO app.places (id, name, category_id, geom, source, status, overture_id)
VALUES (pg_temp.pl('A'), 'Cafe One', 'cafe', extensions.ST_SetSRID(extensions.ST_MakePoint(3.41, 6.44), 4326), 'overture', 'live', 'ovt-db48-aaaa');
INSERT INTO app.places (id, name, category_id, geom, source, status, added_by) VALUES
  (pg_temp.pl('B'), 'Cafe One Lekki', 'cafe', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4101, 6.44), 4326), 'team', 'live', NULL),
  (pg_temp.pl('P'), 'Cafe Uno', 'cafe', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4102, 6.44), 4326), 'member', 'pending', pg_temp.m(1));
INSERT INTO app.places (id, name, category_id, geom, source, status, merged_into)
VALUES (pg_temp.pl('C'), 'Cafe 1', 'cafe', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4103, 6.44), 4326), 'team', 'merged', pg_temp.pl('A'));
INSERT INTO app.overture_links (overture_id, place_id, how, release) VALUES ('ovt-db48-aaaa', pg_temp.pl('A'), 'imported', '2026-09');

SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, publish_at, status, published_on, day_rank, deleted_on) VALUES
  ('00000000-0000-4000-8000-0000000049a1', '00000000-0000-4000-8000-0000000049c1', pg_temp.m(1), pg_temp.pl('A'), 'public', now(), 'live', current_date, 1, NULL),
  ('00000000-0000-4000-8000-0000000049a2', '00000000-0000-4000-8000-0000000049c2', pg_temp.m(2), pg_temp.pl('A'), 'public', now(), 'deleted', NULL, NULL, current_date),
  ('00000000-0000-4000-8000-0000000049a3', '00000000-0000-4000-8000-0000000049c3', pg_temp.m(1), pg_temp.pl('P'), 'public', now(), 'live', current_date, 2, NULL);
SELECT set_config('now.bulk_mode', 'off', true);

-- Member 1 rated A 10 days ago and B 2 days ago; member 2 rated A only.
INSERT INTO app.ratings (id, member_id, place_id, verdict, source, source_id, status, active_from, created_at) VALUES
  ('00000000-0000-4000-8000-0000000049f1', pg_temp.m(1), pg_temp.pl('A'), 'worth_it', 'post', '00000000-0000-4000-8000-0000000049a1', 'active', now() - interval '10 days', now() - interval '10 days'),
  ('00000000-0000-4000-8000-0000000049f2', pg_temp.m(1), pg_temp.pl('B'), 'mid', 'post', '00000000-0000-4000-8000-0000000049e1', 'active', now() - interval '2 days', now() - interval '2 days'),
  ('00000000-0000-4000-8000-0000000049f3', pg_temp.m(2), pg_temp.pl('A'), 'no', 'post', '00000000-0000-4000-8000-0000000049a2', 'removed', NULL, now() - interval '4 days');
-- Saves: member 1 at A (5 days ago) and B (1 day ago), member 2 at A. "Been here": member 1 at A
-- (yesterday) and B (5 days ago).
INSERT INTO app.saves (id, member_id, place_id, created_at) VALUES
  ('00000000-0000-4000-8000-0000000049d1', pg_temp.m(1), pg_temp.pl('A'), now() - interval '5 days'),
  ('00000000-0000-4000-8000-0000000049d2', pg_temp.m(1), pg_temp.pl('B'), now() - interval '1 day'),
  ('00000000-0000-4000-8000-0000000049d3', pg_temp.m(2), pg_temp.pl('A'), now() - interval '3 days');
INSERT INTO app.been_here (member_id, place_id, source, created_at) VALUES
  (pg_temp.m(1), pg_temp.pl('A'), 'tap', now() - interval '1 day'),
  (pg_temp.m(1), pg_temp.pl('B'), 'did_you_go', now() - interval '5 days');
INSERT INTO app.notifications (member_id, type, ref) VALUES (pg_temp.m(2), 'did_you_go', pg_temp.pl('A'));
INSERT INTO app.place_stats (place_id, eligible_public_post_count) VALUES (pg_temp.pl('A'), 1);
DELETE FROM analytics.events;

SELECT ok(
  NOT has_function_privilege('authenticated', 'private.merge_places(uuid,uuid)', 'EXECUTE')
    AND NOT has_function_privilege('service_role', 'private.unmerge_places(uuid)', 'EXECUTE')
    AND NOT has_table_privilege('authenticated', 'app.place_merges', 'SELECT'),
  'only NOW''s own staff and import code can merge'
);
SELECT throws_ok(format('SELECT private.merge_places(%L, %L)', pg_temp.pl('A'), pg_temp.pl('A')), 'PT400', NULL, 'a place can''t merge into itself');
SELECT throws_ok(format('SELECT private.merge_places(%L, %L)', pg_temp.pl('A'), pg_temp.pl('P')), 'PT404', NULL, 'nor into a place the team hasn''t checked');
SELECT throws_ok(format('SELECT private.merge_places(%L, %L)', pg_temp.pl('A'), pg_temp.pl('C')), 'PT404', NULL, 'nor into a merged one');

CREATE TEMP TABLE db48_merge AS SELECT private.merge_places(pg_temp.pl('A'), pg_temp.pl('B')) AS id;

-- The old place points at the survivor.
SELECT is(
  (SELECT row(status, merged_into)::text FROM app.places WHERE id = pg_temp.pl('A')),
  row('merged', pg_temp.pl('B'))::text, 'the duplicate is merged into the survivor'
);
SELECT is(private.resolve_place(pg_temp.pl('A')), pg_temp.pl('B'), 'its old ID resolves to the survivor');
SELECT is(private.resolve_public_id((SELECT public_id FROM app.places WHERE id = pg_temp.pl('A'))), pg_temp.pl('B'), 'and so does its share link');
SELECT is(private.resolve_place(pg_temp.pl('C')), pg_temp.pl('B'), 'a place merged into it before now points at the survivor too');
SELECT is(private.resolve_place(pg_temp.pl('B')), pg_temp.pl('B'), 'a place that wasn''t merged is itself');

-- What moved.
SELECT is((SELECT count(*) FROM app.posts WHERE place_id = pg_temp.pl('B') AND id::text LIKE '%49a_'), 2::bigint, 'its posts move, deleted ones included');
SELECT is(
  (SELECT array_agg(row(id, status)::text ORDER BY id) FROM app.ratings WHERE member_id = pg_temp.m(1)),
  ARRAY['(00000000-0000-4000-8000-0000000049f1,superseded)', '(00000000-0000-4000-8000-0000000049f2,active)'],
  'a member who rated both keeps the newer rating'
);
SELECT ok(
  (SELECT abs(extract(epoch FROM created_at - (now() - interval '10 days'))) < 1 FROM app.ratings WHERE id = '00000000-0000-4000-8000-0000000049f2'),
  'with the earlier creation time, so the 30-day rule isn''t reset'
);
SELECT is(
  (SELECT count(*) FROM app.ratings WHERE place_id = pg_temp.pl('A')), 0::bigint, 'every rating has moved'
);
SELECT is(
  (SELECT array_agg(id ORDER BY id) FROM app.saves WHERE place_id = pg_temp.pl('B')),
  ARRAY['00000000-0000-4000-8000-0000000049d2', '00000000-0000-4000-8000-0000000049d3']::uuid[],
  'one save per member: the newer stays'
);
SELECT is(
  (SELECT array_agg(row(member_id, source)::text) FROM app.been_here WHERE member_id = pg_temp.m(1)),
  ARRAY[row(pg_temp.m(1), 'tap')::text], 'one "Been here" per member: the newer stays, at the survivor'
);
SELECT is(
  (SELECT row(place_id, how)::text FROM app.overture_links WHERE overture_id = 'ovt-db48-aaaa'),
  row(pg_temp.pl('B'), 'team_match')::text, 'the import''s link follows the survivor as the team''s match'
);
SELECT is((SELECT ref FROM app.notifications WHERE member_id = pg_temp.m(2)), pg_temp.pl('B'), 'a "Did you go?" names the survivor');
SELECT ok(NOT EXISTS (SELECT 1 FROM app.place_stats WHERE place_id = pg_temp.pl('A')), 'the old totals go; the hourly refresh counts them at the survivor');
SELECT is((SELECT count(*) FROM analytics.events), 0::bigint, 'and no analytics event says a member did any of it');
SELECT is(
  (SELECT row(cardinality(posts), cardinality(ratings), cardinality(ratings_superseded), cardinality(saves),
              jsonb_array_length(saves_dropped), jsonb_array_length(been_here_dropped), cardinality(earlier_merges))::text
   FROM app.place_merges WHERE id = (SELECT id FROM db48_merge)),
  '(2,2,1,1,1,1,1)', 'the merge records what it moved and dropped'
);
SELECT throws_ok(format('SELECT private.merge_places(%L, %L)', pg_temp.pl('A'), pg_temp.pl('B')), 'PT404', NULL, 'a merged place can''t merge again');

-- Undo (FR-PLC-19).
SELECT private.unmerge_places((SELECT id FROM db48_merge));
SELECT is(
  (SELECT row(status, merged_into)::text FROM app.places WHERE id = pg_temp.pl('A')), '(live,)', 'undoing gives the place back its status'
);
SELECT is((SELECT count(*) FROM app.posts WHERE place_id = pg_temp.pl('A')), 2::bigint, 'and its posts');
SELECT is(
  (SELECT array_agg(row(id, place_id = pg_temp.pl('A'))::text ORDER BY id) FROM app.ratings WHERE id::text LIKE '%49f_'),
  ARRAY['(00000000-0000-4000-8000-0000000049f1,t)', '(00000000-0000-4000-8000-0000000049f2,f)', '(00000000-0000-4000-8000-0000000049f3,t)'],
  'and its ratings'
);
SELECT ok(
  (SELECT abs(extract(epoch FROM created_at - (now() - interval '2 days'))) < 1 FROM app.ratings WHERE id = '00000000-0000-4000-8000-0000000049f2'),
  'the survivor''s rating gets its own time back'
);
SELECT is(
  (SELECT status FROM app.ratings WHERE id = '00000000-0000-4000-8000-0000000049f1'), 'superseded',
  'a superseded rating stays superseded (it is final)'
);
SELECT is(
  (SELECT array_agg(row(id, place_id = pg_temp.pl('A'))::text ORDER BY id) FROM app.saves WHERE id::text LIKE '%49d_'),
  ARRAY['(00000000-0000-4000-8000-0000000049d1,t)', '(00000000-0000-4000-8000-0000000049d2,f)', '(00000000-0000-4000-8000-0000000049d3,t)'],
  'and its saves, the dropped one included'
);
SELECT is(
  (SELECT array_agg(row(place_id = pg_temp.pl('A'), source)::text ORDER BY source) FROM app.been_here WHERE member_id = pg_temp.m(1)),
  ARRAY['(f,did_you_go)', '(t,tap)'], 'and "Been here" at both'
);
SELECT is(
  (SELECT row(place_id, how)::text FROM app.overture_links WHERE overture_id = 'ovt-db48-aaaa'),
  row(pg_temp.pl('A'), 'imported')::text, 'and the import''s link as it was'
);
SELECT is(private.resolve_place(pg_temp.pl('C')), pg_temp.pl('A'), 'and the earlier merge points at it again');
SELECT ok((SELECT undone_at IS NOT NULL FROM app.place_merges WHERE id = (SELECT id FROM db48_merge)), 'the merge is marked undone');
SELECT throws_ok(format('SELECT private.unmerge_places(%L)', (SELECT id FROM db48_merge)), 'PT404', NULL, 'and can''t be undone twice');

-- A member's new place that turned out to exist.
CREATE TEMP TABLE db48_pending AS SELECT private.merge_places(pg_temp.pl('P'), pg_temp.pl('B')) AS id;
SELECT is(
  (SELECT row(status, added_by)::text FROM app.places WHERE id = pg_temp.pl('P')), '(merged,)',
  'a pending place merges too, and its adder link ends'
);
SELECT ok(
  private.place_visible((SELECT place_id FROM app.posts WHERE id = '00000000-0000-4000-8000-0000000049a3'), pg_temp.m(3)),
  'its posts are now at a place everyone can see'
);
SELECT private.unmerge_places((SELECT id FROM db48_pending));
SELECT is(
  (SELECT row(status, added_by)::text FROM app.places WHERE id = pg_temp.pl('P')), '(pending,)',
  'undone, it is pending again with nobody linked, so only the team sees it'
);

-- The rating that counts is kept (review M1); writes racing a merge follow it (H1); an undo
-- never brings back what the member removed since (M2); old merges lose their member data (M3).
INSERT INTO app.places (id, name, category_id, geom, source, status) VALUES
  (pg_temp.pl('D'), 'Grill House', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.42, 6.45), 4326), 'team', 'live'),
  (pg_temp.pl('E'), 'Grill House VI', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4201, 6.45), 4326), 'team', 'live');
INSERT INTO app.ratings (id, member_id, place_id, verdict, source, source_id, status, active_from, created_at) VALUES
  ('00000000-0000-4000-8000-0000000049f4', pg_temp.m(3), pg_temp.pl('D'), 'worth_it', 'post', '00000000-0000-4000-8000-0000000049e2', 'active', now() - interval '20 days', now() - interval '20 days'),
  ('00000000-0000-4000-8000-0000000049f5', pg_temp.m(3), pg_temp.pl('E'), 'no', 'did_you_go', '00000000-0000-4000-8000-0000000049e3', 'active', now() - interval '1 day', now() - interval '1 day');
INSERT INTO app.saves (id, member_id, place_id, created_at) VALUES
  ('00000000-0000-4000-8000-0000000049d4', pg_temp.m(3), pg_temp.pl('D'), now() - interval '6 days'),
  ('00000000-0000-4000-8000-0000000049d5', pg_temp.m(3), pg_temp.pl('E'), now() - interval '2 days');
CREATE TEMP TABLE db48_second AS SELECT private.merge_places(pg_temp.pl('D'), pg_temp.pl('E')) AS id;
SELECT is(
  (SELECT array_agg(row(id, status)::text ORDER BY id) FROM app.ratings WHERE member_id = pg_temp.m(3)),
  ARRAY['(00000000-0000-4000-8000-0000000049f4,active)', '(00000000-0000-4000-8000-0000000049f5,superseded)'],
  'a post''s rating, which counts, beats a newer "Did you go?" one, which never does'
);
INSERT INTO app.saves (member_id, place_id) VALUES (pg_temp.m(2), pg_temp.pl('D'));
SELECT is(
  (SELECT place_id FROM app.saves WHERE member_id = pg_temp.m(2) AND place_id IN (pg_temp.pl('D'), pg_temp.pl('E'))), pg_temp.pl('E'),
  'a save written at a merged place follows it to the survivor'
);
SELECT throws_ok(
  format($$INSERT INTO app.ratings (member_id, place_id, verdict, source, source_id) VALUES (%L, %L, 'mid', 'post', %L)$$,
    pg_temp.m(2), pg_temp.pl('D'), '00000000-0000-4000-8000-0000000049e4'),
  'PT404', NULL, 'a rating there is "not found", so the member rates the survivor'
);
DELETE FROM app.saves WHERE id = '00000000-0000-4000-8000-0000000049d5';
SELECT private.unmerge_places((SELECT id FROM db48_second));
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.saves WHERE member_id = pg_temp.m(3)),
  'undoing never brings back a save the member removed since'
);
CREATE TEMP TABLE db48_third AS SELECT private.merge_places(pg_temp.pl('D'), pg_temp.pl('E')) AS id;
UPDATE app.place_merges SET merged_at = now() - interval '91 days' WHERE id = (SELECT id FROM db48_third);
SELECT ok((private.cleanup() ->> 'merges_purged')::integer >= 2, 'the daily clean-up empties member data from old and undone merges');
SELECT is(
  (SELECT row(cardinality(saves), jsonb_array_length(saves_dropped), purged_at IS NOT NULL)::text FROM app.place_merges WHERE id = (SELECT id FROM db48_third)),
  '(0,0,t)', 'so the record keeps no member''s save'
);
SELECT throws_ok(format('SELECT private.unmerge_places(%L)', (SELECT id FROM db48_third)), 'PT404', NULL, 'and a purged merge can''t be undone');

SELECT * FROM finish();
ROLLBACK;
