-- DB-47 Overture import: scope, matching, re-runs that respect the team's work (FR-PLC-18), the
-- team's answers to reviews, and no way in for the API roles.
BEGIN;
SELECT plan(55);

-- A staged Overture place at a point offset from Lekki (3.47, 6.44): 0.0001 degrees is about 11 m.
CREATE FUNCTION pg_temp.stage(
  p_id text, p_name text, p_category text, p_confidence real, p_dx double precision, p_dy double precision,
  p_status text DEFAULT NULL
) RETURNS void LANGUAGE sql AS $$
  INSERT INTO app.overture_staging (overture_id, name, overture_category, confidence, operating_status, sources, lon, lat)
  VALUES (p_id, p_name, p_category, p_confidence, p_status, ARRAY['meta'], 3.47 + p_dx, 6.44 + p_dy);
$$;

CREATE FUNCTION pg_temp.place_for(p_overture_id text) RETURNS uuid LANGUAGE sql AS $$
  SELECT place_id FROM app.overture_links WHERE overture_id = p_overture_id;
$$;

CREATE FUNCTION pg_temp.review_for(p_overture_id text) RETURNS app.place_import_reviews LANGUAGE sql AS $$
  SELECT * FROM app.place_import_reviews WHERE overture_id = p_overture_id ORDER BY id DESC LIMIT 1;
$$;

CREATE FUNCTION pg_temp.point(p_dx double precision, p_dy double precision) RETURNS extensions.geometry LANGUAGE sql AS $$
  SELECT extensions.ST_SetSRID(extensions.ST_MakePoint(3.47 + p_dx, 6.44 + p_dy), 4326);
$$;

-- Places NOW already has: a member's pending place, and the team's live places.
INSERT INTO auth.users (id, aud, role) VALUES ('00000000-0000-4000-8000-000000004701', 'authenticated', 'authenticated');
INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000004701', 'db47_adder');
INSERT INTO app.places (id, name, category_id, geom, source, status, added_by) VALUES
  ('00000000-0000-4000-8000-0000000047a1', 'Mama Titi Kitchen', 'street_food', pg_temp.point(0.0100, 0), 'member', 'pending',
   '00000000-0000-4000-8000-000000004701');
INSERT INTO app.places (id, name, category_id, geom, source, status) VALUES
  ('00000000-0000-4000-8000-0000000047a2', 'Terra Kulture', 'art_gallery', pg_temp.point(0.0200, 0), 'team', 'live'),
  ('00000000-0000-4000-8000-0000000047a3', 'Palms Food Court', 'restaurant', pg_temp.point(0.0300, 0), 'team', 'live'),
  ('00000000-0000-4000-8000-0000000047a4', 'Palms Food Hall', 'restaurant', pg_temp.point(0.0301, 0), 'team', 'live'),
  ('00000000-0000-4000-8000-0000000047a5', 'Shiro', 'lounge', pg_temp.point(0.0400, 0), 'team', 'live');

-- Run 1.
SELECT pg_temp.stage('ovt-db47-new', 'Bukka Hut Lekki', 'african_restaurant', 0.9, 0, 0);
SELECT pg_temp.stage('ovt-db47-dup', 'Bukka Hut Lekki', 'african_restaurant', 0.8, 0.0001, 0);
SELECT pg_temp.stage('ovt-db47-low', 'Low Confidence Grill', 'restaurant', 0.5, 0.0500, 0);
SELECT pg_temp.stage('ovt-db47-oos', 'Smile Dental Clinic', 'dentist', 0.9, 0.0510, 0);
SELECT pg_temp.stage('ovt-db47-bad', 'Hidden' || chr(8203) || 'Bar', 'bar', 0.9, 0.0520, 0);
SELECT pg_temp.stage('ovt-db47-cls', 'Gone Lounge', 'lounge', 0.9, 0.0530, 0, 'permanently_closed');
SELECT pg_temp.stage('ovt-db47-pnd', 'Mama Titi Kitchen', 'restaurant', 0.9, 0.0101, 0);
SELECT pg_temp.stage('ovt-db47-tm1', 'Terra Kulture', 'art_gallery', 0.95, 0.0201, 0);
SELECT pg_temp.stage('ovt-db47-cat', 'Terra Kulture', 'restaurant', 0.9, 0.0201, 0.0001);
SELECT pg_temp.stage('ovt-db47-sev', 'Palms Food Court Lekki', 'restaurant', 0.9, 0.0302, 0);
SELECT pg_temp.stage('ovt-db47-wk', 'Shiro Lounge', 'lounge', 0.9, 0.0401, 0);
SELECT pg_temp.stage('ovt-db47-cor', 'Nok by Alara', 'restaurant', 0.9, 0.0600, 0);
SELECT pg_temp.stage('ovt-db47-shut', 'Closing Soon Bar', 'bar', 0.9, 0.0700, 0);

