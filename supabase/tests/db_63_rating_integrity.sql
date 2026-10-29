-- DB-63 rating integrity (F-17): the weight (FR-POST-12), abuse signals as keyed hashes kept 90
-- days (NFR-PRIV-09), the burst check in flag and hold mode (FR-POST-13, 16, 17; never one signal
-- alone) and the founder-only, logged mode switch.
BEGIN;
SELECT plan(36);

CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT ('00000000-0000-4000-8000-0000000063' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.id(p_label text) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT md5('db63:' || p_label)::uuid
$$;
CREATE FUNCTION pg_temp.flagged(p_place text) RETURNS bigint LANGUAGE sql AS $$
  SELECT count(*) FROM app.rating_flags AS flag JOIN app.ratings AS rating ON rating.id = flag.rating_id
  WHERE rating.place_id = pg_temp.id(p_place)
$$;
CREATE FUNCTION pg_temp.rate(p_member int, p_place text, p_age interval DEFAULT interval '0') RETURNS void LANGUAGE sql AS $$
  INSERT INTO app.ratings (member_id, place_id, verdict, source, source_id, status, active_from, created_at)
  VALUES (pg_temp.m(p_member), pg_temp.id(p_place), 'worth_it', 'post', gen_random_uuid(), 'active', now() - p_age, now() - p_age);
$$;

-- Account ages (days): A 1-6 and D 31-36 young, spread a day apart so they didn't join close
-- together; everyone else old, 10 days apart. 50 invites B's 11-13.
INSERT INTO auth.users (id, aud, role)
SELECT pg_temp.m(n), 'authenticated', 'authenticated' FROM generate_series(1, 60) AS n;
INSERT INTO app.members (id, username, created_at)
SELECT pg_temp.m(n), 'db63_' || n,
       now() - CASE WHEN n BETWEEN 1 AND 6 OR n BETWEEN 31 AND 36 THEN (n % 10) * interval '1 day'
                    ELSE (30 + n * 10) * interval '1 day' END
FROM generate_series(1, 60) AS n;
INSERT INTO app.invites (code, inviter_id, created_at, expires_at, used_by, used_at)
SELECT 'db63invite' || n || 'xx', pg_temp.m(50), now() - interval '1 year', now() + interval '1 day', pg_temp.m(n), now() - interval '300 days'
FROM generate_series(11, 13) AS n;
INSERT INTO app.places (id, name, category_id, geom, source, status)
SELECT pg_temp.id(label), 'DB-63 ' || label, 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4, 6.4), 4326), 'team', 'live'
FROM unnest(ARRAY['a', 'b', 'c', 'd', 'e', 'p1', 'p2', 'p3', 'q']) AS label;

-- The stub is gone and the contract holds.
SELECT is(obj_description('private.signal_weight(uuid,uuid)'::regprocedure, 'pg_proc'), NULL,
  'signal_weight is no longer tagged as a stub');
SELECT is(private.signal_weight(gen_random_uuid(), pg_temp.id('a')), 0::numeric, 'no account, no weight');

-- Weights (FR-POST-12).
SELECT pg_temp.rate(51, 'p1', interval '2 days');
SELECT pg_temp.rate(51, 'p2', interval '2 days');
SELECT is(private.signal_weight(pg_temp.m(51), pg_temp.id('p1')), 0.5::numeric, 'an old account with 2 places rated counts half');
SELECT pg_temp.rate(51, 'p3', interval '2 days');
SELECT is(private.signal_weight(pg_temp.m(51), pg_temp.id('p1')), 1::numeric,
  'with a third place rated, its earlier ratings count in full');
SELECT pg_temp.rate(1, 'p1', interval '2 days');
SELECT pg_temp.rate(1, 'p2', interval '2 days');
SELECT pg_temp.rate(1, 'p3', interval '2 days');
SELECT is(private.signal_weight(pg_temp.m(1), pg_temp.id('p1')), 0.5::numeric, 'an account under 14 days counts half, however many places');
UPDATE app.ratings SET status = 'held' WHERE member_id = pg_temp.m(51) AND place_id = pg_temp.id('p3');
SELECT is(private.signal_weight(pg_temp.m(51), pg_temp.id('p3')), 0::numeric, 'a held rating counts nothing');
SELECT is(private.signal_weight(pg_temp.m(51), pg_temp.id('p1')), 0.5::numeric,
  'a held rating doesn''t help the account qualify');

