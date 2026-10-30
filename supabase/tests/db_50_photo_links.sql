-- DB-50 photo links (§4.5, F-16; AD-29, NFR-SEC-16): signed only for a viewer who may see the
-- photo, valid to the end of the next 30-minute window, newest key signs; export links only for
-- the member's own photos, under their own key and path, for 7 days. The two test vectors were
-- computed with Node's crypto (createHmac('sha256', key).update(payload).digest('base64url')),
-- so the CloudFront Function (BE-21) can check its code against the same strings.
BEGIN;
SELECT plan(21);

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT ('00000000-0000-4000-8000-0000000050' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.id(p_label text) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$
  SELECT md5('db50:' || p_label)::uuid
$$;

-- 1 posts and has a profile photo; 2 is another member; 3 blocked 1.
INSERT INTO auth.users (id, aud, role) SELECT pg_temp.m(n), 'authenticated', 'authenticated' FROM generate_series(1, 3) AS n;
INSERT INTO app.members (id, username) SELECT pg_temp.m(n), 'db50_' || n FROM generate_series(1, 3) AS n;
INSERT INTO app.block_pairs (a_id, b_id, blocker_id) VALUES
  (pg_temp.m(1), pg_temp.m(3), pg_temp.m(3)), (pg_temp.m(3), pg_temp.m(1), pg_temp.m(3));
INSERT INTO app.places (id, name, category_id, geom, source, status)
VALUES (pg_temp.id('place'), 'DB-50 place', 'bar', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4, 6.4), 4326), 'team', 'live');
SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO app.posts (id, client_id, author_id, place_id, audience, status, publish_at, published_on, day_rank)
SELECT pg_temp.id(label), pg_temp.id(label), pg_temp.m(1), pg_temp.id('place'), label, 'live', now(), current_date, 0
FROM unnest(ARRAY['public', 'friends']) AS label;
SELECT set_config('now.bulk_mode', '', true);
INSERT INTO app.photos (id, owner_id, status) VALUES
  (pg_temp.id('public_photo'), pg_temp.m(1), 'attached'),
  (pg_temp.id('friends_photo'), pg_temp.m(1), 'attached'),
  (pg_temp.id('avatar'), pg_temp.m(1), 'attached'),
  (pg_temp.id('waiting'), pg_temp.m(1), 'ticketed');
INSERT INTO app.post_photos (post_id, photo_id, position, location_result) VALUES
  (pg_temp.id('public'), pg_temp.id('public_photo'), 1, 'unknown'),
  (pg_temp.id('friends'), pg_temp.id('friends_photo'), 1, 'unknown');
UPDATE app.members SET photo_id = pg_temp.id('avatar') WHERE id = pg_temp.m(1);

-- The test keys sort newest, so they sign: 'a' x 64 for links, 'b' x 64 for exports.
-- Through vault.create_secret, as DB-04, DB-19 and DB-51 do: a plain INSERT into vault.secrets
-- needs the encryption function, which the test role may not call on Supabase.
SELECT vault.create_secret(repeat('a', 64), 'photo_link_key:209901010000');
SELECT vault.create_secret(repeat('b', 64), 'photo_export_key:209901010000');

-- Format.
SELECT is(
  private.sign_photo_path('photo_link_key', 'v1/00000000-0000-4000-8000-000000005001/s', 1800000000),
  '/v1/00000000-0000-4000-8000-000000005001/s?e=1800000000&k=209901010000&s=_oZHBuNjg7JBLAm6OniCyhw1zqJuMiLiAag_Zbu-e74',
  'a viewing link matches the Node test vector'
);
SELECT is(
  private.sign_photo_path('photo_export_key', 'x1/00000000-0000-4000-8000-000000005001/l', 1800000000),
  '/x1/00000000-0000-4000-8000-000000005001/l?e=1800000000&k=209901010000&s=ublHeENFOnk_OdZCBjtGQVHPbUZTXDac7iXpxQslt9E',
  'an export link matches the Node test vector'
);
SELECT isnt(
  (SELECT split_part(private.sign_photo_path('photo_link_key', 'x1/a/l', 1), '&s=', 2)),
  (SELECT split_part(private.sign_photo_path('photo_export_key', 'x1/a/l', 1), '&s=', 2)),
  'the two families sign with different keys'
);