CREATE TEMP TABLE db47_run1 AS SELECT private.apply_overture_import('2026-09-23.1') AS counts;

SELECT is(
  (SELECT counts FROM db47_run1),
  '{"added": 3, "updated": 0, "unchanged": 0, "auto_matched": 2, "sent_to_review": 4, "waiting_for_review": 0,
    "skipped_low_confidence": 1, "skipped_out_of_area": 0, "skipped_licence": 0, "skipped_out_of_scope": 1, "skipped_bad_name": 1, "skipped_closed": 1}'::jsonb,
  'the first run reports what it did with each place'
);
SELECT is((SELECT count(*) FROM app.overture_staging), 0::bigint, 'the staging table is emptied');

-- Added: a live Overture place, under NOW's category.
SELECT is(
  (SELECT row(name, category_id, source, status, overture_id)::text FROM app.places WHERE id = pg_temp.place_for('ovt-db47-new')),
  '("Bukka Hut Lekki",restaurant,overture,live,ovt-db47-new)',
  'a new place is added live, and any kind of restaurant is a restaurant'
);
SELECT is(
  (SELECT row(how, sources, release)::text FROM app.overture_links WHERE overture_id = 'ovt-db47-new'),
  '(imported,{meta},2026-09-23.1)',
  'its link keeps the source datasets and the release, for attribution'
);
SELECT is(pg_temp.place_for('ovt-db47-dup'), pg_temp.place_for('ovt-db47-new'), 'a duplicate in the same release joins its better copy');
SELECT is(
  (SELECT how FROM app.overture_links WHERE overture_id = 'ovt-db47-dup'), 'auto_match', 'and is recorded as a match'
);
SELECT is(
  (SELECT count(*) FROM app.places WHERE name = 'Bukka Hut Lekki'), 1::bigint, 'so there is one Bukka Hut Lekki'
);

-- Skipped.
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM app.overture_links
    WHERE overture_id IN ('ovt-db47-low', 'ovt-db47-oos', 'ovt-db47-bad', 'ovt-db47-cls')
  ),
  'low-confidence, out-of-scope, badly named and closed places are not imported'
);

-- Matched to the team's place, which keeps its own details.
SELECT is(pg_temp.place_for('ovt-db47-tm1'), '00000000-0000-4000-8000-0000000047a2'::uuid, 'a clear match links to the team''s place');
SELECT is(
  (SELECT row(name, source, overture_id)::text FROM app.places WHERE id = '00000000-0000-4000-8000-0000000047a2'),
  '("Terra Kulture",team,)',
  'the team''s place is left as it was'
);

-- Sent to the team.
SELECT is((pg_temp.review_for('ovt-db47-pnd')).reason, 'near_pending_place', 'a match with a member''s pending place goes to the team');
SELECT is(
  (pg_temp.review_for('ovt-db47-pnd')).candidate_place_ids,
  ARRAY['00000000-0000-4000-8000-0000000047a1'::uuid],
  'naming the pending place'
);
SELECT is(
  (SELECT row(status, name, updated_at = created_at)::text FROM app.places WHERE id = '00000000-0000-4000-8000-0000000047a1'),
  '(pending,"Mama Titi Kitchen",t)',
  'and the pending place is not touched'
);
SELECT is((pg_temp.review_for('ovt-db47-cat')).reason, 'different_category', 'a similar name nearby under another chip goes to the team');
SELECT is((pg_temp.review_for('ovt-db47-sev')).reason, 'several_candidates', 'several similar places nearby go to the team');
SELECT is(
  (pg_temp.review_for('ovt-db47-sev')).candidate_place_ids,
  ARRAY['00000000-0000-4000-8000-0000000047a3', '00000000-0000-4000-8000-0000000047a4']::uuid[],
  'with the candidates, closest name first'
);
SELECT is((pg_temp.review_for('ovt-db47-wk')).reason, 'weak_name_match', 'a name only somewhat alike goes to the team');
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.overture_links WHERE overture_id IN ('ovt-db47-pnd', 'ovt-db47-cat', 'ovt-db47-sev', 'ovt-db47-wk')),
  'nothing is linked or added for a place in review'
);

