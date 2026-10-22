-- DB-47: Overture import for all of Lagos (system architecture §4.14; decision 0011; FR-PLC-01,
-- FR-PLC-18, NFR-LEG-01). scripts/overture_places.py extracts the places and copies them into
-- app.overture_staging; private.apply_overture_import then adds, updates and links them in one
-- transaction. Only a founder's direct connection runs it: no API role can reach these tables
-- or functions. Design accepted by Tolu, 2026-10-22.
BEGIN;

-- Fields the team corrected by hand ("name", "category", "pin"). An import never overwrites them
-- (FR-PLC-18). Set by the team's place tools (DB-67, DB-68).
ALTER TABLE app.places
  ADD COLUMN corrected_fields text[] NOT NULL DEFAULT '{}'
  CHECK (corrected_fields <@ ARRAY['name', 'category', 'pin']::text[]);

-- Overture's categories mapped onto NOW's. A category not listed here (and not ending in
-- _restaurant) is out of scope and never imported. The team can add rows without a code change.
CREATE TABLE app.overture_category_map (
  overture_category text PRIMARY KEY CHECK (overture_category ~ '^[a-z][a-z0-9_]{1,80}$'),
  category_id text NOT NULL REFERENCES app.categories (id)
);

INSERT INTO app.overture_category_map (overture_category, category_id) VALUES
  ('restaurant', 'restaurant'),
  ('steakhouse', 'restaurant'),
  ('diner', 'restaurant'),
  ('fast_food_restaurant', 'fast_food'),
  ('burger_restaurant', 'fast_food'),
  ('pizza_restaurant', 'fast_food'),
  ('chicken_restaurant', 'fast_food'),
  ('chicken_wings_restaurant', 'fast_food'),
  ('sandwich_shop', 'fast_food'),
  ('food_stand', 'street_food'),
  ('food_truck', 'street_food'),
  ('street_vendor', 'street_food'),
  ('bakery', 'bakery'),
  ('cake_shop', 'bakery'),
  ('patisserie', 'bakery'),
  ('donut_shop', 'bakery'),
  ('ice_cream_shop', 'dessert'),
  ('dessert_shop', 'dessert'),
  ('frozen_yogurt_shop', 'dessert'),
  ('bar', 'bar'),
  ('pub', 'bar'),
  ('sports_bar', 'bar'),
  ('cocktail_bar', 'bar'),
  ('wine_bar', 'bar'),
  ('beer_bar', 'bar'),
  ('beer_garden', 'bar'),
  ('gastropub', 'bar'),
  ('brewery', 'bar'),
  ('lounge', 'lounge'),
  ('hookah_bar', 'lounge'),
  ('cafe', 'cafe'),
  ('coffee_shop', 'cafe'),
  ('tea_room', 'cafe'),
  ('smoothie_juice_bar', 'cafe'),
  ('bubble_tea_shop', 'cafe'),
  ('dance_club', 'club'),
  ('night_club', 'club'),
  ('music_venue', 'live_music'),
  ('jazz_and_blues', 'live_music'),
  ('comedy_club', 'event_venue'),
  ('theatre_venue', 'event_venue'),
  ('performing_arts_theater', 'event_venue'),
  ('performing_arts_venue', 'event_venue'),
  ('venue_and_event_space', 'event_venue'),
  ('movie_theater', 'cinema'),
  ('cinema', 'cinema'),
  ('arcade', 'games'),
  ('bowling_alley', 'games'),
  ('karaoke', 'games'),
  ('amusement_park', 'games'),
  ('casino', 'games'),
  ('art_gallery', 'art_gallery'),
  ('museum', 'art_gallery'),
  ('art_museum', 'art_gallery'),
  ('cultural_center', 'art_gallery'),
  ('beach', 'beach'),
  ('beach_resort', 'beach'),
  ('park', 'park'),
  ('garden', 'park'),
  ('botanical_garden', 'park'),
  ('nature_reserve', 'park'),
  ('farmers_market', 'market'),
  ('flea_market', 'market'),
  ('public_market', 'market');

