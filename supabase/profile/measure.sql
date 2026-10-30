-- DB-70: times the reads and the publish step on the launch-scale data from launch_scale.sql
-- (system architecture §17, EC-77; NFR-PERF-02, NFR-PERF-07). Each read runs 7 times through the
-- real API functions, as the viewer it names; the table shows the first (cold) run, the median and
-- the slowest, in milliseconds, measured inside the database (no network). Run with
-- psql -v ON_ERROR_STOP=1 after launch_scale.sql. Publishing runs last, because it changes data.
\pset footer off

-- The measurements, not the limits, are under test.
UPDATE app.rate_limits SET max_count = 1000000;

CREATE TEMP TABLE timings (n serial, label text, runs int, first_ms numeric, median_ms numeric, max_ms numeric);

CREATE FUNCTION pg_temp.time_it(p_label text, p_sql text, p_runs int DEFAULT 7) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
  v_start timestamptz;
  v_ms numeric[] := '{}';
BEGIN
  FOR i IN 1..p_runs LOOP
    v_start := clock_timestamp();
    EXECUTE p_sql;
    v_ms := v_ms || round((extract(epoch FROM clock_timestamp() - v_start) * 1000)::numeric, 1);
  END LOOP;
  INSERT INTO timings (label, runs, first_ms, median_ms, max_ms)
  SELECT p_label, p_runs, v_ms[1],
         (SELECT round(percentile_cont(0.5) WITHIN GROUP (ORDER BY x)::numeric, 1) FROM unnest(v_ms) AS x),
         (SELECT max(x) FROM unnest(v_ms) AS x);
END;
$$;

CREATE FUNCTION pg_temp.as_member(p_n int) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.headers', '', false),
         set_config('request.jwt.claims', json_build_object(
           'sub', ('00000000-0000-4000-a000-' || lpad(to_hex(p_n), 12, '0'))::uuid,
           'session_id', ('00000000-0000-4000-e000-' || lpad(to_hex(p_n), 12, '0'))::uuid,
           'role', 'authenticated'
         )::text, false);
$$;
CREATE TEMP TABLE edge_key AS SELECT secret FROM private.edge_keys() ORDER BY tag DESC LIMIT 1;
CREATE FUNCTION pg_temp.as_guest() RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', '{"role": "anon"}', false),
         set_config('request.headers', jsonb_build_object('x-now-edge-key', (SELECT secret FROM edge_key))::text, false);
$$;

-- The web-map tile holding a point at a zoom.
CREATE FUNCTION pg_temp.tile(p_z int, p_lng double precision, p_lat double precision) RETURNS text LANGUAGE sql AS $$
  SELECT format('%s, %s, %s', p_z,
    floor((p_lng + 180) / 360 * (1 << p_z))::int,
    floor((1 - ln(tan(radians(p_lat)) + 1 / cos(radians(p_lat))) / pi()) / 2 * (1 << p_z))::int);
$$;

CREATE TEMP TABLE follow_counts AS
SELECT n, (SELECT count(*) FROM app.follows WHERE follower_id = ('00000000-0000-4000-a000-' || lpad(to_hex(n), 12, '0'))::uuid) AS follows
FROM unnest(ARRAY[1, 4000]) AS n;

CREATE TEMP TABLE busiest AS
SELECT '00000000-0000-4000-b000-000000000001'::uuid AS id,
       (SELECT public_id FROM app.places WHERE id = '00000000-0000-4000-b000-000000000001') AS public_id;

