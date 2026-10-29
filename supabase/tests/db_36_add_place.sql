-- DB-36 adding a place: pending and seen only by the adder and their friends (FR-PLC-07,
-- NFR-SAFE-02); "is this the same place?" shows only places the member can already see and is
-- repeated by the server (FR-PLC-11, decision 0011 point 7); the adder is never given out; a
-- rejected place is erased within 30 days (point 10).
BEGIN;
SELECT plan(45);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
UPDATE app.rate_limits SET max_count = 1000 WHERE action IN ('add_place', 'find_same_place');

INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000036' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated', '2348000036' || lpad(n::text, 2, '0')
FROM generate_series(1, 4) AS n;
INSERT INTO auth.sessions (id, user_id, created_at)
SELECT ('00000000-0000-4000-8000-0000000037' || lpad(n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000036' || lpad(n::text, 2, '0'))::uuid, now()
FROM generate_series(1, 4) AS n;
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-0000000036' || lpad(n::text, 2, '0'))::uuid, 'db36_' || n FROM generate_series(1, 4) AS n;
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
SELECT id, true, 1 FROM app.members WHERE username LIKE 'db36_%';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000036' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.as_member(p_n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object(
    'sub', pg_temp.m(p_n), 'session_id', ('00000000-0000-4000-8000-0000000037' || lpad(p_n::text, 2, '0'))::uuid, 'role', 'authenticated'
  )::text, true);
$$;
-- Members 1 and 2 are friends; 3 is a stranger to both.
INSERT INTO app.follows (follower_id, followed_id) VALUES (pg_temp.m(1), pg_temp.m(2)), (pg_temp.m(2), pg_temp.m(1));
UPDATE app.member_private SET posting_paused_until = now() + interval '3 days' WHERE member_id = pg_temp.m(4);

INSERT INTO app.areas (name, polygon)
VALUES ('DB36 Area', extensions.ST_Multi(extensions.ST_MakeEnvelope(3.40, 6.43, 3.44, 6.46, 4326)));
-- The pin the member stands at is (6.4400, 3.4200). About 30 m away a live Shawarma Corner, 500 m
-- away another; a friend's and a stranger's unchecked places next door; a rejected one.
INSERT INTO app.places (id, name, category_id, geom, source, status, added_by) VALUES
  ('00000000-0000-4000-8000-0000000038a1', 'Shawarma Corner', 'street_food', extensions.ST_SetSRID(extensions.ST_MakePoint(3.42027, 6.44), 4326), 'team', 'live', NULL),
  ('00000000-0000-4000-8000-0000000038a2', 'Shawarma Corner', 'street_food', extensions.ST_SetSRID(extensions.ST_MakePoint(3.42450, 6.44), 4326), 'team', 'live', NULL),
  ('00000000-0000-4000-8000-0000000038a3', 'Mama Put Spot', 'bukka', extensions.ST_SetSRID(extensions.ST_MakePoint(3.42010, 6.44), 4326), 'member', 'pending', pg_temp.m(2)),
  ('00000000-0000-4000-8000-0000000038a4', 'Hidden Home', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.42020, 6.44), 4326), 'member', 'pending', pg_temp.m(3)),
  ('00000000-0000-4000-8000-0000000038a5', 'Shawarma Corner Old', 'street_food', extensions.ST_SetSRID(extensions.ST_MakePoint(3.42005, 6.44), 4326), 'member', 'rejected', pg_temp.m(3));
CREATE FUNCTION pg_temp.find(p_name text) RETURNS jsonb LANGUAGE sql AS $$
  SELECT api.find_same_place(p_name, 6.44, 3.42) -> 'places';
$$;

SELECT ok(
  NOT has_function_privilege('anon', 'api.add_place(text,text,double precision,double precision,uuid[])', 'EXECUTE')
    AND NOT has_function_privilege('anon', 'api.find_same_place(text,double precision,double precision)', 'EXECUTE')
    AND has_function_privilege('authenticated', 'api.add_place(text,text,double precision,double precision,uuid[])', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'private.erase_rejected_places()', 'EXECUTE'),
  'members add places; guests can''t, and nobody reaches the helpers'
);