-- Between runs: the team corrects a name, and a place closes.
UPDATE app.places SET name = 'NOK by Alara', corrected_fields = '{name}' WHERE id = pg_temp.place_for('ovt-db47-cor');
UPDATE app.places SET status = 'closed' WHERE id = pg_temp.place_for('ovt-db47-new');

-- Run 2: the same places again, some changed.
SELECT pg_temp.stage('ovt-db47-new', 'Bukka Hut Lekki Phase 1', 'african_restaurant', 0.9, 0, 0);
SELECT pg_temp.stage('ovt-db47-dup', 'Bukka Hut Lekki', 'african_restaurant', 0.8, 0.0001, 0);
SELECT pg_temp.stage('ovt-db47-pnd', 'Mama Titi Kitchen', 'restaurant', 0.9, 0.0101, 0);
SELECT pg_temp.stage('ovt-db47-tm1', 'Terra Kulture', 'art_gallery', 0.95, 0.0201, 0);
SELECT pg_temp.stage('ovt-db47-cat', 'Terra Kulture', 'restaurant', 0.9, 0.0201, 0.0001);
SELECT pg_temp.stage('ovt-db47-sev', 'Palms Food Court Lekki', 'restaurant', 0.9, 0.0302, 0);
SELECT pg_temp.stage('ovt-db47-wk', 'Shiro Lounge', 'lounge', 0.9, 0.0401, 0);
SELECT pg_temp.stage('ovt-db47-cor', 'Nok By Alara Restaurant', 'bakery', 0.9, 0.0601, 0);
SELECT pg_temp.stage('ovt-db47-shut', 'Closing Soon Bar', 'bar', 0.9, 0.0700, 0, 'permanently_closed');

CREATE TEMP TABLE db47_run2 AS SELECT private.apply_overture_import('2026-10-22.0') AS counts;

SELECT is(
  (SELECT counts FROM db47_run2),
  '{"added": 0, "updated": 1, "unchanged": 3, "auto_matched": 0, "sent_to_review": 1, "waiting_for_review": 4,
    "skipped_low_confidence": 0, "skipped_out_of_area": 0, "skipped_licence": 0, "skipped_out_of_scope": 0, "skipped_bad_name": 0, "skipped_closed": 0}'::jsonb,
  'the second run adds nothing new and leaves reviews waiting'
);
SELECT is(
  (SELECT count(*) FROM app.places WHERE source = 'overture'), 3::bigint, 'a re-run never duplicates'
);
SELECT is(
  (SELECT row(status, name)::text FROM app.places WHERE id = pg_temp.place_for('ovt-db47-new')),
  '(closed,"Bukka Hut Lekki")',
  'a closed place is not reopened or changed'
);
SELECT is(
  (SELECT row(name, category_id)::text FROM app.places WHERE id = pg_temp.place_for('ovt-db47-cor')),
  '("NOK by Alara",bakery)',
  'the team''s corrected name is kept while the other details update'
);
SELECT ok(
  (SELECT extensions.ST_Equals(geom, pg_temp.point(0.0601, 0)) FROM app.places WHERE id = pg_temp.place_for('ovt-db47-cor')),
  'and the pin moves with Overture'
);
SELECT is(
  (SELECT release FROM app.overture_links WHERE overture_id = 'ovt-db47-cor'), '2026-10-22.0', 'links record the latest release'
);
SELECT is((pg_temp.review_for('ovt-db47-shut')).reason, 'closed_in_overture', 'a live place Overture says has closed goes to the team');
SELECT is(
  (SELECT status FROM app.places WHERE id = pg_temp.place_for('ovt-db47-shut')), 'live', 'and stays live until the team decides'
);
SELECT is(
  (SELECT count(*) FROM app.place_import_reviews WHERE resolved_at IS NULL), 5::bigint, 'a review is never raised twice'
);