-- Place reads at the busiest place (DB-38; EC-77: the member preview was the slow one).
SELECT pg_temp.as_guest();
SELECT pg_temp.time_it('preview, busiest place, guest', format('SELECT api.get_place_preview(%L)', (SELECT id FROM busiest)));
SELECT pg_temp.time_it('place page, busiest place, guest', format('SELECT api.get_place(%L)', (SELECT public_id FROM busiest)));
SELECT pg_temp.time_it('place posts page 1, busiest, guest', format('SELECT api.get_place_posts(%L, NULL, NULL)', (SELECT id FROM busiest)));
SELECT pg_temp.as_member(4000);
SELECT pg_temp.time_it('preview, busiest place, typical member (' || (SELECT follows FROM follow_counts WHERE n = 4000) || ' follows)', format('SELECT api.get_place_preview(%L)', (SELECT id FROM busiest)));
SELECT pg_temp.time_it('place page, busiest place, typical member (' || (SELECT follows FROM follow_counts WHERE n = 4000) || ' follows)', format('SELECT api.get_place(%L)', (SELECT public_id FROM busiest)));
SELECT pg_temp.as_member(1);
SELECT pg_temp.time_it('preview, busiest place, heaviest follower (' || (SELECT follows FROM follow_counts WHERE n = 1) || ' follows)', format('SELECT api.get_place_preview(%L)', (SELECT id FROM busiest)));
SELECT pg_temp.time_it('place page, busiest place, heaviest follower (' || (SELECT follows FROM follow_counts WHERE n = 1) || ' follows)', format('SELECT api.get_place(%L)', (SELECT public_id FROM busiest)));
SELECT pg_temp.time_it('place posts page 1 newest, heaviest follower (' || (SELECT follows FROM follow_counts WHERE n = 1) || ' follows)', format('SELECT api.get_place_posts(%L, %L, NULL)', (SELECT id FROM busiest), 'newest'));
SELECT pg_temp.time_it('place posts page 1 liked, heaviest follower (' || (SELECT follows FROM follow_counts WHERE n = 1) || ' follows)', format('SELECT api.get_place_posts(%L, %L, NULL)', (SELECT id FROM busiest), 'liked'));
SELECT pg_temp.time_it('place posts page 2 newest, heaviest follower (' || (SELECT follows FROM follow_counts WHERE n = 1) || ' follows)', format('SELECT api.get_place_posts(%L, %L, %L)',
  (SELECT id FROM busiest), 'newest', api.get_place_posts((SELECT id FROM busiest), 'newest', NULL) ->> 'next'));

-- Feeds (DB-41, DB-45; NFR-PERF-07: the server part within about 100 ms).
SELECT pg_temp.time_it('Following feed page 1, heaviest follower (' || (SELECT follows FROM follow_counts WHERE n = 1) || ' follows)', 'SELECT api.get_following_feed(NULL)');
SELECT pg_temp.time_it('Following feed page 2, heaviest follower (' || (SELECT follows FROM follow_counts WHERE n = 1) || ' follows)',
  format('SELECT api.get_following_feed(%L)', api.get_following_feed(NULL) ->> 'next'));
SELECT pg_temp.as_member(4000);
SELECT pg_temp.time_it('Following feed page 1, typical member (' || (SELECT follows FROM follow_counts WHERE n = 4000) || ' follows)', 'SELECT api.get_following_feed(NULL)');
SELECT pg_temp.time_it('Near you page 1, Lekki, typical member (' || (SELECT follows FROM follow_counts WHERE n = 4000) || ' follows)', 'SELECT api.get_near_feed(6.44, 3.47, NULL)');
SELECT pg_temp.time_it('weekend strip, Lekki, typical member (' || (SELECT follows FROM follow_counts WHERE n = 4000) || ' follows)', 'SELECT api.get_weekend_strip(6.44, 3.47)');

-- Pins (DB-55).
SELECT pg_temp.as_guest();
SELECT pg_temp.time_it('pins tile zoom 13, Lekki, guest', format('SELECT api.get_pins_tile(%s, NULL)', pg_temp.tile(13, 3.47, 6.44)));
SELECT pg_temp.time_it('pins tile zoom 11, most of Lagos, guest', format('SELECT api.get_pins_tile(%s, NULL)', pg_temp.tile(11, 3.40, 6.50)));
SELECT pg_temp.as_member(1);
SELECT pg_temp.time_it('follow pins, 1-degree box, heaviest follower (' || (SELECT follows FROM follow_counts WHERE n = 1) || ' follows)', 'SELECT api.get_follow_pins(3.0, 6.0, 4.0, 7.0, NULL)');

-- Publishing (DB-34): 500 due public posts by well-followed accounts, through the publish step
-- (100 a call) with inbox fan-out, timed once. Changes data, so it runs last.
SELECT set_config('request.jwt.claims', '', false), set_config('request.headers', '', false);
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, publish_at)
SELECT gen_random_uuid(), gen_random_uuid(), ('00000000-0000-4000-a000-' || lpad(to_hex(1 + n % 50), 12, '0'))::uuid,
       ('00000000-0000-4000-b000-' || lpad(to_hex(1 + n), 12, '0'))::uuid, 'public', now() - interval '1 minute'
FROM generate_series(1, 500) AS n;
SELECT pg_temp.time_it('publish 500 due posts with inbox fan-out (5 calls of 100)',
  'SELECT private.publish_due_posts() FROM generate_series(1, 5)', 1);
SELECT (SELECT count(*) FROM app.posts WHERE status = 'scheduled') AS still_scheduled;

SELECT label, runs, first_ms, median_ms, max_ms FROM timings ORDER BY n;
