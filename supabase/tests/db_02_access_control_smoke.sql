-- DB-02 smoke harness for the base access-control model.
-- This is intentionally lightweight and portable: it fails fast when the schema or
-- privilege model drifts away from the architecture assumptions.

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'api') THEN
    RAISE EXCEPTION 'Missing required schema: api';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'admin_api') THEN
    RAISE EXCEPTION 'Missing required schema: admin_api';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'app') THEN
    RAISE EXCEPTION 'Missing required schema: app';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'private') THEN
    RAISE EXCEPTION 'Missing required schema: private';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'analytics') THEN
    RAISE EXCEPTION 'Missing required schema: analytics';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM information_schema.role_schema_grants
    WHERE grantee IN ('public', 'anon', 'authenticated')
      AND schema_name IN ('app', 'private', 'analytics')
      AND privilege_type = 'CREATE'
  ) THEN
    RAISE EXCEPTION 'Sensitive schemas must not be create-able by public roles';
  END IF;
END $$;

-- The app should only expose the API and admin API schemas through Supabase's Data API.
SELECT
  EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'api') AS api_schema_present,
  EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'admin_api') AS admin_api_schema_present,
  EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'app') AS app_schema_present,
  EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'private') AS private_schema_present,
  EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'analytics') AS analytics_schema_present;