-- The team answers.
SELECT throws_ok(
  format(
    'SELECT private.resolve_place_import_review(%s, %L, %L)', (pg_temp.review_for('ovt-db47-pnd')).id, 'same_place',
    '00000000-0000-4000-8000-0000000047a2'
  ),
  'PT404', NULL, 'same_place must name one of the review''s candidates'
);
SELECT throws_ok(
  format(
    'SELECT private.resolve_place_import_review(%s, %L, %L)', (pg_temp.review_for('ovt-db47-pnd')).id, 'same_place',
    '00000000-0000-4000-8000-0000000047a1'
  ),
  'PT404', NULL, 'a member''s pending place is approved before anything is linked to it'
);
UPDATE app.places SET status = 'live' WHERE id = '00000000-0000-4000-8000-0000000047a1';
SELECT is(
  private.resolve_place_import_review((pg_temp.review_for('ovt-db47-pnd')).id, 'same_place', '00000000-0000-4000-8000-0000000047a1'),
  '00000000-0000-4000-8000-0000000047a1'::uuid,
  'once it is approved, the team can say it is the same place'
);
SELECT is(
  (SELECT row(how, place_id)::text FROM app.overture_links WHERE overture_id = 'ovt-db47-pnd'),
  '(team_match,00000000-0000-4000-8000-0000000047a1)',
  'which links it'
);

CREATE TEMP TABLE db47_new_place AS
SELECT private.resolve_place_import_review((pg_temp.review_for('ovt-db47-cat')).id, 'new_place') AS id;
SELECT is(
  (SELECT row(name, category_id, status, source)::text FROM app.places WHERE id = (SELECT id FROM db47_new_place)),
  '("Terra Kulture",restaurant,live,overture)',
  'the team can say it is a new place, which is added live'
);
SELECT is(pg_temp.place_for('ovt-db47-cat'), (SELECT id FROM db47_new_place), 'and linked so it is never added twice');

SELECT is(
  private.resolve_place_import_review((pg_temp.review_for('ovt-db47-sev')).id, 'ignore'), NULL::uuid, 'the team can ignore a place'
);
SELECT is((SELECT how FROM app.overture_links WHERE overture_id = 'ovt-db47-sev'), 'ignored', 'which is remembered');

SELECT is(
  private.resolve_place_import_review((pg_temp.review_for('ovt-db47-shut')).id, 'keep_open'),
  pg_temp.place_for('ovt-db47-shut'),
  'the team can keep a place open'
);

SELECT throws_ok(
  format('SELECT private.resolve_place_import_review(%s, %L)', (pg_temp.review_for('ovt-db47-wk')).id, 'close'),
  'PT400', NULL, 'an answer that doesn''t fit the reason is refused'
);
SELECT throws_ok(
  format('SELECT private.resolve_place_import_review(%s, %L)', (pg_temp.review_for('ovt-db47-wk')).id, 'same_place'),
  'PT400', NULL, 'same_place needs the place'
);
SELECT throws_ok(
  format('SELECT private.resolve_place_import_review(%s, %L)', (pg_temp.review_for('ovt-db47-wk')).id, 'approve'),
  'PT400', NULL, 'an unknown answer is refused'
);
SELECT throws_ok(
  format('SELECT private.resolve_place_import_review(%s, %L)', (pg_temp.review_for('ovt-db47-sev')).id, 'new_place'),
  'PT404', NULL, 'a review already answered gives not found'
);
SELECT throws_ok(
  format(
    'SELECT private.resolve_place_import_review(%s, %L, %L)', (pg_temp.review_for('ovt-db47-wk')).id, 'same_place',
    '00000000-0000-4000-8000-0000000047ff'
  ),
  'PT404', NULL, 'a missing place gives not found'
);

-- Run 3: the team's answers stand.
SELECT pg_temp.stage('ovt-db47-sev', 'Palms Food Court Lekki', 'restaurant', 0.9, 0.0302, 0);
SELECT pg_temp.stage('ovt-db47-shut', 'Closing Soon Bar', 'bar', 0.9, 0.0700, 0, 'permanently_closed');
SELECT pg_temp.stage('ovt-db47-cat', 'Terra Kulture', 'restaurant', 0.9, 0.0201, 0.0001);
CREATE TEMP TABLE db47_run3 AS SELECT private.apply_overture_import('2026-11-19.0') AS counts;
SELECT is(
  (SELECT (counts ->> 'unchanged')::integer FROM db47_run3), 3, 'an ignored place, a kept-open place and a team-added place are left alone'
);
SELECT is(
  (SELECT count(*) FROM app.place_import_reviews WHERE overture_id = 'ovt-db47-shut'), 1::bigint, 'a kept-open place is not asked about again'
);