-- Signals: recorded in the member's own request, as keyed hashes, never plain.
INSERT INTO auth.sessions (id, user_id, created_at) VALUES (pg_temp.id('s52'), pg_temp.m(52), now());
INSERT INTO app.devices (session_id, member_id, install_hash) VALUES (pg_temp.id('s52'), pg_temp.m(52), repeat('d', 64));
SELECT set_config('request.jwt.claims', json_build_object('sub', pg_temp.m(52), 'session_id', pg_temp.id('s52'), 'role', 'authenticated')::text, true);
SELECT set_config('request.headers', '{"cf-connecting-ip": "102.89.1.1", "x-forwarded-for": "6.6.6.6"}', true);
SELECT pg_temp.rate(52, 'q', interval '2 days');
SELECT pg_temp.rate(53, 'q', interval '2 days');
SELECT set_config('request.jwt.claims', '', true);
SELECT set_config('request.headers', '', true);
SELECT results_eq(
  $$SELECT kind, value_hmac FROM app.abuse_signals WHERE member_id = pg_temp.m(52) ORDER BY kind$$,
  $$SELECT kind, encode(extensions.hmac(kind || ':' || value, (SELECT decrypted_secret FROM vault.decrypted_secrets WHERE name = 'abuse_signal_key'), 'sha256'), 'hex')
    FROM (VALUES ('device', repeat('d', 64)), ('network', '102.89.1.1')) AS v (kind, value) ORDER BY kind$$,
  'a rating records the device and Cloudflare''s address under the abuse key, not X-Forwarded-For'
);
SELECT is((SELECT count(*) FROM app.abuse_signals WHERE member_id = pg_temp.m(53)), 0::bigint,
  'a rating made outside the member''s own request records nothing');
SELECT is((SELECT count(*) FROM app.abuse_signals WHERE value_hmac IN (repeat('d', 64), encode(sha256('102.89.1.1'), 'hex'))), 0::bigint,
  'no signal is stored plain or as a plain hash');

-- Burst fixtures. A: 6 young raters. B: 5 old raters, 3 from one invite group. C: 4 old raters on
-- one device (below 5 raters: one signal alone). E: 5 old raters, 3 on one network in the window
-- and a fourth seen there 3 days ago.
SELECT pg_temp.rate(n, 'a') FROM generate_series(1, 6) AS n;
SELECT pg_temp.rate(n, 'b') FROM generate_series(11, 15) AS n;
SELECT pg_temp.rate(n, 'c') FROM generate_series(21, 24) AS n;
SELECT pg_temp.rate(n, 'e') FROM generate_series(41, 45) AS n;
INSERT INTO app.abuse_signals (member_id, kind, value_hmac, seen_at)
SELECT pg_temp.m(n), 'device', repeat('c', 64), now() FROM generate_series(21, 24) AS n
UNION ALL
SELECT pg_temp.m(n), 'network', repeat('e', 64), now() - CASE WHEN n = 44 THEN interval '3 days' ELSE interval '0' END
FROM generate_series(41, 44) AS n;

