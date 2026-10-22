BEGIN;
SELECT plan(1);

WITH expected(role_name, schema_name, expected_usage) AS (
  VALUES
    ('anon', 'public', false),
    ('anon', 'api', true),
    ('anon', 'admin_api', false),
    ('anon', 'app', false),
    ('anon', 'private', false),
    ('anon', 'analytics', false),
    ('anon', 'extensions', true),
    ('authenticated', 'public', false),
    ('authenticated', 'api', true),
    ('authenticated', 'admin_api', true),
    ('authenticated', 'app', false),
    ('authenticated', 'private', false),
    ('authenticated', 'analytics', false),
    ('authenticated', 'extensions', true),
    ('service_role', 'public', false),
    ('service_role', 'api', false),
    -- DB-16: the founder tester script and the SMS hook use the service key to call the three
    -- admin_api functions granted to service_role by name (DB-03 allowlist); nothing else.
    ('service_role', 'admin_api', true),
    ('service_role', 'app', false),
    ('service_role', 'private', false),
    ('service_role', 'analytics', false),
    ('service_role', 'extensions', false)
), actual AS (
  SELECT
    role_name,
    schema_name,
    expected_usage,
    has_schema_privilege(role_name, schema_name, 'USAGE') AS actual_usage
  FROM expected
)
SELECT is(
  (SELECT count(*) FROM actual WHERE expected_usage <> actual_usage),
  0::bigint,
  'schema USAGE grants match the DB-01 role matrix (with DB-16''s service_role admin_api exception)'
);

SELECT * FROM finish();
ROLLBACK;