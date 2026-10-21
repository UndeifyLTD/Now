-- DB-06 revocation log: append-only, kinds and IDs only, export cursor, retention purge.
BEGIN;
SELECT plan(27);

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
SELECT lives_ok(
  $$SELECT private.log_revocation(
    'audience_narrowed',
    ARRAY['00000000-0000-4000-8000-000000000063', '00000000-0000-4000-8000-000000000066']::uuid[],
    'list'
  )$$,
  'a narrowing to a list carries the new list'
);
SELECT lives_ok(
  $$SELECT private.log_revocation(
    'audience_members_removed',
    ARRAY['00000000-0000-4000-8000-000000000063', '00000000-0000-4000-8000-000000000067', '00000000-0000-4000-8000-000000000068']::uuid[]
  )$$,
  'the people a narrowing removed are logged, so a replay removes exactly them'
);
SELECT is(
  (SELECT count(*) FROM app.revocation_log WHERE ids && ARRAY['00000000-0000-4000-8000-000000000061', '00000000-0000-4000-8000-000000000063']::uuid[]),
  4::bigint,
  'all four rows are in the log'
);
SELECT is(
  (SELECT new_value FROM app.revocation_log WHERE kind = 'audience_narrowed' AND ids = ARRAY['00000000-0000-4000-8000-000000000063']::uuid[]),
  'friends',
  'the new audience is kept for the replay'
);
SELECT ok(
  (SELECT bool_and(at <= clock_timestamp() AND xact = pg_current_xact_id()) FROM app.revocation_log WHERE ids && ARRAY['00000000-0000-4000-8000-000000000061']::uuid[]),
  'each row carries its time and its transaction'
);

-- Kinds, shapes and no content.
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
  $$SELECT private.log_revocation('blocked', ARRAY['00000000-0000-4000-8000-000000000061']::uuid[])$$,
  '23514', NULL, 'a block with one ID is refused (it needs blocker and blocked)'
);
SELECT throws_ok(
  $$SELECT private.log_revocation('post_deleted', ARRAY['00000000-0000-4000-8000-000000000061', '00000000-0000-4000-8000-000000000062']::uuid[])$$,
  '23514', NULL, 'a post deletion with two IDs is refused'
);
SELECT throws_ok(
  $$SELECT private.log_revocation('audience_narrowed', ARRAY['00000000-0000-4000-8000-000000000063']::uuid[], 'Hi, this is free text')$$,
  '23514', NULL, 'free text as a new value is refused (no content)'
);
SELECT throws_ok(
  $$SELECT private.log_revocation('audience_narrowed', ARRAY['00000000-0000-4000-8000-000000000063']::uuid[], 'public')$$,
  '23514', NULL, 'narrowing to public is not a narrowing'
);
SELECT throws_ok(
  $$SELECT private.log_revocation('audience_narrowed', ARRAY['00000000-0000-4000-8000-000000000063']::uuid[])$$,
  '23514', NULL, 'a narrowing without its new audience is refused'
);
SELECT throws_ok(
  $$SELECT private.log_revocation('blocked', ARRAY['00000000-0000-4000-8000-000000000061', '00000000-0000-4000-8000-000000000062']::uuid[], 'friends')$$,
  '23514', NULL, 'only narrowings carry a new value'
);

-- Append-only, for the owner too.
SELECT throws_ok(
  $$UPDATE app.revocation_log SET new_value = 'only_me' WHERE kind = 'audience_narrowed'$$,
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
  $$DELETE FROM app.revocation_log WHERE kind = 'blocked'$$,
  'P0001', 'revocation_log is append-only', 'even with the purge switch on, recent rows can''t be deleted'
);
SELECT set_config('now.revocation_purge', 'off', true);

-- Export: only rows from finished transactions, in order, then the cursor moves.
-- Rows from this (still open) test transaction are not exported yet.
INSERT INTO app.revocation_log (kind, ids, at, xact)
VALUES
  ('unfollowed', ARRAY['00000000-0000-4000-8000-000000000064', '00000000-0000-4000-8000-000000000065']::uuid[], now() - interval '41 days', '2'::xid8),
  ('list_deleted', ARRAY['00000000-0000-4000-8000-000000000069']::uuid[], now() - interval '41 days', '3'::xid8);
SELECT is(
  ARRAY(SELECT kind FROM private.revocations_to_export()),
  ARRAY['unfollowed', 'list_deleted'],
  'the export returns finished transactions in order, not the one still running'
);

-- Retention: old rows go only once exported.
SELECT is(private.purge_revocation_log(), 0, 'nothing is purged before the export has copied it');
SELECT lives_ok($$SELECT private.mark_revocations_exported('2'::xid8)$$, 'the export confirms what it stored');
SELECT is(
  ARRAY(SELECT kind FROM private.revocations_to_export()),
  ARRAY['list_deleted'],
  'exported rows are not returned again'
);
SELECT is(private.purge_revocation_log(), 1, 'an old, exported row is purged');
SELECT is(
  (SELECT count(*) FROM app.revocation_log WHERE kind IN ('unfollowed', 'list_deleted')
     AND ids && ARRAY['00000000-0000-4000-8000-000000000064', '00000000-0000-4000-8000-000000000069']::uuid[]),
  1::bigint,
  'the old row not yet exported stays'
);

SELECT ok(
  NOT has_table_privilege('anon', 'app.revocation_log', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('authenticated', 'app.revocation_log', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('service_role', 'app.revocation_log', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('authenticated', 'app.revocation_export_state', 'SELECT,INSERT,UPDATE,DELETE')
    AND NOT has_table_privilege('service_role', 'app.revocation_export_state', 'SELECT,INSERT,UPDATE,DELETE'),
  'API roles have no rights on the log or the export state'
);

SELECT * FROM finish();
ROLLBACK;