-- "Is this the same place?"
SELECT pg_temp.as_member(1);
SELECT is(
  pg_temp.find('shawarma corner'),
  jsonb_build_array(jsonb_build_object(
    'id', '00000000-0000-4000-8000-0000000038a1', 'public_id', (SELECT public_id FROM app.places WHERE id = '00000000-0000-4000-8000-0000000038a1'),
    'name', 'Shawarma Corner', 'category', 'street_food', 'pending', false, 'metres', 30
  )),
  'a similar live place within 100 m, its distance rounded; not the one 500 m away, nor a rejected one'
);
SELECT is(jsonb_array_length(pg_temp.find('Shawarma')), 1, 'part of the name is enough');
SELECT is(
  (SELECT jsonb_agg(item ->> 'name') FROM jsonb_array_elements(pg_temp.find('Mama Put')) AS item WHERE (item ->> 'pending')::boolean),
  '["Mama Put Spot"]'::jsonb, 'a friend''s unchecked place is shown, marked as unchecked'
);
SELECT ok(pg_temp.find('Mama Put')::text NOT LIKE '%' || pg_temp.m(2) || '%', 'without who added it');
SELECT is(pg_temp.find('Hidden Home'), '[]'::jsonb, 'a stranger''s unchecked place is never shown');
SELECT pg_temp.as_member(3);
SELECT is(pg_temp.find('Mama Put'), '[]'::jsonb, 'nor to a stranger the other way round');
SELECT is(jsonb_array_length(pg_temp.find('Hidden Home')), 1, 'but its adder sees their own');
SELECT pg_temp.as_member(1);
SELECT throws_ok($$SELECT api.find_same_place('   ', 6.44, 3.42)$$, 'PT400', NULL, 'a name is needed');
SELECT throws_ok($$SELECT api.find_same_place('Shawarma', 95, 3.42)$$, 'PT400', NULL, 'and a pin on Earth');
SELECT throws_ok(format('SELECT api.find_same_place(%L, 6.44, 3.42)', repeat('a', 501)), 'PT400', NULL, 'and not a page of text');

-- Six similar places: the first five shown, then the sixth once the member rules those out.
INSERT INTO app.places (id, name, category_id, geom, source, status)
SELECT ('00000000-0000-4000-8000-0000000039' || lpad(n::text, 2, '0'))::uuid, 'Suya Hub ' || n, 'suya_spot',
       extensions.ST_SetSRID(extensions.ST_MakePoint(3.4200 + n / 100000.0, 6.44), 4326), 'team', 'live'
FROM generate_series(1, 6) AS n;
SELECT is(jsonb_array_length(pg_temp.find('Suya Hub')), 5, 'at most five are shown');
SELECT is(
  api.add_place('Suya Hub', 'suya_spot', 6.44, 3.42,
    ARRAY(SELECT ('00000000-0000-4000-8000-0000000039' || lpad(n::text, 2, '0'))::uuid FROM generate_series(1, 5) AS n)
      || '00000000-0000-4000-8000-0000000038a4'::uuid) -> 'places' -> 0 ->> 'name',
  'Suya Hub 6', 'ruling out those five still asks about the sixth; a hidden place in the list changes nothing'
);
UPDATE app.places SET status = 'merged', merged_into = '00000000-0000-4000-8000-000000003901'
WHERE id = '00000000-0000-4000-8000-000000003906';
SELECT is(
  (SELECT count(*) FROM jsonb_array_elements(pg_temp.find('Suya Hub 6')) AS item WHERE item ->> 'name' = 'Suya Hub 6'),
  0::bigint, 'a merged place is never offered'
);

