-- DB-51 photo records, upload tickets and receipts.
BEGIN;
SELECT plan(44);

-- The table is closed to every API role.
SELECT ok(
  (SELECT relrowsecurity FROM pg_class WHERE oid = 'app.photos'::regclass),
  'photos has row level security on'
);
SELECT ok(
  NOT EXISTS (
    SELECT 1 FROM unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
    WHERE has_table_privilege(r.role_name, 'app.photos', 'SELECT,INSERT,UPDATE,DELETE')
  ),
  'no API role can read or write photos'
);
SELECT ok(
  has_function_privilege('authenticated', 'api.request_photo_uploads(integer)', 'EXECUTE')
    AND NOT has_function_privilege('anon', 'api.request_photo_uploads(integer)', 'EXECUTE')
    AND NOT EXISTS (
      SELECT 1
      FROM unnest(ARRAY['private.verify_receipt(text, uuid)', 'private.expire_unattached_photos()', 'private.photo_keys(text)', 'private.sign_photo_token(text, text)']) AS f(sig)
      CROSS JOIN unnest(ARRAY['anon', 'authenticated', 'service_role']) AS r(role_name)
      WHERE has_function_privilege(r.role_name, f.sig, 'EXECUTE')
    ),
  'members may ask for tickets; nobody from the API may check receipts or run the clean-up'
);

-- Keys: one of each made by the migration, and only the right names count.
SELECT is((SELECT count(*) FROM private.photo_keys('photo_ticket_key')), 1::bigint, 'there is a ticket key');
SELECT is((SELECT count(*) FROM private.photo_keys('photo_receipt_key')), 1::bigint, 'there is a separate receipt key');
SELECT is((SELECT count(*) FROM private.photo_keys('edge_key')), 0::bigint, 'other Vault secrets are never photo keys');

-- Test vectors, computed with Node's crypto.createHmac('sha256', key).update(payload).digest('base64url'),
-- so the img function (BE-20) can check its code against the same strings.
SELECT is(
  private.sign_photo_token(
    't1|11111111-1111-4111-8111-111111111111|22222222-2222-4222-8222-222222222222|1790000000|3145728|202610220000',
    'db51-test-vector-key-0123456789abcdef0123456789abcdef0123456789abcdef'
  ),
  'dDF8MTExMTExMTEtMTExMS00MTExLTgxMTEtMTExMTExMTExMTExfDIyMjIyMjIyLTIyMjItNDIyMi04MjIyLTIyMjIyMjIyMjIyMnwxNzkwMDAwMDAwfDMxNDU3Mjh8MjAyNjEwMjIwMDAw.bmADuVTxPfEluorGisGCsK8UJtDdhdoTT0ZjBpo2628',
  'a ticket matches the Node test vector'
);
SELECT is(
  private.sign_photo_token(
    'r1|11111111-1111-4111-8111-111111111111|22222222-2222-4222-8222-222222222222|1790000000|202610220000',
    'db51-test-vector-key-0123456789abcdef0123456789abcdef0123456789abcdef'
  ),
  'cjF8MTExMTExMTEtMTExMS00MTExLTgxMTEtMTExMTExMTExMTExfDIyMjIyMjIyLTIyMjItNDIyMi04MjIyLTIyMjIyMjIyMjIyMnwxNzkwMDAwMDAwfDIwMjYxMDIyMDAwMA.3QGHBDVfIJzzZDmbZ3IDqwiEbVGr0GWyhsEbBz2QN0o',
  'a receipt matches the Node test vector'
);

-- Members 5101 and 5102.
INSERT INTO auth.users (id, aud, role, phone)
VALUES
  ('00000000-0000-4000-8000-000000005101', 'authenticated', 'authenticated', '2348000005101'),
  ('00000000-0000-4000-8000-000000005102', 'authenticated', 'authenticated', '2348000005102');
INSERT INTO auth.sessions (id, user_id, created_at)
VALUES
  ('00000000-0000-4000-8000-0000000051a1', '00000000-0000-4000-8000-000000005101', now()),
  ('00000000-0000-4000-8000-0000000051a2', '00000000-0000-4000-8000-000000005102', now());
-- DB-13: every member call needs the session's install registered.
INSERT INTO app.devices (session_id, member_id, install_hash)
SELECT session.id, session.user_id, repeat('d', 64) FROM auth.sessions AS session
WHERE NOT EXISTS (SELECT 1 FROM app.devices AS device WHERE device.session_id = session.id);
INSERT INTO app.members (id, username)
VALUES ('00000000-0000-4000-8000-000000005101', 'db51_member'), ('00000000-0000-4000-8000-000000005102', 'db51_other');
INSERT INTO app.member_private (member_id, is_18_plus, rules_version)
VALUES ('00000000-0000-4000-8000-000000005101', true, 1), ('00000000-0000-4000-8000-000000005102', true, 1);

