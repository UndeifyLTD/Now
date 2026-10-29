BEGIN;
SELECT plan(6);

SELECT is(
  (
    SELECT count(*)
    FROM pg_catalog.pg_proc AS procedure
    JOIN pg_catalog.pg_namespace AS namespace ON namespace.oid = procedure.pronamespace
    WHERE namespace.nspname = 'private'
      AND procedure.proname IN ('notify', 'log_event', 'seed_inbox', 'drop_from_inbox')
      AND pg_catalog.pg_get_function_result(procedure.oid) = 'void'
  ),
  4::bigint,
  'the four private contracts exist with void return types (notify, log_event, seed_inbox and drop_from_inbox are real since DB-44, DB-46 and DB-41)'
);

SELECT throws_ok(
  $$SELECT private.notify('00000000-0000-4000-8000-000000000001'::uuid, 'followed', '00000000-0000-4000-8000-000000000002'::uuid)$$,
  'P0001', 'notify: unknown notification type',
  'DB-44 replaced the notify stub: an unknown type is refused'
);
SELECT lives_ok(
  $$SELECT private.log_event('db17_test', '{}'::jsonb)$$,
  'log_event drops an unknown event without an error (DB-46)'
);
SELECT lives_ok(
  $$SELECT private.seed_inbox('00000000-0000-4000-8000-000000000001'::uuid, '00000000-0000-4000-8000-000000000002'::uuid)$$,
  'seed_inbox is callable with no such members (real since DB-41)'
);
SELECT lives_ok(
  $$SELECT private.drop_from_inbox('00000000-0000-4000-8000-000000000001'::uuid, '00000000-0000-4000-8000-000000000002'::uuid)$$,
  'drop_from_inbox is callable with no such members (real since DB-41)'
);

SELECT ok(
  NOT has_function_privilege('anon', 'private.notify(uuid,text,uuid,uuid)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'private.notify(uuid,text,uuid,uuid)', 'EXECUTE')
    AND NOT has_function_privilege('service_role', 'private.notify(uuid,text,uuid,uuid)', 'EXECUTE'),
  'private stubs are not executable by API roles'
);

SELECT * FROM finish();
ROLLBACK;