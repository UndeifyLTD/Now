BEGIN;
SELECT plan(10);

SELECT is(
  (SELECT count(*) FROM app.app_config),
  16::bigint,
  'all app configuration keys are seeded (rules_version added by DB-10, place_ranking by DB-37, feeds by DB-41, safety_hide by DB-60)'
);

SELECT is(
  api.get_app_config(),
  '{"ai_search_enabled":false,"share_in_enabled":false,"posting_enabled":false,"comments_enabled":false,"signups_enabled":false,"read_only":true,"require_invite":true,"burst_mode":"flag","sms_limits":{"per_number":{"codes":5,"window_seconds":120,"resend_cooldown_seconds":60},"monthly_cap_usd":null,"foreign_monthly_cap_usd":null,"foreign_codes_enabled":false},"ai_limits":{"per_member_per_day":30,"daily_budget_usd":5,"monthly_cap_usd":null},"minimum_app_version":null,"risky_word_list_version":1,"rules_version":1,"feeds":{"near_radius_m":10000,"near_days":30,"gravity":1.5,"strip_days":7},"safety_hide":true}'::jsonb,
  'app config returns fail-closed features and accepted limits'
);

SELECT ok(
  has_function_privilege('anon', 'api.get_app_config()', 'EXECUTE')
    AND has_function_privilege('authenticated', 'api.get_app_config()', 'EXECUTE')
    AND NOT has_function_privilege('service_role', 'api.get_app_config()', 'EXECUTE'),
  'only guest and authenticated API roles can execute get_app_config'
);

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM (VALUES ('anon'), ('authenticated'), ('service_role')) AS roles(name)
    CROSS JOIN (VALUES ('SELECT'), ('INSERT'), ('UPDATE'), ('DELETE')) AS privileges(name)
    WHERE has_table_privilege(roles.name, 'app.app_config', privileges.name)
  ),
  'API roles have no direct table privileges'
);

SELECT ok(
  (SELECT relrowsecurity FROM pg_catalog.pg_class WHERE oid = 'app.app_config'::regclass),
  'row-level security is enabled on app_config'
);

SELECT ok(
  EXISTS (
    SELECT 1
    FROM pg_catalog.pg_policy AS policy
    WHERE policy.polrelid = 'app.app_config'::regclass
      AND policy.polname = 'app_config_no_direct_api_access'
      AND policy.polcmd = '*'
      AND cardinality(policy.polroles) >= 2
      AND policy.polroles @> ARRAY[
        (SELECT oid FROM pg_catalog.pg_roles WHERE rolname = 'anon'),
        (SELECT oid FROM pg_catalog.pg_roles WHERE rolname = 'authenticated')
      ]::oid[]
      AND pg_catalog.pg_get_expr(policy.polqual, policy.polrelid) = 'false'
      AND pg_catalog.pg_get_expr(policy.polwithcheck, policy.polrelid) = 'false'
  ),
  'RLS policy denies every operation to API roles'
);

UPDATE app.app_config
SET value = 'true'::jsonb
WHERE key IN ('ai_search_enabled', 'signups_enabled');

SELECT is(
  api.get_app_config() -> 'ai_search_enabled',
  'false'::jsonb,
  'AI search stays off when its monthly cap is unset'
);

SELECT is(
  api.get_app_config() -> 'signups_enabled',
  'false'::jsonb,
  'sign-ups stay off when SMS monthly caps are unset'
);

UPDATE app.app_config
SET value = jsonb_set(value, '{monthly_cap_usd}', '10'::jsonb)
WHERE key = 'sms_limits';

SELECT is(
  api.get_app_config() -> 'signups_enabled',
  'true'::jsonb,
  'domestic sign-ups can use the configured overall SMS cap'
);

SELECT is(
  api.get_app_config() -> 'sms_limits' -> 'foreign_codes_enabled',
  'false'::jsonb,
  'foreign codes stay off when their separate cap is unset'
);

SELECT * FROM finish();
ROLLBACK;