SELECT private.resolve_place_import_review((pg_temp.review_for('ovt-db47-wk')).id, 'new_place');
SELECT pg_temp.stage('ovt-db47-shut2', 'Shiro Lounge Two', 'lounge', 0.9, 0.0800, 0);
SELECT private.apply_overture_import('2026-11-19.0');
SELECT pg_temp.stage('ovt-db47-shut2', 'Shiro Lounge Two', 'lounge', 0.9, 0.0800, 0, 'permanently_closed');
SELECT private.apply_overture_import('2026-12-17.0');
SELECT is(
  private.resolve_place_import_review((pg_temp.review_for('ovt-db47-shut2')).id, 'close'),
  pg_temp.place_for('ovt-db47-shut2'),
  'the team can close a place Overture says has closed'
);
SELECT is(
  (SELECT status FROM app.places WHERE id = pg_temp.place_for('ovt-db47-shut2')), 'closed', 'which keeps its posts but is never a pin'
);

-- A link a merge moved onto the team's place (DB-48) never rewrites that place.
UPDATE app.overture_links SET place_id = '00000000-0000-4000-8000-0000000047a5' WHERE overture_id = 'ovt-db47-cor';
SELECT pg_temp.stage('ovt-db47-cor', 'Something Else Entirely', 'bakery', 0.9, 0.0400, 0);
SELECT private.apply_overture_import('2027-01-14.0');
SELECT is(
  (SELECT row(name, category_id, source)::text FROM app.places WHERE id = '00000000-0000-4000-8000-0000000047a5'),
  '(Shiro,lounge,team)',
  'an imported record linked to another place never overwrites it'
);

-- Run 4: a place outside Lagos, or from a source whose licence the team hasn't checked, is never
-- imported, whatever the extract says (NFR-LEG-01).
SELECT pg_temp.stage('ovt-db47-far', 'Abuja Grill', 'restaurant', 0.9, 4.0, 2.6);
INSERT INTO app.overture_staging (overture_id, name, overture_category, confidence, sources, lon, lat) VALUES
  ('ovt-db47-osm', 'Mapped Elsewhere Cafe', 'cafe', 0.9, ARRAY['meta', 'OpenStreetMap'], 3.57, 6.44),
  ('ovt-db47-nos', 'No Source Cafe', 'cafe', 0.9, '{}', 3.58, 6.44),
  ('ovt-db47-fsq', 'Foursquare Cafe', 'cafe', 0.9, ARRAY['Foursquare', 'Overture'], 3.59, 6.44);
CREATE TEMP TABLE db47_run4 AS SELECT private.apply_overture_import('2027-02-11.0') AS counts;
SELECT is(
  (SELECT (counts ->> 'skipped_out_of_area')::integer FROM db47_run4), 1, 'a place outside the Lagos State box is skipped'
);
SELECT is(
  (SELECT (counts ->> 'skipped_licence')::integer FROM db47_run4), 2,
  'a place with an unchecked source (OpenStreetMap) or no source is skipped'
);
SELECT ok(
  NOT EXISTS (SELECT 1 FROM app.overture_links WHERE overture_id IN ('ovt-db47-far', 'ovt-db47-osm', 'ovt-db47-nos')),
  'so none of them is imported'
);
SELECT is(
  (SELECT how FROM app.overture_links WHERE overture_id = 'ovt-db47-fsq'), 'imported', 'checked sources match in any case'
);

-- Checks on input and access.
SELECT throws_ok(
  $$INSERT INTO app.overture_staging (overture_id, name, overture_category, confidence, operating_status, lon, lat)
    VALUES ('ovt-db47-chk', 'A Place', 'bar', 0.9, 'gone', 3.47, 6.44)$$,
  '23514', NULL, 'staged places carry only Overture''s statuses'
);
SELECT throws_ok($$SELECT private.apply_overture_import('latest')$$, '22023', NULL, 'the release must be named');
SELECT throws_ok(
  $$UPDATE app.places SET corrected_fields = '{address}' WHERE id = '00000000-0000-4000-8000-0000000047a2'$$,
  '23514', NULL, 'only name, category and pin can be marked corrected'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY[
      'app.overture_category_map', 'app.overture_licensed_sources', 'app.overture_staging', 'app.overture_links',
      'app.place_import_reviews'
    ]) AS t(name)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_table_privilege(r.role_name, t.name, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  ),
  'API roles have no rights on the import tables'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY[
      'private.overture_category(text)', 'private.apply_overture_import(text,real)',
      'private.resolve_place_import_review(bigint,text,uuid)'
    ]) AS f(signature)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_function_privilege(r.role_name, f.signature, 'EXECUTE')
  ),
  'API roles can''t run the import or answer reviews'
);

SELECT * FROM finish();
ROLLBACK;
