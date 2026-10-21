-- DB-06 revocation log: append-only, kinds and IDs only, retention purge.
BEGIN;
SELECT plan(17);

SELECT lives_ok(
  $$SELECT private.log_revocation(
    'blocked',
    ARRAY['00000000-0000-4000-8000-000000000061', '00000000-0000-4000-8000-000000000062']::uuid[]
  )$$,
  'a block is logged'
);
SELECT lives_ok(
  $$SELECT private.log_revocation('audience_narrowed', ARRAY['00000000-0000-4000-8000-000000000063']::uuid[], 'friends')$$,
  'an audience narrowing is logged with its new value'
);
SELECT is(
  (SELECT count(*) FROM app.revocation_log WHERE ids && ARRAY['00000000-0000-4000-8000-000000000061', '00000000-0000-4000-8000-000000000063']::uuid[]),
  2::bigint,
  'both rows are in the log'
);
SELECT is(
  (SELECT new_value FROM app.revocation_log WHERE kind = 'audience_narrowed' AND ids = ARRAY['00000000-0000-4000-8000-000000000063']::uuid[]),
  'friends',
  'the new audience is kept for the replay'
);
SELECT ok(
  (SELECT at FROM app.revocation_log WHERE kind = 'blocked' AND ids @> ARRAY['00000000-0000-4000-8000-000000000061']::uuid[])
    <= clock_timestamp(),
  'each row carries the time of the event'
);

-- Kinds and IDs only.
SELECT throws_ok(
  $$SELECT private.log_revocation('made_up_kind', ARRAY['00000000-0000-4000-8000-000000000061']::uuid[])$$,
  '23514', NULL, 'an unknown kind is refused'
);
SELECT throws_ok(
  $$SELECT private.log_revocation('blocked', ARRAY[]::uuid[])$$,
  '23514', NULL, 'an event with no IDs is refused'
);
SELECT throws_ok(
  $$SELECT private.log_revocation('blocked', ARRAY['00000000-0000-4000-8000-000000000061', NULL]::uuid[])$$,
  '23514', NULL, 'a missing ID is refused'
);
SELECT throws_ok(
  $$SELECT private.log_revocation('audience_narrowed', ARRAY['00000000-0000-4000-8000-000000000063']::uuid[], 'Hi, this is free text')$$,
  '23514', NULL, 'free text as a new value is refused (no content)'
);

-- Append-only, for the owner too.
SELECT throws_ok(
  $$UPDATE app.revocation_log SET new_value = 'public' WHERE kind = 'audience_narrowed'$$,
  'P0001', 'revocation_log is append-only', 'rows can''t be changed'
);
SELECT throws_ok(
  $$DELETE FROM app.revocation_log WHERE kind = 'blocked'$$,
  'P0001', 'revocation_log is append-only', 'rows can''t be deleted'
);
SELECT throws_ok(
  $$TRUNCATE app.revocation_log$$,
  'P0001', 'revocation_log is append-only', 'the log can''t be emptied'
);
SELECT set_config('now.revocation_purge', 'on', true);
SELECT throws_ok(
  $$UPDATE app.revocation_log SET new_value = 'public'$$,
  'P0001', 'revocation_log is append-only', 'the purge switch never allows changes'
);
SELECT set_config('now.revocation_purge', 'off', true);

-- Retention: rows older than 40 days go, recent rows stay.
INSERT INTO app.revocation_log (kind, ids, at)
VALUES ('unfollowed', ARRAY['00000000-0000-4000-8000-000000000064', '00000000-0000-4000-8000-000000000065']::uuid[], now() - interval '41 days');
SELECT ok(private.purge_revocation_log() >= 1, 'the purge removes rows past retention');
SELECT is(
  (SELECT count(*) FROM app.revocation_log WHERE kind IN ('blocked', 'audience_narrowed', 'unfollowed')
     AND ids && ARRAY['00000000-0000-4000-8000-000000000061', '00000000-0000-4000-8000-000000000063', '00000000-0000-4000-8000-000000000064']::uuid[]),
  2::bigint,
  'only the old row is gone'
);
SELECT throws_ok(
  $$DELETE FROM app.revocation_log WHERE kind = 'blocked'$$,
  'P0001', 'revocation_log is append-only', 'after a purge, deleting is refused again'
);

SELECT ok(
  NOT has_table_privilege('anon', 'app.revocation_log', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('authenticated', 'app.revocation_log', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('service_role', 'app.revocation_log', 'SELECT,INSERT,UPDATE,DELETE'),
  'API roles have no rights on the log'
);

SELECT * FROM finish();
ROLLBACK;
