-- DB-30 place tables: shapes, rules, indexes and closed to the API roles.
BEGIN;
SELECT plan(22);

SELECT is((SELECT count(*) FROM app.categories), 20::bigint, 'the starter categories are seeded');
SELECT is(
  (SELECT array_agg(DISTINCT chip ORDER BY chip) FROM app.categories),
  ARRAY['cafes', 'drinks', 'eat', 'go_out', 'outdoors'],
  'every category sits under one of the five place chips'
);
SELECT throws_ok(
  $$INSERT INTO app.categories (id, name, chip) VALUES ('cheap_eats', 'Cheap eats', 'free_or_cheap')$$,
  '23514', NULL, 'free or cheap is a price filter, not a category chip'
);

INSERT INTO auth.users (id, aud, role) VALUES ('00000000-0000-4000-8000-000000003001', 'authenticated', 'authenticated');
INSERT INTO app.members (id, username) VALUES ('00000000-0000-4000-8000-000000003001', 'db30_adder');

SELECT lives_ok(
  $$INSERT INTO app.places (id, name, category_id, geom, source, overture_id, status)
    VALUES ('00000000-0000-4000-8000-0000000030a1', 'Bukka Hut Lekki', 'bukka',
            extensions.ST_SetSRID(extensions.ST_MakePoint(3.4720, 6.4474), 4326), 'overture', 'ovt0000000001', 'live')$$,
  'an imported place is created'
);
SELECT ok(
  (SELECT public_id ~ '^[2-9A-HJ-NP-Za-km-z]{12}$' FROM app.places WHERE id = '00000000-0000-4000-8000-0000000030a1'),
  'it gets a 12-character public ID for share links'
);
SELECT lives_ok(
  $$INSERT INTO app.places (id, name, category_id, geom, source, added_by)
    VALUES ('00000000-0000-4000-8000-0000000030a2', 'Mama Put by the junction', 'street_food',
            extensions.ST_SetSRID(extensions.ST_MakePoint(3.4800, 6.4500), 4326), 'member', '00000000-0000-4000-8000-000000003001')$$,
  'a member-added place is created'
);
SELECT is(
  (SELECT status FROM app.places WHERE id = '00000000-0000-4000-8000-0000000030a2'),
  'pending',
  'a new place starts pending (private to the adder and friends until checked)'
);

SELECT throws_ok(
  $$INSERT INTO app.places (name, category_id, geom, source) VALUES ('No pin', 'bar', NULL, 'team')$$,
  '23514', NULL, 'a live or pending place needs a pin'
);
SELECT throws_ok(
  $$INSERT INTO app.places (name, category_id, geom, source) VALUES (E'Bar ‮evil', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4, 6.4), 4326), 'team')$$,
  '23514', NULL, 'a place name with a direction override is refused'
);
SELECT throws_ok(
  $$INSERT INTO app.places (name, category_id, geom, source) VALUES ('Nowhere', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(200, 6.4), 4326), 'team')$$,
  '23514', NULL, 'a pin off the earth is refused'
);
SELECT throws_ok(
  $$INSERT INTO app.places (name, category_id, geom, source) VALUES ('Odd', 'nightlife', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4, 6.4), 4326), 'team')$$,
  '23503', NULL, 'an unknown category is refused'
);
SELECT throws_ok(
  $$INSERT INTO app.places (name, category_id, geom, source) VALUES ('Imported without ID', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4, 6.4), 4326), 'overture')$$,
  '23514', NULL, 'an Overture place needs its Overture ID'
);
SELECT throws_ok(
  $$INSERT INTO app.places (name, category_id, geom, source, overture_id) VALUES ('Second copy', 'bukka', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4, 6.4), 4326), 'overture', 'ovt0000000001')$$,
  '23505', NULL, 'an Overture place is imported once'
);

-- Merge, close and reject.
SELECT throws_ok(
  $$UPDATE app.places SET status = 'merged' WHERE id = '00000000-0000-4000-8000-0000000030a2'$$,
  '23514', NULL, 'a merged place must say which place replaced it'
);
SELECT lives_ok(
  $$UPDATE app.places SET status = 'merged', merged_into = '00000000-0000-4000-8000-0000000030a1' WHERE id = '00000000-0000-4000-8000-0000000030a2'$$,
  'a duplicate merges into the surviving place'
);
SELECT throws_ok(
  $$UPDATE app.places SET status = 'merged', merged_into = id WHERE id = '00000000-0000-4000-8000-0000000030a1'$$,
  '23514', NULL, 'a place can''t merge into itself'
);
SELECT lives_ok(
  $$UPDATE app.places SET status = 'rejected', merged_into = NULL, name = NULL, geom = NULL, added_by = NULL WHERE id = '00000000-0000-4000-8000-0000000030a2'$$,
  'a rejected place can have its name, pin and adder erased, keeping its ID'
);

-- Areas and search terms.
SELECT lives_ok(
  $$INSERT INTO app.areas (name, synonyms, polygon) VALUES ('Lekki Phase 1', ARRAY['lekki phase one', 'phase 1'],
    extensions.ST_Multi(extensions.ST_MakeEnvelope(3.46, 6.43, 3.49, 6.46, 4326)))$$,
  'an area is created with other names and a boundary'
);
SELECT lives_ok($$INSERT INTO app.search_terms VALUES ('suya', 'category', 'suya_spot')$$, 'a search term maps to a filter');
SELECT throws_ok($$INSERT INTO app.search_terms VALUES ('Suya ', 'category', 'suya_spot')$$, '23514', NULL, 'search terms are stored trimmed and in lower case');

-- Indexes and access.
SELECT ok(
  EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname = 'app' AND indexname = 'places_name_trgm_idx')
    AND EXISTS (SELECT 1 FROM pg_indexes WHERE schemaname = 'app' AND indexname = 'places_geom_idx'),
  'places have trigram name and spatial pin indexes'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM unnest(ARRAY['app.categories', 'app.areas', 'app.places', 'app.search_terms']) AS t(name)
    CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_table_privilege(r.role_name, t.name, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
  ),
  'API roles have no rights on the place tables'
);

SELECT * FROM finish();
ROLLBACK;
