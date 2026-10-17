-- DB-02 smoke harness for the base access-control model.
BEGIN;
SELECT plan(2);

SELECT is(
  (
    SELECT count(*)
    FROM information_schema.schemata
    WHERE schema_name IN ('api', 'admin_api', 'app', 'private', 'analytics', 'extensions')
  ),
  6::bigint,
  'all required schemas exist'
);

SELECT is(
  (
    SELECT count(*)
    FROM (VALUES ('anon'), ('authenticated'), ('service_role')) AS roles(role_name)
    CROSS JOIN (VALUES ('app'), ('private'), ('analytics')) AS schemas(schema_name)
    WHERE has_schema_privilege(roles.role_name, schemas.schema_name, 'CREATE')
  ),
  0::bigint,
  'API roles cannot create objects in sensitive schemas'
);

SELECT * FROM finish();
ROLLBACK;