-- Who may see.
CREATE TEMP TABLE db50_link AS SELECT private.sign_photo_url(NULL, pg_temp.id('public_photo'), 's') AS url;
SELECT ok((SELECT url LIKE '/v1/' || pg_temp.id('public_photo') || '/s?e=%&k=209901010000&s=%' FROM db50_link),
  'a guest gets a link to a public post''s photo');
SELECT ok(
  (SELECT (split_part(split_part(url, 'e=', 2), '&', 1))::bigint % 1800 = 0
      AND (split_part(split_part(url, 'e=', 2), '&', 1))::bigint - extract(epoch FROM now()) BETWEEN 1800 AND 3600
   FROM db50_link),
  'valid to the end of the next 30-minute window (30 to 60 minutes)'
);
SELECT is(private.sign_photo_url(pg_temp.m(2), pg_temp.id('public_photo'), 's'), (SELECT url FROM db50_link),
  'every viewer in the window gets the same link, so caches work');
SELECT ok(private.sign_photo_url(NULL, pg_temp.id('public_photo'), 'l') LIKE '/v1/%/l?%', 'the large size too');
SELECT is(private.sign_photo_url(NULL, pg_temp.id('public_photo'), 'm'), NULL, 'no other size');
SELECT is(private.sign_photo_url(pg_temp.m(3), pg_temp.id('public_photo'), 's'), NULL,
  'someone who blocked the author gets nothing (can_view)');
SELECT is(private.sign_photo_url(pg_temp.m(2), pg_temp.id('friends_photo'), 's'), NULL,
  'a friends-only photo is not signed for someone who isn''t a friend');
SELECT is(private.sign_photo_url(NULL, pg_temp.id('friends_photo'), 's'), NULL, 'nor for a guest');
SELECT ok(private.sign_photo_url(pg_temp.m(1), pg_temp.id('friends_photo'), 's') IS NOT NULL, 'the author sees their own');
SELECT is(private.sign_photo_url(pg_temp.m(1), pg_temp.id('waiting'), 's'), NULL, 'a photo on no post is never signed');
SELECT is(private.sign_photo_url(NULL, gen_random_uuid(), 's'), NULL, 'an unknown photo is null');

-- Profile photos.
SELECT ok(private.sign_photo_url(NULL, pg_temp.id('avatar'), 's') IS NOT NULL, 'an active member''s profile photo is signed for anyone');
SELECT is(private.sign_photo_url(pg_temp.m(3), pg_temp.id('avatar'), 's'), NULL, 'but not across a block');
UPDATE app.members SET status = 'banned' WHERE id = pg_temp.m(1);
SELECT is(private.sign_photo_url(NULL, pg_temp.id('avatar'), 's'), NULL, 'nor once the member is banned');
UPDATE app.members SET status = 'active' WHERE id = pg_temp.m(1);

-- Export links.
SELECT ok(
  (SELECT url LIKE '/x1/' || pg_temp.id('friends_photo') || '/l?e=%'
      AND (split_part(split_part(url, 'e=', 2), '&', 1))::bigint - extract(epoch FROM now()) BETWEEN 7 * 86400 - 5 AND 7 * 86400
   FROM (SELECT private.sign_photo_export_url(pg_temp.m(1), pg_temp.id('friends_photo')) AS url) AS x),
  'a member''s own photo gets a 7-day export link, whatever its audience'
);
SELECT is(private.sign_photo_export_url(pg_temp.m(2), pg_temp.id('friends_photo')), NULL, 'never someone else''s photo');

-- Rotation and keys.
DELETE FROM vault.secrets WHERE name = 'photo_link_key:209901010000';
SELECT ok(private.sign_photo_url(NULL, pg_temp.id('public_photo'), 's') NOT LIKE '%k=209901010000%',
  'a key removed from Vault signs nothing; the next newest signs');
DELETE FROM vault.secrets WHERE name LIKE 'photo_link_key:%';
SELECT is(private.sign_photo_url(NULL, pg_temp.id('public_photo'), 's'), NULL, 'with no key, no link (and no error)');

SELECT * FROM finish();
ROLLBACK;
