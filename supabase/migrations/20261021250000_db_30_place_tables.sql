-- DB-30: place tables (system architecture §4.2, §4.14; decision 0011; FR-PLC-01, FR-PLC-07).
-- categories, areas, places and search_terms, each closed to the API roles: the app reaches them
-- only through api functions (place reads DB-38, add_place DB-48). Drafted by Junior for Tolu,
-- 2026-10-21.
BEGIN;

-- NOW's place types, each under one of the home chips (free or cheap is a price filter, not a
-- type). Starter list proposed by Junior; DB-47 maps Overture's categories onto these and the
-- team can add more.
CREATE TABLE app.categories (
  id text PRIMARY KEY CHECK (id ~ '^[a-z][a-z0-9_]{1,40}$'),
  name text NOT NULL CHECK (pg_catalog.length(name) BETWEEN 2 AND 60),
  chip text NOT NULL CHECK (chip IN ('eat', 'drinks', 'cafes', 'go_out', 'outdoors')),
  sort_order integer NOT NULL DEFAULT 100
);

INSERT INTO app.categories (id, name, chip, sort_order) VALUES
  ('restaurant', 'Restaurant', 'eat', 10),
  ('bukka', 'Bukka', 'eat', 20),
  ('fast_food', 'Fast food', 'eat', 30),
  ('street_food', 'Street food', 'eat', 40),
  ('suya_spot', 'Suya spot', 'eat', 50),
  ('bakery', 'Bakery', 'eat', 60),
  ('dessert', 'Desserts and ice cream', 'eat', 70),
  ('bar', 'Bar', 'drinks', 10),
  ('lounge', 'Lounge', 'drinks', 20),
  ('rooftop', 'Rooftop', 'drinks', 30),
  ('cafe', 'Café', 'cafes', 10),
  ('club', 'Club', 'go_out', 10),
  ('live_music', 'Live music', 'go_out', 20),
  ('event_venue', 'Event venue', 'go_out', 30),
  ('cinema', 'Cinema', 'go_out', 40),
  ('games', 'Games and arcade', 'go_out', 50),
  ('art_gallery', 'Art and galleries', 'go_out', 60),
  ('beach', 'Beach', 'outdoors', 10),
  ('park', 'Park and garden', 'outdoors', 20),
  ('market', 'Market', 'outdoors', 30);

-- Areas of Lagos (Lekki Phase 1, VI, Yaba...), with other names people use and a boundary.
-- Filled by a later data task; until then a place's area is optional.
CREATE TABLE app.areas (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  name text NOT NULL UNIQUE CHECK (pg_catalog.length(name) BETWEEN 2 AND 60),
  synonyms text[] NOT NULL DEFAULT '{}' CHECK (
    pg_catalog.cardinality(synonyms) <= 20 AND pg_catalog.array_position(synonyms, NULL) IS NULL
  ),
  polygon extensions.geometry(MultiPolygon, 4326) NOT NULL
);
CREATE INDEX areas_polygon_idx ON app.areas USING gist (polygon);

-- A short random ID for share links (/p/{public_id}), separate from the internal ID so links
-- reveal nothing about how the database works. 12 characters, no look-alikes.
CREATE FUNCTION private.new_public_id()
RETURNS text
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_alphabet constant text := '23456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
  v_id text := '';
  v_bytes bytea;
  v_byte integer;
  v_index integer;
BEGIN
  WHILE pg_catalog.length(v_id) < 12 LOOP
    v_bytes := extensions.gen_random_bytes(24);
    FOR v_index IN 0 .. 23 LOOP
      v_byte := pg_catalog.get_byte(v_bytes, v_index);
      -- 228 is the largest multiple of 57 below 256, so every character is equally likely.
      IF v_byte < 228 AND pg_catalog.length(v_id) < 12 THEN
        v_id := v_id || pg_catalog.substr(v_alphabet, (v_byte % 57) + 1, 1);
      END IF;
    END LOOP;
  END LOOP;
  RETURN v_id;
END;
$function$;

-- Places. added_by is never returned by the API. A rejected place keeps its ID, but its name,
-- pin and added_by are erased within 30 days (D0011 point 10), so they may be empty only then.
-- A closed place keeps its posts and is never a pin (§4.14). A merged place points to the place
-- that replaced it, so old links still resolve (EC-37).
CREATE TABLE app.places (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  public_id text NOT NULL UNIQUE DEFAULT private.new_public_id() CHECK (public_id ~ '^[A-Za-z0-9]{12}$'),
  name text CHECK (
    name IS NULL OR (pg_catalog.length(name) BETWEEN 1 AND 120 AND private.is_clean_text(name, false))
  ),
  category_id text NOT NULL REFERENCES app.categories (id),
  geom extensions.geometry(Point, 4326),
  area_id uuid REFERENCES app.areas (id) ON DELETE SET NULL,
  source text NOT NULL CHECK (source IN ('overture', 'member', 'team')),
  overture_id text UNIQUE CHECK (overture_id IS NULL OR pg_catalog.length(overture_id) BETWEEN 8 AND 64),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('live', 'pending', 'closed', 'merged', 'rejected')),
  merged_into uuid REFERENCES app.places (id),
  added_by uuid REFERENCES app.members (id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT places_name_and_pin CHECK (status = 'rejected' OR (name IS NOT NULL AND geom IS NOT NULL)),
  CONSTRAINT places_merge_target CHECK ((status = 'merged') = (merged_into IS NOT NULL) AND merged_into IS DISTINCT FROM id),
  CONSTRAINT places_overture_source CHECK ((source = 'overture') = (overture_id IS NOT NULL)),
  CONSTRAINT places_pin_on_earth CHECK (
    geom IS NULL OR (
      extensions.ST_X(geom) BETWEEN -180 AND 180 AND extensions.ST_Y(geom) BETWEEN -90 AND 90
    )
  )
);
CREATE INDEX places_geom_idx ON app.places USING gist (geom);
CREATE INDEX places_name_trgm_idx ON app.places USING gin (pg_catalog.lower(name) extensions.gin_trgm_ops);
CREATE INDEX places_status_idx ON app.places (status);
CREATE INDEX places_area_idx ON app.places (area_id);
CREATE INDEX places_added_by_idx ON app.places (added_by) WHERE added_by IS NOT NULL;

-- Words people search with that aren't place names ("suya", "small chops", "owambe", "Lekki
-- Phase One"), each mapped to a filter. Shared by keyword search and the AI filter menu.
CREATE TABLE app.search_terms (
  term text PRIMARY KEY CHECK (term = pg_catalog.lower(pg_catalog.btrim(term)) AND pg_catalog.length(term) BETWEEN 2 AND 60),
  kind text NOT NULL CHECK (kind IN ('category', 'chip', 'area', 'tag', 'price')),
  value text NOT NULL CHECK (pg_catalog.length(value) BETWEEN 1 AND 60)
);

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['categories', 'areas', 'places', 'search_terms'] LOOP
    EXECUTE pg_catalog.format('ALTER TABLE app.%I ENABLE ROW LEVEL SECURITY', v_table);
    EXECUTE pg_catalog.format(
      'CREATE POLICY %I ON app.%I FOR ALL TO anon, authenticated, service_role USING (false) WITH CHECK (false)',
      v_table || '_no_direct_api_access',
      v_table
    );
    EXECUTE pg_catalog.format(
      'REVOKE ALL ON TABLE app.%I FROM PUBLIC, anon, authenticated, service_role',
      v_table
    );
  END LOOP;
END;
$do$;

REVOKE ALL ON FUNCTION private.new_public_id() FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