SELECT is(private.burst_check(), 12, 'flag mode flags 12 ratings');
SELECT results_eq(
  $$SELECT rating.member_id, flag.reasons FROM app.rating_flags AS flag JOIN app.ratings AS rating ON rating.id = flag.rating_id
    WHERE rating.place_id = pg_temp.id('a') ORDER BY 1$$,
  $$SELECT pg_temp.m(n), ARRAY['young_burst'] FROM generate_series(1, 6) AS n ORDER BY 1$$,
  'more than 5 young raters of one place are flagged as a young burst (FR-POST-13)'
);
SELECT results_eq(
  $$SELECT rating.member_id, flag.reasons FROM app.rating_flags AS flag JOIN app.ratings AS rating ON rating.id = flag.rating_id
    WHERE rating.place_id = pg_temp.id('b') ORDER BY 1$$,
  $$SELECT pg_temp.m(n), ARRAY['invite_group'] FROM generate_series(11, 13) AS n ORDER BY 1$$,
  'at a busy place, only the 3 raters from one invite group are flagged'
);
SELECT is(pg_temp.flagged('c'), 0::bigint, 'a shared device at a place with 4 raters is one signal alone: nothing flagged');
SELECT results_eq(
  $$SELECT rating.member_id, flag.reasons FROM app.rating_flags AS flag JOIN app.ratings AS rating ON rating.id = flag.rating_id
    WHERE rating.place_id = pg_temp.id('e') ORDER BY 1$$,
  $$SELECT pg_temp.m(n), ARRAY['shared_network'] FROM generate_series(41, 43) AS n ORDER BY 1$$,
  '3 raters on one network in the window are flagged; one seen there days ago is not'
);
SELECT is(
  (SELECT count(*) FROM app.ratings WHERE place_id IN (pg_temp.id('a'), pg_temp.id('b'), pg_temp.id('e')) AND status = 'active'),
  16::bigint,
  'in flag mode every rating stays active and in totals'
);
SELECT results_eq(
  $$SELECT kind, source, safety, due_at > now() + interval '23 hours', note FROM app.moderation_items WHERE ref = pg_temp.id('a')$$,
  $$VALUES ('rating_burst'::text, 'review'::text, false, true, '6 ratings flagged in 24 hours: young_burst'::text)$$,
  'one review item per place, due within a day, with counts and signal names only'
);
SELECT is(
  (SELECT count(DISTINCT flag.item_id) FROM app.rating_flags AS flag JOIN app.ratings AS rating ON rating.id = flag.rating_id
   WHERE rating.place_id = pg_temp.id('a')),
  1::bigint, 'a place''s flagged ratings share its item'
);
SELECT is(private.burst_check(), 0, 'a second run flags nothing new');

-- A seventh young rater joins A: flagged into the same open item.
SELECT pg_temp.rate(7, 'a');
UPDATE app.members SET created_at = now() - interval '7 days' WHERE id = pg_temp.m(7);
SELECT is(private.burst_check(), 1, 'a new rating in a burst is flagged');
SELECT is((SELECT count(*) FROM app.moderation_items WHERE ref = pg_temp.id('a')), 1::bigint, 'into the place''s open item');

-- Hold mode (FR-POST-16): D's 6 young raters are held out of totals.
UPDATE app.app_config SET value = '"hold"' WHERE key = 'burst_mode';
SELECT pg_temp.rate(n, 'd') FROM generate_series(31, 36) AS n;
UPDATE app.ratings SET status = 'pending', active_from = NULL WHERE member_id = pg_temp.m(36) AND place_id = pg_temp.id('d');
SELECT is(private.burst_check(), 6, 'hold mode flags the burst');
SELECT is(
  (SELECT count(*) FROM app.ratings WHERE place_id = pg_temp.id('d') AND status = 'held'),
  6::bigint, 'and holds every rating in it, pending ones too'
);
SELECT is(private.signal_weight(pg_temp.m(31), pg_temp.id('d')), 0::numeric, 'a held burst rating weighs nothing');
SELECT is(
  (SELECT count(*) FROM app.ratings WHERE place_id = pg_temp.id('a') AND status = 'active'),
  7::bigint, 'ratings flagged in flag mode stay as they were'
);
UPDATE app.app_config SET value = '"flag"' WHERE key = 'burst_mode';

-- Retention (NFR-PRIV-09): 90 days after last seen, longer while the member's burst is open.
INSERT INTO app.abuse_signals (member_id, kind, value_hmac, seen_at) VALUES
  (pg_temp.m(55), 'network', repeat('1', 64), now() - interval '91 days'),
  (pg_temp.m(55), 'device', repeat('2', 64), now() - interval '89 days'),
  (pg_temp.m(1), 'network', repeat('3', 64), now() - interval '91 days');
SELECT is(private.purge_abuse_signals(), 1, 'the purge deletes one signal');
SELECT is(
  (SELECT array_agg(value_hmac ORDER BY value_hmac) FROM app.abuse_signals WHERE value_hmac IN (repeat('1', 64), repeat('2', 64), repeat('3', 64))),
  ARRAY[repeat('2', 64), repeat('3', 64)],
  'it keeps signals under 90 days and those of a member in an open burst'
);
UPDATE app.moderation_items SET status = 'closed', closed_at = now() WHERE ref = pg_temp.id('a');
SELECT is(private.purge_abuse_signals(), 1, 'once the burst closes, the old signal goes');