-- Adding.
SELECT is(
  (SELECT row(r ->> 'status', jsonb_array_length(r -> 'places'))::text
   FROM (SELECT api.add_place('Shawarma Corner', 'street_food', 6.44, 3.42) AS r) AS answer),
  '(check_same,1)', 'a similar place nearby is shown first, even if the app skipped the question'
);
SELECT is((SELECT count(*) FROM app.places WHERE added_by = pg_temp.m(1)), 0::bigint, 'and nothing is made');
CREATE TEMP TABLE db36_added AS
SELECT api.add_place('  Shawarma   Corner ', 'street_food', 6.44, 3.42, ARRAY['00000000-0000-4000-8000-0000000038a1'::uuid]) AS r;
SELECT is((SELECT r ->> 'status' FROM db36_added), 'added', 'once the member says it isn''t, the place is added');
SELECT is(
  (SELECT (r -> 'place') - 'id' - 'public_id' FROM db36_added),
  '{"name": "Shawarma Corner", "category": "street_food", "pending": true}'::jsonb,
  'with its name tidied, unchecked'
);
SELECT is(
  (SELECT row(status, source, added_by, area_id IS NOT NULL, extensions.ST_Y(geom), extensions.ST_X(geom))::text
   FROM app.places WHERE id = (SELECT (r -> 'place' ->> 'id')::uuid FROM db36_added)),
  row('pending', 'member', pg_temp.m(1), true, 6.44::float8, 3.42::float8)::text,
  'pending, added by them, in its area, at the confirmed pin'
);
SELECT ok((SELECT r::text NOT LIKE '%' || pg_temp.m(1) || '%' FROM db36_added), 'the answer never names who added it');
SELECT is(
  api.add_place('Shawarma Corner', 'street_food', 6.44, 3.42, ARRAY['00000000-0000-4000-8000-0000000038a1'::uuid]) -> 'place' ->> 'id',
  (SELECT r -> 'place' ->> 'id' FROM db36_added), 'a retry gives the same place back'
);
SELECT is((SELECT count(*) FROM app.places WHERE added_by = pg_temp.m(1)), 1::bigint, 'and makes no second one');
SELECT is(api.add_place('   ', 'bar', 6.44, 3.42) ->> 'status', 'name_invalid', 'a blank name is refused');
SELECT throws_ok($$SELECT api.add_place('Somewhere', 'casino', 6.44, 3.42)$$, 'PT400', NULL, 'an unknown category is a bad request');
SELECT throws_ok($$SELECT api.add_place('Somewhere', 'bar', 6.44, 181)$$, 'PT400', NULL, 'so is a pin off the Earth');

-- Who sees it (FR-PLC-07).
SELECT ok(
  private.place_visible((SELECT (r -> 'place' ->> 'id')::uuid FROM db36_added), pg_temp.m(2))
    AND NOT private.place_visible((SELECT (r -> 'place' ->> 'id')::uuid FROM db36_added), pg_temp.m(3))
    AND NOT private.place_visible((SELECT (r -> 'place' ->> 'id')::uuid FROM db36_added), NULL),
  'their friend sees it; a stranger and a guest don''t'
);
SELECT pg_temp.as_member(2);
SELECT is(
  (SELECT count(*) FROM jsonb_array_elements(pg_temp.find('Shawarma Corner')) AS item WHERE (item ->> 'pending')::boolean),
  1::bigint, 'and the friend''s own lookup finds it'
);

-- Limits.
SELECT pg_temp.as_member(4);
SELECT is(api.add_place('Paused Spot', 'bar', 6.45, 3.43) ->> 'status', 'posting_paused', 'a member whose posting is paused can''t add places');
INSERT INTO app.places (name, category_id, geom, source, status, added_by)
SELECT 'Pending ' || n, 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.5 + n / 100.0, 6.5), 4326), 'member', 'pending', pg_temp.m(3)
FROM generate_series(1, 20) AS n;
SELECT pg_temp.as_member(3);
SELECT is(api.add_place('One More', 'bar', 6.45, 3.43) ->> 'status', 'too_many_pending', 'at most 20 places waiting for the team');
UPDATE app.places SET status = 'rejected' WHERE added_by = pg_temp.m(3) AND name IN ('Pending 1', 'Pending 2', 'Pending 3', 'Pending 4');
SELECT is(api.add_place('One More', 'bar', 6.45, 3.43) ->> 'status', 'too_many_rejected', 'nor after three rejected in 30 days');
SELECT pg_temp.as_member(1);
-- Member 1 has made one place; asking "is this the same?" didn't count against the 10 a day.
UPDATE app.rate_limits SET max_count = 2 WHERE action = 'add_place';
SELECT is(api.add_place('Second Spot', 'bar', 6.45, 3.43) ->> 'status', 'added', 'a check_same answer doesn''t use up an add');
SELECT throws_ok($$SELECT api.add_place('Third Spot', 'bar', 6.452, 3.432)$$, 'PT429', NULL, 'but adds have a daily limit');
UPDATE app.rate_limits SET max_count = 1000 WHERE action = 'add_place';
UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'read_only';
SELECT is(api.add_place('Read Only Spot', 'bar', 6.45, 3.43) ->> 'status', 'read_only', 'nothing is added while the app is read-only');
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
SELECT set_config('request.jwt.claims', '', true);