CREATE FUNCTION pg_temp.db51_as(p_user text)
RETURNS void
LANGUAGE sql
AS $$
  SELECT set_config(
    'request.jwt.claims',
    json_build_object(
      'sub', '00000000-0000-4000-8000-00000000' || p_user,
      'session_id', '00000000-0000-4000-8000-0000000051a' || right(p_user, 1),
      'role', 'authenticated'
    )::text,
    true
  );
$$;

-- What the img function would hand back, signed with the real receipt key.
CREATE FUNCTION pg_temp.db51_receipt(p_photo text, p_owner text, p_expires bigint DEFAULT extract(epoch FROM now())::bigint + 3600)
RETURNS text
LANGUAGE sql
AS $$
  SELECT private.sign_photo_token(concat_ws('|', 'r1', p_photo, p_owner, p_expires, k.tag), k.secret)
  FROM private.photo_keys('photo_receipt_key') AS k;
$$;

UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';

-- Tickets.
SELECT pg_temp.db51_as('5101');
CREATE TEMP TABLE db51_first AS SELECT api.request_photo_uploads(3) AS result;
SELECT is((SELECT result ->> 'status' FROM db51_first), 'created', 'a member gets upload tickets');
SELECT is((SELECT jsonb_array_length(result -> 'uploads') FROM db51_first), 3, 'one per photo asked for');
CREATE TEMP TABLE db51_tickets AS
SELECT (u ->> 'photo_id')::uuid AS photo_id, u ->> 'ticket' AS ticket
FROM db51_first, jsonb_array_elements(result -> 'uploads') AS u;
SELECT is(
  (SELECT count(*) FROM app.photos AS p JOIN db51_tickets AS t ON t.photo_id = p.id
   WHERE p.owner_id = '00000000-0000-4000-8000-000000005101' AND p.status = 'ticketed'),
  3::bigint,
  'each ticket has a photo row owned by the member, waiting for a post'
);
SELECT ok(
  (SELECT bool_and(
     t.ticket = private.sign_photo_token(convert_from(private.b64url_decode(split_part(t.ticket, '.', 1)), 'UTF8'), k.secret)
   )
   FROM db51_tickets AS t, private.photo_keys('photo_ticket_key') AS k),
  'every ticket is signed with the ticket key'
);
SELECT ok(
  (SELECT bool_and(
     split_part(payload, '|', 1) = 't1'
     AND split_part(payload, '|', 2) = t.photo_id::text
     AND split_part(payload, '|', 3) = '00000000-0000-4000-8000-000000005101'
     AND split_part(payload, '|', 4)::bigint BETWEEN extract(epoch FROM now())::bigint + 599 AND extract(epoch FROM now())::bigint + 601
     AND split_part(payload, '|', 5) = '3145728'
   )
   FROM db51_tickets AS t,
     LATERAL (SELECT convert_from(private.b64url_decode(split_part(t.ticket, '.', 1)), 'UTF8') AS payload) AS decoded),
  'a ticket names its photo and member, lasts 10 minutes and allows 3 MB'
);
SELECT throws_ok($$SELECT api.request_photo_uploads(0)$$, 'PT400', 'bad request', 'zero photos is a bad request');
SELECT throws_ok($$SELECT api.request_photo_uploads(6)$$, 'PT400', 'bad request', 'more than 5 photos is a bad request');
SELECT throws_ok($$SELECT api.request_photo_uploads(NULL)$$, 'PT400', 'bad request', 'no count is a bad request');

-- At most 10 photos waiting for a post.
SELECT is(api.request_photo_uploads(5) ->> 'status', 'created', '8 waiting is fine');
SELECT is(api.request_photo_uploads(3) ->> 'status', 'too_many_open', 'an 11th waiting photo is refused');
SELECT is(api.request_photo_uploads(2) ->> 'status', 'created', 'exactly 10 waiting is fine');

-- 20 tickets an hour (10 issued so far; pretend they were posted to free the waiting slots).
UPDATE app.photos SET status = 'attached'
WHERE owner_id = '00000000-0000-4000-8000-000000005101' AND id NOT IN (SELECT photo_id FROM db51_tickets);
SELECT is(api.request_photo_uploads(5) ->> 'status', 'created', '15 tickets this hour');
SELECT is(api.request_photo_uploads(2) ->> 'status', 'created', '17 tickets this hour');
UPDATE app.photos SET status = 'attached'
WHERE owner_id = '00000000-0000-4000-8000-000000005101' AND id NOT IN (SELECT photo_id FROM db51_tickets);
SELECT throws_ok($$SELECT api.request_photo_uploads(4)$$, 'PT429', 'too many', 'a 21st ticket in the hour is refused');
SELECT is(api.request_photo_uploads(3) ->> 'status', 'created', 'the refused call counted nothing, so 20 still fit');