-- The mode switch: founders only, logged.
INSERT INTO auth.users (id, aud, role) VALUES (pg_temp.id('founder'), 'authenticated', 'authenticated'), (pg_temp.id('mod'), 'authenticated', 'authenticated');
INSERT INTO auth.mfa_factors (id, user_id, friendly_name, factor_type, status, created_at, updated_at) VALUES
  (pg_temp.id('f_factor'), pg_temp.id('founder'), 'app', 'totp', 'verified', now(), now()),
  (pg_temp.id('m_factor'), pg_temp.id('mod'), 'app', 'totp', 'verified', now(), now());
SELECT private.add_staff(pg_temp.id('founder'), 'founder', 'founder');
SELECT private.add_staff(pg_temp.id('mod'), 'moderator', 'moderator');
INSERT INTO auth.sessions (id, user_id, created_at, aal, factor_id) VALUES
  (pg_temp.id('f_session'), pg_temp.id('founder'), now(), 'aal2', pg_temp.id('f_factor')),
  (pg_temp.id('m_session'), pg_temp.id('mod'), now(), 'aal2', pg_temp.id('m_factor')),
  (pg_temp.id('member_session'), pg_temp.m(1), now(), 'aal1', NULL);
INSERT INTO auth.mfa_amr_claims (id, session_id, created_at, updated_at, authentication_method) VALUES
  (gen_random_uuid(), pg_temp.id('f_session'), now(), now(), 'totp'),
  (gen_random_uuid(), pg_temp.id('m_session'), now(), now(), 'totp');
CREATE FUNCTION pg_temp.as_login(p_login uuid, p_session uuid) RETURNS void LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claims', json_build_object('sub', p_login, 'session_id', p_session, 'role', 'authenticated')::text, true);
$$;

SELECT pg_temp.as_login(pg_temp.m(1), pg_temp.id('member_session'));
SELECT throws_ok($$SELECT admin_api.set_burst_mode('hold', 'try')$$, 'PT403', 'staff only', 'a member can''t change the mode');
SELECT pg_temp.as_login(pg_temp.id('mod'), pg_temp.id('m_session'));
SELECT throws_ok($$SELECT admin_api.set_burst_mode('hold', 'try')$$, 'PT403', 'staff only', 'a moderator can''t change the mode');
SELECT pg_temp.as_login(pg_temp.id('founder'), pg_temp.id('f_session'));
SELECT throws_ok($$SELECT admin_api.set_burst_mode('off', 'try')$$, 'PT400', 'bad request', 'only flag or hold');
SELECT throws_ok($$SELECT admin_api.set_burst_mode('hold', NULL)$$, 'PT400', 'bad request', 'a reason is required');
SELECT is(admin_api.set_burst_mode('hold', 'public launch'), '{"mode": "hold", "was": "flag"}'::jsonb, 'a founder switches to hold mode');
SELECT results_eq(
  $$SELECT staff_id, reason, (SELECT value FROM app.app_config WHERE key = 'burst_mode') FROM app.audit_log WHERE action = 'burst_mode_set'$$,
  $$VALUES (pg_temp.id('founder'), 'public launch'::text, '"hold"'::jsonb)$$,
  'the change is set and logged with the founder and reason'
);
SELECT set_config('request.jwt.claims', '', true);

-- Closed to the API, and the jobs are scheduled.
SELECT ok(
  NOT has_table_privilege('authenticated', 'app.abuse_signals', 'SELECT')
  AND NOT has_table_privilege('service_role', 'app.abuse_signals', 'SELECT')
  AND NOT has_table_privilege('authenticated', 'app.rating_flags', 'SELECT')
  AND NOT has_table_privilege('service_role', 'app.rating_flags', 'SELECT'),
  'no API role can read abuse signals or flags'
);
SELECT results_eq(
  $$SELECT jobname, schedule FROM cron.job WHERE jobname IN ('burst_check', 'purge_abuse_signals') ORDER BY 1$$,
  $$VALUES ('burst_check'::text, '*/10 * * * *'::text), ('purge_abuse_signals', '50 3 * * *')$$,
  'the burst check runs every 10 minutes and the purge daily'
);

SELECT * FROM finish();
ROLLBACK;