-- NOW's category for an Overture category, or null when it is out of scope. Every other kind of
-- restaurant (african_restaurant, chinese_restaurant...) is a restaurant.
CREATE FUNCTION private.overture_category(p_overture_category text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT coalesce(
    (SELECT map.category_id FROM app.overture_category_map AS map
     WHERE map.overture_category = p_overture_category),
    CASE WHEN p_overture_category LIKE '%\_restaurant' THEN 'restaurant' END
  );
$function$;

-- The source datasets whose licence the team has checked (data/NOTICE.md, NFR-LEG-01), in lower
-- case. A place with any other source (OpenStreetMap's ODbL above all) is never imported. Checked
-- for release 2026-09-23.1; the team adds a row only after checking a new source's licence.
CREATE TABLE app.overture_licensed_sources (
  source text PRIMARY KEY CHECK (source ~ '^[a-z0-9 ._-]{1,40}$'),
  licence text NOT NULL CHECK (licence IN ('CDLA-Permissive-2.0', 'Apache-2.0'))
);

INSERT INTO app.overture_licensed_sources (source, licence) VALUES
  ('overture', 'CDLA-Permissive-2.0'),
  ('meta', 'CDLA-Permissive-2.0'),
  ('microsoft', 'CDLA-Permissive-2.0'),
  ('alltheplaces', 'CDLA-Permissive-2.0'),
  ('dac', 'CDLA-Permissive-2.0'),
  ('pinmeto', 'CDLA-Permissive-2.0'),
  ('foursquare', 'Apache-2.0');

-- One run's places, copied in by the script and emptied by the import. operating_status is
-- Overture's (open, temporarily_closed, permanently_closed, or empty). sources are Overture's
-- source datasets (meta, Foursquare...), kept for attribution and the licence check.
CREATE TABLE app.overture_staging (
  overture_id text PRIMARY KEY CHECK (pg_catalog.length(overture_id) BETWEEN 8 AND 64),
  name text NOT NULL,
  overture_category text NOT NULL CHECK (overture_category ~ '^[a-z][a-z0-9_]{1,80}$'),
  confidence real NOT NULL CHECK (confidence BETWEEN 0 AND 1),
  operating_status text CHECK (operating_status IN ('open', 'temporarily_closed', 'permanently_closed')),
  -- Dataset names only (meta, Foursquare...), since they are shown for attribution.
  sources text[] NOT NULL DEFAULT '{}' CHECK (
    pg_catalog.cardinality(sources) <= 10 AND (
      sources = '{}'
      OR pg_catalog.array_to_string(sources, '|', '') ~ '^[A-Za-z0-9 ._-]{1,40}(\|[A-Za-z0-9 ._-]{1,40})*$'
    )
  ),
  lon double precision NOT NULL CHECK (lon BETWEEN -180 AND 180),
  lat double precision NOT NULL CHECK (lat BETWEEN -90 AND 90)
);

-- What NOW decided for each Overture place it has seen, so a re-run never duplicates (FR-PLC-18):
--   imported    NOW made the place from this record, and later runs keep its details up to date
--   auto_match  the import matched it to a place NOW already had
--   team_match  the team matched it to a place NOW already had
--   ignored     the team decided it should never be imported
-- A merge (DB-48) points the links of the merged place at the place that replaced it, as
-- team_match. Only the place made from an Overture record ever takes that record's details.
CREATE TABLE app.overture_links (
  overture_id text PRIMARY KEY CHECK (pg_catalog.length(overture_id) BETWEEN 8 AND 64),
  place_id uuid REFERENCES app.places (id),
  how text NOT NULL CHECK (how IN ('imported', 'auto_match', 'team_match', 'ignored')),
  sources text[] NOT NULL DEFAULT '{}',
  release text NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT overture_links_place CHECK ((how = 'ignored') = (place_id IS NULL))
);
CREATE INDEX overture_links_place_idx ON app.overture_links (place_id) WHERE place_id IS NOT NULL;

-- Matches the import won't make on its own, held for the team (FR-PLC-18). The contract has the
-- import call Isaac's private.queue_review (DB-60, M2); until that exists the items wait here,
-- and DB-60 passes the open ones to the moderation queue. Reasons:
--   near_pending_place   a member's pending place with a similar name is within 50 m
--   several_candidates   more than one place with a similar name is within 50 m
--   weak_name_match      one place within 50 m, but the names are only somewhat alike
--   different_category   one place within 50 m with a similar name, under another chip
--   closed_in_overture   Overture says a live place has closed; the team decides
CREATE TABLE app.place_import_reviews (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  overture_id text NOT NULL CHECK (pg_catalog.length(overture_id) BETWEEN 8 AND 64),
  reason text NOT NULL CHECK (reason IN (
    'near_pending_place', 'several_candidates', 'weak_name_match', 'different_category', 'closed_in_overture'
  )),
  candidate_place_ids uuid[] NOT NULL DEFAULT '{}',
  name text NOT NULL,
  overture_category text NOT NULL,
  category_id text REFERENCES app.categories (id),
  geom extensions.geometry(Point, 4326) NOT NULL,
  sources text[] NOT NULL DEFAULT '{}',
  release text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  resolution text CHECK (resolution IN ('same_place', 'new_place', 'ignore', 'close', 'keep_open')),
  resolved_at timestamptz,
  CONSTRAINT place_import_reviews_resolved CHECK ((resolution IS NULL) = (resolved_at IS NULL))
);
CREATE UNIQUE INDEX place_import_reviews_one_open_idx
  ON app.place_import_reviews (overture_id) WHERE resolved_at IS NULL;

-- Applies the staged places (§4.14 step 3). Places are taken highest confidence first, so a
-- duplicate inside one release matches the place its better copy just made. For each place:
-- 1. Out of scope (below p_min_confidence, outside the Lagos State box, a source whose licence
--    the team hasn't checked, a category NOW doesn't show, a name that fails the clean-text
--    check): skipped. The box and licence checks don't trust the script's extract.
-- 2. A known Overture ID: only a live place changes, so a closed, rejected or merged place is
--    never reopened. A place NOW made from Overture takes the new name, category and pin, except
--    the fields the team corrected. A place matched to a member's or the team's place keeps its
--    own details. If Overture says the place closed, the team is asked instead.
-- 3. An Overture ID with an open review: left for the team.
-- 4. New to NOW: closed in Overture is skipped. Otherwise the places within 50 m whose names are
--    alike (trigram similarity 0.3 or more) decide: none, a new live place; one, alike (0.5 or
--    more) and under the same chip, linked to it; anything else, a review for the team. A
--    member's pending place is never changed by an import (§4.14, pass 1).
-- Runs in bulk mode for this transaction only (§4.8). Returns the counts.
CREATE FUNCTION private.apply_overture_import(p_release text, p_min_confidence real DEFAULT 0.7)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_row app.overture_staging%ROWTYPE;
  v_link app.overture_links%ROWTYPE;
  v_place app.places%ROWTYPE;
  v_category text;
  v_geom extensions.geometry;
  v_count integer;
  v_pending boolean;
  v_best uuid;
  v_best_similarity real;
  v_best_chip text;
  v_candidates uuid[];
  v_new_place uuid;
  v_counts jsonb := '{}';
  v_key text;
BEGIN
  IF p_release IS NULL OR p_release !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}\.[0-9]+$' THEN
    RAISE EXCEPTION 'release must look like 2026-09-23.1' USING ERRCODE = '22023';
  END IF;
  IF p_min_confidence IS NULL OR p_min_confidence NOT BETWEEN 0 AND 1 THEN
    RAISE EXCEPTION 'p_min_confidence must be between 0 and 1' USING ERRCODE = '22023';
  END IF;

  PERFORM pg_catalog.set_config('now.bulk_mode', 'on', true);

  FOREACH v_key IN ARRAY ARRAY[
    'added', 'updated', 'unchanged', 'auto_matched', 'sent_to_review', 'waiting_for_review',
    'skipped_low_confidence', 'skipped_out_of_area', 'skipped_licence', 'skipped_out_of_scope', 'skipped_bad_name',
    'skipped_closed'
  ] LOOP
    v_counts := v_counts || pg_catalog.jsonb_build_object(v_key, 0);
  END LOOP;

  FOR v_row IN
    SELECT * FROM app.overture_staging ORDER BY confidence DESC, overture_id
  LOOP
    -- 1. In scope?
    IF v_row.confidence < p_min_confidence THEN
      v_key := 'skipped_low_confidence';
    ELSIF v_row.lon NOT BETWEEN 2.70 AND 4.35 OR v_row.lat NOT BETWEEN 6.36 AND 6.70 THEN
      -- The Lagos State box, as in the script.
      v_key := 'skipped_out_of_area';
    ELSIF pg_catalog.cardinality(v_row.sources) = 0 OR EXISTS (
      SELECT 1 FROM unnest(v_row.sources) AS staged(source)
      WHERE NOT EXISTS (
        SELECT 1 FROM app.overture_licensed_sources AS licensed
        WHERE licensed.source = pg_catalog.lower(staged.source)
      )
    ) THEN
      v_key := 'skipped_licence';
    ELSE
      v_category := private.overture_category(v_row.overture_category);
      IF v_category IS NULL THEN
        v_key := 'skipped_out_of_scope';
      ELSIF pg_catalog.length(v_row.name) NOT BETWEEN 1 AND 120 OR NOT private.is_clean_text(v_row.name, false) THEN
        v_key := 'skipped_bad_name';
      ELSE
        v_key := NULL;
      END IF;
    END IF;
    IF v_key IS NOT NULL THEN
      v_counts := pg_catalog.jsonb_set(v_counts, ARRAY[v_key], pg_catalog.to_jsonb((v_counts ->> v_key)::integer + 1));
      CONTINUE;
    END IF;

    v_geom := extensions.ST_SetSRID(extensions.ST_MakePoint(v_row.lon, v_row.lat), 4326);

    -- 2. An Overture ID NOW has seen before.
    -- NO KEY UPDATE, so members' posts, saves and ratings that point at these places (foreign
    -- keys take KEY SHARE) don't wait for the import to end.
    SELECT * INTO v_link FROM app.overture_links WHERE overture_id = v_row.overture_id FOR NO KEY UPDATE;
    IF FOUND THEN
      UPDATE app.overture_links
      SET sources = v_row.sources, release = p_release, updated_at = pg_catalog.now()
      WHERE overture_id = v_row.overture_id;

      v_key := 'unchanged';
      SELECT * INTO v_place FROM app.places WHERE id = v_link.place_id FOR NO KEY UPDATE;
      IF v_link.place_id IS NOT NULL AND v_place.status = 'live' THEN
        IF v_row.operating_status = 'permanently_closed' THEN
          -- Asked once: an open review, or the team's earlier "keep open", stands.
          IF NOT EXISTS (
            SELECT 1 FROM app.place_import_reviews AS review
            WHERE review.overture_id = v_row.overture_id
              AND review.reason = 'closed_in_overture'
              AND (review.resolved_at IS NULL OR review.resolution = 'keep_open')
          ) AND NOT EXISTS (
            SELECT 1 FROM app.place_import_reviews AS review
            WHERE review.overture_id = v_row.overture_id AND review.resolved_at IS NULL
          ) THEN
            INSERT INTO app.place_import_reviews
              (overture_id, reason, candidate_place_ids, name, overture_category, category_id, geom, sources, release)
            VALUES
              (v_row.overture_id, 'closed_in_overture', ARRAY[v_place.id], v_row.name, v_row.overture_category,
               v_category, v_geom, v_row.sources, p_release);
            v_key := 'sent_to_review';
          END IF;
        ELSIF v_link.how = 'imported' THEN
          UPDATE app.places AS place
          SET name = CASE WHEN 'name' = ANY (place.corrected_fields) THEN place.name ELSE v_row.name END,
              category_id = CASE WHEN 'category' = ANY (place.corrected_fields) THEN place.category_id ELSE v_category END,
              geom = CASE WHEN 'pin' = ANY (place.corrected_fields) THEN place.geom ELSE v_geom END,
              updated_at = pg_catalog.now()
          WHERE place.id = v_place.id
            -- Only the place made from this record: a link a merge moved onto a member's or the
            -- team's place never rewrites it.
            AND place.source = 'overture'
            AND place.overture_id = v_row.overture_id
            AND (
              (NOT 'name' = ANY (place.corrected_fields) AND place.name IS DISTINCT FROM v_row.name)
              OR (NOT 'category' = ANY (place.corrected_fields) AND place.category_id IS DISTINCT FROM v_category)
              OR (NOT 'pin' = ANY (place.corrected_fields) AND NOT extensions.ST_Equals(place.geom, v_geom))
            );
          GET DIAGNOSTICS v_count = ROW_COUNT;
          IF v_count > 0 THEN
            v_key := 'updated';
          END IF;
        END IF;
      END IF;
      v_counts := pg_catalog.jsonb_set(v_counts, ARRAY[v_key], pg_catalog.to_jsonb((v_counts ->> v_key)::integer + 1));
      CONTINUE;
    END IF;

    -- 3. Waiting for the team.
    IF EXISTS (
      SELECT 1 FROM app.place_import_reviews AS review
      WHERE review.overture_id = v_row.overture_id AND review.resolved_at IS NULL
    ) THEN
      v_counts := pg_catalog.jsonb_set(v_counts, '{waiting_for_review}', pg_catalog.to_jsonb((v_counts ->> 'waiting_for_review')::integer + 1));
      CONTINUE;
    END IF;

    -- 4. New to NOW.
    IF v_row.operating_status = 'permanently_closed' THEN
      v_counts := pg_catalog.jsonb_set(v_counts, '{skipped_closed}', pg_catalog.to_jsonb((v_counts ->> 'skipped_closed')::integer + 1));
      CONTINUE;
    END IF;

    SELECT pg_catalog.count(*)::integer,
           pg_catalog.bool_or(nearby.status = 'pending'),
           (pg_catalog.array_agg(nearby.id ORDER BY nearby.similarity DESC, nearby.id))[1],
           pg_catalog.max(nearby.similarity),
           (pg_catalog.array_agg(nearby.chip ORDER BY nearby.similarity DESC, nearby.id))[1],
           coalesce(pg_catalog.array_agg(nearby.id ORDER BY nearby.similarity DESC, nearby.id), '{}')
    INTO v_count, v_pending, v_best, v_best_similarity, v_best_chip, v_candidates
    FROM (
      SELECT place.id, place.status, category.chip,
             extensions.similarity(pg_catalog.lower(place.name), pg_catalog.lower(v_row.name)) AS similarity
      FROM app.places AS place
      JOIN app.categories AS category ON category.id = place.category_id
      WHERE place.status IN ('live', 'pending', 'closed')
        AND place.name IS NOT NULL
        AND place.geom OPERATOR(extensions.&&) extensions.ST_Expand(v_geom, 0.001)
        AND extensions.ST_DWithin(place.geom::extensions.geography, v_geom::extensions.geography, 50)
    ) AS nearby
    WHERE nearby.similarity >= 0.3;

    IF v_count = 0 THEN
      INSERT INTO app.places (name, category_id, geom, source, overture_id, status)
      VALUES (v_row.name, v_category, v_geom, 'overture', v_row.overture_id, 'live')
      RETURNING id INTO v_new_place;
      INSERT INTO app.overture_links (overture_id, place_id, how, sources, release)
      VALUES (v_row.overture_id, v_new_place, 'imported', v_row.sources, p_release);
      v_key := 'added';
    ELSIF NOT v_pending AND v_count = 1 AND v_best_similarity >= 0.5
          AND v_best_chip = (SELECT category.chip FROM app.categories AS category WHERE category.id = v_category) THEN
      INSERT INTO app.overture_links (overture_id, place_id, how, sources, release)
      VALUES (v_row.overture_id, v_best, 'auto_match', v_row.sources, p_release);
      v_key := 'auto_matched';
    ELSE
      INSERT INTO app.place_import_reviews
        (overture_id, reason, candidate_place_ids, name, overture_category, category_id, geom, sources, release)
      VALUES (
        v_row.overture_id,
        CASE
          WHEN v_pending THEN 'near_pending_place'
          WHEN v_count > 1 THEN 'several_candidates'
          WHEN v_best_similarity < 0.5 THEN 'weak_name_match'
          ELSE 'different_category'
        END,
        v_candidates, v_row.name, v_row.overture_category, v_category, v_geom, v_row.sources, p_release
      );
      v_key := 'sent_to_review';
    END IF;
    v_counts := pg_catalog.jsonb_set(v_counts, ARRAY[v_key], pg_catalog.to_jsonb((v_counts ->> v_key)::integer + 1));
  END LOOP;

  TRUNCATE app.overture_staging;
  RETURN v_counts;