UPDATE app.app_config SET value = 'true'::jsonb WHERE key = 'read_only';
SELECT is(api.request_photo_uploads(1) ->> 'status', 'read_only', 'no tickets while the app is read-only');
UPDATE app.app_config SET value = 'false'::jsonb WHERE key = 'read_only';

SELECT pg_temp.db51_as('5102');
UPDATE app.member_private SET posting_paused_until = now() + interval '7 days'
WHERE member_id = '00000000-0000-4000-8000-000000005102';
SELECT is(api.request_photo_uploads(1) ->> 'status', 'posting_paused', 'no tickets while a strike pauses posting');
UPDATE app.members SET status = 'banned' WHERE id = '00000000-0000-4000-8000-000000005102';
SELECT throws_ok($$SELECT api.request_photo_uploads(1)$$, 'PT401', 'signed out', 'a banned member gets no tickets');

SELECT set_config('request.jwt.claims', '{"role":"anon"}', true);
SELECT throws_ok($$SELECT api.request_photo_uploads(1)$$, 'PT401', 'signed out', 'a guest gets no tickets');

-- Receipts (as the owner, postgres runs create_post's part).
CREATE TEMP TABLE db51_photo AS
SELECT photo_id FROM db51_tickets ORDER BY photo_id LIMIT 1;
CREATE TEMP TABLE db51_receipt AS
SELECT pg_temp.db51_receipt(photo_id::text, '00000000-0000-4000-8000-000000005101') AS receipt FROM db51_photo;

SELECT throws_ok(
  format('SELECT private.verify_receipt(%L, %L)', (SELECT receipt FROM db51_receipt), '00000000-0000-4000-8000-000000005102'),
  'PT400', 'bad request', 'another member can''t use the receipt'
);

-- A post that fails after checking the receipt leaves it usable.
SAVEPOINT db51_failed_post;
SELECT private.verify_receipt((SELECT receipt FROM db51_receipt), '00000000-0000-4000-8000-000000005101');
ROLLBACK TO SAVEPOINT db51_failed_post;

SELECT is(
  private.verify_receipt((SELECT receipt FROM db51_receipt), '00000000-0000-4000-8000-000000005101'),
  (SELECT photo_id FROM db51_photo),
  'the owner''s receipt gives the photo (still usable after a failed post)'
);
SELECT is(
  (SELECT status FROM app.photos WHERE id = (SELECT photo_id FROM db51_photo)),
  'attached',
  'the photo is now attached'
);
SELECT throws_ok(
  format('SELECT private.verify_receipt(%L, %L)', (SELECT receipt FROM db51_receipt), '00000000-0000-4000-8000-000000005101'),
  'PT400', 'bad request', 'a receipt works only once'
);

-- A correctly signed receipt naming member 5102 for 5101's photo claims nothing.
SELECT throws_ok(
  format(
    'SELECT private.verify_receipt(%L, %L)',
    (SELECT pg_temp.db51_receipt(photo_id::text, '00000000-0000-4000-8000-000000005102') FROM db51_tickets ORDER BY photo_id OFFSET 1 LIMIT 1),
    '00000000-0000-4000-8000-000000005102'
  ),
  'PT400', 'bad request', 'a receipt can''t claim someone else''s photo'
);

CREATE TEMP TABLE db51_second AS
SELECT photo_id FROM db51_tickets ORDER BY photo_id OFFSET 1 LIMIT 1;
SELECT throws_ok(
  format(
    'SELECT private.verify_receipt(%L, %L)',
    (SELECT pg_temp.db51_receipt(photo_id::text, '00000000-0000-4000-8000-000000005101', extract(epoch FROM now())::bigint - 1) FROM db51_second),
    '00000000-0000-4000-8000-000000005101'
  ),
  'PT400', 'bad request', 'an expired receipt is refused'
);
SELECT throws_ok(
  format(
    'SELECT private.verify_receipt(%L, %L)',
    (SELECT left(r, length(r) - 1) || CASE right(r, 1) WHEN 'A' THEN 'B' ELSE 'A' END
     FROM (SELECT pg_temp.db51_receipt(photo_id::text, '00000000-0000-4000-8000-000000005101') AS r FROM db51_second) AS s),
    '00000000-0000-4000-8000-000000005101'
  ),
  'PT400', 'bad request', 'a changed signature is refused'
);
SELECT throws_ok(
  format(
    'SELECT private.verify_receipt(%L, %L)',
    (SELECT private.sign_photo_token(concat_ws('|', 'r1', photo_id, '00000000-0000-4000-8000-000000005101', extract(epoch FROM now())::bigint + 3600, k.tag), k.secret)
     FROM db51_second, private.photo_keys('photo_ticket_key') AS k),
    '00000000-0000-4000-8000-000000005101'
  ),
  'PT400', 'bad request', 'a receipt signed with the ticket key is refused'
);
SELECT throws_ok(
  format(
    'SELECT private.verify_receipt(%L, %L)',
    (SELECT ticket FROM db51_tickets WHERE photo_id = (SELECT photo_id FROM db51_second)),
    '00000000-0000-4000-8000-000000005101'
  ),
  'PT400', 'bad request', 'a ticket is not a receipt'
);
SELECT throws_ok(
  format(
    'SELECT private.verify_receipt(%L, %L)',
    (SELECT pg_temp.db51_receipt(photo_id::text, '00000000-0000-4000-8000-000000005101', extract(epoch FROM now())::bigint + 7200) FROM db51_second),
    '00000000-0000-4000-8000-000000005101'
  ),
  'PT400', 'bad request', 'a receipt lasting longer than an hour is refused'
);
SELECT throws_ok(
  format(
    'SELECT private.verify_receipt(%L, %L)',
    (SELECT private.sign_photo_token(concat_ws('|', 'r1', photo_id, '00000000-0000-4000-8000-000000005101', extract(epoch FROM now())::bigint + 3600, '199901010000'), repeat('k', 64))
     FROM db51_second),
    '00000000-0000-4000-8000-000000005101'
  ),
  'PT400', 'bad request', 'a receipt naming a key that doesn''t exist is refused'
);
-- A receipt signed with a key that was deleted (retired) after signing.
SELECT vault.create_secret(repeat('d', 64), 'photo_receipt_key:209912312359', 'db51 test');
CREATE TEMP TABLE db51_retired AS
SELECT private.sign_photo_token(concat_ws('|', 'r1', photo_id, '00000000-0000-4000-8000-000000005101', extract(epoch FROM now())::bigint + 3600, '209912312359'), repeat('d', 64)) AS receipt
FROM db51_second;
DELETE FROM vault.secrets WHERE name = 'photo_receipt_key:209912312359';
SELECT throws_ok(
  format('SELECT private.verify_receipt(%L, %L)', (SELECT receipt FROM db51_retired), '00000000-0000-4000-8000-000000005101'),
  'PT400', 'bad request', 'a receipt signed with a deleted key is refused'
);
CREATE FUNCTION pg_temp.db51_refused(p_receipt text)
RETURNS boolean
LANGUAGE plpgsql
AS $$
BEGIN
  PERFORM private.verify_receipt(p_receipt, '00000000-0000-4000-8000-000000005101');
  RETURN false;
EXCEPTION
  WHEN SQLSTATE 'PT400' THEN
    RETURN true;
END;
$$;
SELECT ok(
  (SELECT bool_and(pg_temp.db51_refused(r))
   FROM unnest(ARRAY[NULL, '', 'a', 'a.b.c', '!!!.???', 'eA.eA', '/w.x', repeat('a', 600) || '.b']) AS garbage(r)),
  'garbage receipts are a bad request, never a crash'
);
SELECT is((SELECT status FROM app.photos WHERE id = (SELECT photo_id FROM db51_second)), 'ticketed', 'refused receipts claim nothing');

-- The daily clean-up and the purge guard.
UPDATE app.photos SET created_at = now() - interval '25 hours' WHERE id IN (SELECT photo_id FROM db51_tickets);
SELECT is(private.expire_unattached_photos(), 2, 'photos still waiting after 24 hours are queued for deletion (the attached one stays)');
SELECT throws_ok(
  format(
    'SELECT private.verify_receipt(%L, %L)',
    (SELECT pg_temp.db51_receipt(photo_id::text, '00000000-0000-4000-8000-000000005101') FROM db51_second),
    '00000000-0000-4000-8000-000000005101'
  ),
  'PT400', 'bad request', 'a photo queued for deletion can''t be posted'
);
SELECT throws_ok(
  $$DELETE FROM app.members WHERE id = '00000000-0000-4000-8000-000000005101'$$,
  '23503', NULL, 'a member with photo rows can''t be deleted, so no files are left behind'
);

SELECT * FROM finish();
ROLLBACK;
