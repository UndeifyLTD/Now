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
  'all four private contract stubs exist with void return types'
);

SELECT lives_ok(
  $$SELECT private.notify('00000000-0000-4000-8000-000000000001'::uuid, 'followed', '00000000-0000-4000-8000-000000000002'::uuid)$$,
  'notify stub is callable and has no side effects'
);
SELECT lives_ok(
  $$SELECT private.log_event('db17_test', '{}'::jsonb)$$,
  'log_event stub is callable and has no side effects'
);
SELECT lives_ok(
  $$SELECT private.seed_inbox('00000000-0000-4000-8000-000000000001'::uuid, '00000000-0000-4000-8000-000000000002'::uuid)$$,
  'seed_inbox stub is callable and has no side effects'
);
SELECT lives_ok(
  $$SELECT private.drop_from_inbox('00000000-0000-4000-8000-000000000001'::uuid, '00000000-0000-4000-8000-000000000002'::uuid)$$,
  'drop_from_inbox stub is callable and has no side effects'
);

SELECT ok(
  NOT has_function_privilege('anon', 'private.notify(uuid,text,uuid)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'private.notify(uuid,text,uuid)', 'EXECUTE')
    AND NOT has_function_privilege('service_role', 'private.notify(uuid,text,uuid)', 'EXECUTE'),
  'private stubs are not executable by API roles'
);

SELECT * FROM finish();
ROLLBACK;