-- Rejected places are erased within 30 days (decision 0011 point 10).
CREATE TEMP TABLE db36_place AS SELECT (r -> 'place' ->> 'id')::uuid AS id FROM db36_added;
UPDATE app.places SET status = 'rejected' WHERE id = (SELECT id FROM db36_place);
SELECT ok(
  (SELECT bool_and(rejected_at IS NOT NULL) FROM app.places WHERE id IN ((SELECT id FROM db36_place), '00000000-0000-4000-8000-0000000038a5')),
  'a rejection records when, whether made so or rejected later'
);
UPDATE app.places SET rejected_at = now() - interval '300 days' WHERE id = (SELECT id FROM db36_place);
SELECT ok(
  (SELECT rejected_at > now() - interval '1 minute' FROM app.places WHERE id = (SELECT id FROM db36_place)),
  'and nobody can backdate or postpone it'
);
SELECT is(private.erase_rejected_places(), 0, 'a place rejected today keeps its details for now');
ALTER TABLE app.places DISABLE TRIGGER places_rejected_at;
UPDATE app.places SET rejected_at = now() - interval '29 days' WHERE id = (SELECT id FROM db36_place);
ALTER TABLE app.places ENABLE TRIGGER places_rejected_at;
CREATE TEMP TABLE db36_cleanup AS SELECT private.cleanup() AS r;
SELECT is((SELECT (r ->> 'rejected_places')::integer FROM db36_cleanup), 1, 'the daily clean-up erases rejected places after 29 days');
SELECT is((private.health_facts() ->> 'rejected_places_overdue')::integer, 0, 'and the health check would flag one it missed');
SELECT is((SELECT r -> 'failed' FROM db36_cleanup), '[]'::jsonb, 'with every step done');
SELECT is(
  (SELECT row(name, geom, area_id, added_by, status)::text FROM app.places WHERE id = (SELECT id FROM db36_place)),
  row(NULL::text, NULL::extensions.geometry, NULL::uuid, NULL::uuid, 'rejected')::text,
  'its name, pin, area and adder are gone; the ID stays'
);
SELECT ok(
  NOT private.place_visible((SELECT id FROM db36_place), pg_temp.m(1)),
  'and nobody sees it, not even the adder'
);
SELECT is(private.erase_rejected_places(), 0, 'erasing twice changes nothing');
UPDATE app.places SET status = 'live', name = 'Reopened', geom = extensions.ST_SetSRID(extensions.ST_MakePoint(3.42, 6.44), 4326)
WHERE id = (SELECT id FROM db36_place);
SELECT ok(
  (SELECT rejected_at IS NULL FROM app.places WHERE id = (SELECT id FROM db36_place)),
  'a reopened place loses its rejection date'
);
UPDATE app.places SET status = 'closed' WHERE id = '00000000-0000-4000-8000-0000000038a3';
SELECT is(
  (SELECT added_by FROM app.places WHERE id = '00000000-0000-4000-8000-0000000038a3'), NULL::uuid,
  'a place the team approves or closes no longer records who added it'
);
UPDATE app.places SET added_by = pg_temp.m(2) WHERE id = '00000000-0000-4000-8000-0000000038a3';
SELECT is(
  (SELECT added_by FROM app.places WHERE id = '00000000-0000-4000-8000-0000000038a3'), NULL::uuid,
  'and it can''t be put back'
);

SELECT * FROM finish();
ROLLBACK;