END;
$function$;

-- The team's answer to an import review (FR-PLC-18), for the staff tools (DB-61, DB-68):
--   same_place  the Overture place is p_place, which NOW already has
--   new_place   it is a new place: NOW adds it, live
--   ignore      never import it
--   close       (closed_in_overture) the place has closed: it keeps its posts, never a pin
--   keep_open   (closed_in_overture) it is still open; the import won't ask again
-- Returns the place, or null for ignore. A review that is already answered, a place that isn't
-- one of the candidates or isn't live or closed, or (for close and keep_open) a place no longer
-- live gives "not found"; an answer that doesn't fit the reason gives "bad request". The staff
-- function that calls this (DB-61, DB-68) checks the staff member and writes the audit log with
-- who answered (FR-MOD-09).
CREATE FUNCTION private.resolve_place_import_review(p_review bigint, p_resolution text, p_place uuid DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_review app.place_import_reviews%ROWTYPE;
  v_place uuid;
BEGIN
  SELECT * INTO v_review FROM app.place_import_reviews
  WHERE id = p_review AND resolved_at IS NULL
  FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM private.not_found();
  END IF;

  IF p_resolution IS NULL
     OR p_resolution NOT IN ('same_place', 'new_place', 'ignore', 'close', 'keep_open')
     OR (v_review.reason = 'closed_in_overture') <> (p_resolution IN ('close', 'keep_open'))
     OR (p_resolution = 'same_place') <> (p_place IS NOT NULL) THEN
    PERFORM private.bad_request();
  END IF;

  IF p_resolution = 'same_place' THEN
    -- One of the review's candidates, live or closed. A member's pending place is approved (or
    -- rejected) first, so a link never points at a place that may yet be rejected.
    -- FOR SHARE: a merge or rejection running at the same time waits, so the link never points
    -- at a place that just stopped being live or closed.
    SELECT place.id INTO v_place FROM app.places AS place
    WHERE place.id = p_place
      AND place.id = ANY (v_review.candidate_place_ids)
      AND place.status IN ('live', 'closed')
    FOR SHARE;
    IF NOT FOUND THEN
      PERFORM private.not_found();
    END IF;
    INSERT INTO app.overture_links (overture_id, place_id, how, sources, release)
    VALUES (v_review.overture_id, v_place, 'team_match', v_review.sources, v_review.release);
  ELSIF p_resolution = 'new_place' THEN
    IF v_review.category_id IS NULL THEN
      PERFORM private.bad_request();
    END IF;
    INSERT INTO app.places (name, category_id, geom, source, overture_id, status)
    VALUES (v_review.name, v_review.category_id, v_review.geom, 'overture', v_review.overture_id, 'live')
    RETURNING id INTO v_place;
    INSERT INTO app.overture_links (overture_id, place_id, how, sources, release)
    VALUES (v_review.overture_id, v_place, 'imported', v_review.sources, v_review.release);
  ELSIF p_resolution = 'ignore' THEN
    INSERT INTO app.overture_links (overture_id, place_id, how, sources, release)
    VALUES (v_review.overture_id, NULL, 'ignored', v_review.sources, v_review.release);
  ELSE
    -- The place the record is linked to now (a merge may have moved it), still live.
    SELECT place.id INTO v_place
    FROM app.overture_links AS link
    JOIN app.places AS place ON place.id = link.place_id
    WHERE link.overture_id = v_review.overture_id AND place.status = 'live'
    FOR NO KEY UPDATE OF place;
    IF NOT FOUND THEN
      PERFORM private.not_found();
    END IF;
    IF p_resolution = 'close' THEN
      UPDATE app.places SET status = 'closed', updated_at = pg_catalog.now() WHERE id = v_place;
    END IF;
  END IF;

  UPDATE app.place_import_reviews
  SET resolution = p_resolution, resolved_at = pg_catalog.now()
  WHERE id = p_review;
  RETURN v_place;
END;
$function$;

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'overture_category_map', 'overture_licensed_sources', 'overture_staging', 'overture_links', 'place_import_reviews'
  ] LOOP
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

REVOKE ALL ON SEQUENCE app.place_import_reviews_id_seq FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.overture_category(text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.apply_overture_import(text, real) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.resolve_place_import_review(bigint, text, uuid) FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
