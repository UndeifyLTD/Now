-- DB-18 contract (contracts.md §2): the stubs and the real functions that replace them (DB-26,
-- DB-62, DB-63) must both pass this file unchanged, except the stub register at the end.
-- FR-POST-06 (risky words), NFR-SEC-02 (access tests).
BEGIN;
SELECT plan(21);

-- Signature, including parameter names: CREATE OR REPLACE can't rename a parameter, so the
-- real functions keep these.
SELECT function_returns('private', 'take_audience_snapshot', ARRAY['uuid'], 'void',
  'take_audience_snapshot(post uuid) returns void');
SELECT function_returns('private', 'signal_weight', ARRAY['uuid', 'uuid'], 'numeric',
  'signal_weight(member uuid, place uuid) returns numeric');
SELECT function_returns('private', 'check_risky_text', ARRAY['text'], 'boolean',
  'check_risky_text(text) returns boolean');
SELECT is(
  (SELECT proargnames FROM pg_catalog.pg_proc
   WHERE oid = 'private.signal_weight(uuid,uuid)'::regprocedure),
  ARRAY['p_member', 'p_place'],
  'signal_weight parameter names are fixed'
);
SELECT is(
  (SELECT proargnames FROM pg_catalog.pg_proc
   WHERE oid = 'private.take_audience_snapshot(uuid)'::regprocedure),
  ARRAY['p_post'],
  'take_audience_snapshot parameter name is fixed'
);
SELECT is(
  (SELECT proargnames FROM pg_catalog.pg_proc
   WHERE oid = 'private.check_risky_text(text)'::regprocedure),
  ARRAY['p_text'],
  'check_risky_text parameter name is fixed'
);

-- Properties the real functions need, fixed now so Tolu's callers never depend on weaker ones.
SELECT volatility_is('private', 'take_audience_snapshot', ARRAY['uuid'], 'volatile',
  'take_audience_snapshot is VOLATILE (it writes post_audience)');
SELECT volatility_is('private', 'signal_weight', ARRAY['uuid', 'uuid'], 'stable',
  'signal_weight is STABLE (it reads accounts and signals)');
SELECT volatility_is('private', 'check_risky_text', ARRAY['text'], 'stable',
  'check_risky_text is STABLE (it reads the word list in app_config)');
SELECT is(
  (SELECT count(*) FROM pg_catalog.pg_proc
   WHERE oid IN ('private.take_audience_snapshot(uuid)'::regprocedure,
                 'private.signal_weight(uuid,uuid)'::regprocedure,
                 'private.check_risky_text(text)'::regprocedure)
     AND NOT proisstrict
     AND NOT prosecdef
     AND proconfig = ARRAY['search_path=""']),
  3::bigint,
  'all three are not STRICT, SECURITY INVOKER, with an empty search_path'
);
SELECT ok(
  NOT pg_catalog.has_function_privilege('anon', 'private.check_risky_text(text)', 'EXECUTE')
    AND NOT pg_catalog.has_function_privilege('authenticated', 'private.check_risky_text(text)', 'EXECUTE')
    AND NOT pg_catalog.has_function_privilege('service_role', 'private.check_risky_text(text)', 'EXECUTE')
    AND NOT pg_catalog.has_function_privilege('anon', 'private.signal_weight(uuid,uuid)', 'EXECUTE')
    AND NOT pg_catalog.has_function_privilege('authenticated', 'private.signal_weight(uuid,uuid)', 'EXECUTE')
    AND NOT pg_catalog.has_function_privilege('service_role', 'private.signal_weight(uuid,uuid)', 'EXECUTE')
    AND NOT pg_catalog.has_function_privilege('anon', 'private.take_audience_snapshot(uuid)', 'EXECUTE')
    AND NOT pg_catalog.has_function_privilege('authenticated', 'private.take_audience_snapshot(uuid)', 'EXECUTE')
    AND NOT pg_catalog.has_function_privilege('service_role', 'private.take_audience_snapshot(uuid)', 'EXECUTE'),
  'no API role can call the three'
);

-- Answers: a weight is never null and stays between 0 and 1, so totals can't break.
SELECT ok(
  (SELECT w IS NOT NULL AND w BETWEEN 0 AND 1
   FROM private.signal_weight(gen_random_uuid(), gen_random_uuid()) AS w),
  'signal_weight is between 0 and 1 for any member and place'
);
SELECT ok(
  (SELECT w IS NOT NULL AND w BETWEEN 0 AND 1 FROM private.signal_weight(NULL, NULL) AS w),
  'signal_weight is never null, even for null input'
);

-- Clean text is never held (the "can see" twin of the risky cases below), and the answer is
-- never null.
SELECT is(private.check_risky_text(NULL), false, 'no text is not risky (false, not null)');
SELECT is(private.check_risky_text(''), false, 'empty text is not risky');
SELECT is(private.check_risky_text('Great suya, worth it. Go before 8pm.'), false,
  'ordinary review text is not held');

-- Risky text must be held (FR-POST-06). The stub says false to everything, so these are TODO
-- until DB-62; when they pass, drop the todo() line. The evasions are the red-team cases.
SELECT todo('DB-62 replaces the stub', 4);
SELECT is(private.check_risky_text('This place is a scam'), true, 'a risky word is held');
SELECT is(private.check_risky_text('SCAM!!'), true, 'case and punctuation do not hide it');
SELECT is(private.check_risky_text('total scàm'), true, 'accents do not hide it');
SELECT is(private.check_risky_text(U&'\FF53\FF43\FF41\FF4D'), true,
  'full-width letters do not hide it (compatibility forms folded)');

-- Stub register, the SEC-33 sign-off check: every function still tagged "contract stub:".
-- When a real function replaces a stub, remove its name here and clear the comment
-- (CREATE OR REPLACE keeps the old comment). At the pre-beta sign-off this list must be empty.
SELECT set_eq(
  $$SELECT p.oid::regprocedure::text FROM pg_catalog.pg_proc AS p
    WHERE pg_catalog.obj_description(p.oid, 'pg_proc') LIKE 'contract stub:%'$$,
  ARRAY[
    'private.take_audience_snapshot(uuid)',
    'private.signal_weight(uuid,uuid)',
    'private.check_risky_text(text)',
    'private.notify(uuid,text,uuid)',
    'private.log_event(text,jsonb)',
    'private.seed_inbox(uuid,uuid)',
    'private.drop_from_inbox(uuid,uuid)'
  ],
  'the stub register lists every stub still in place'
);

SELECT * FROM finish();
ROLLBACK;
