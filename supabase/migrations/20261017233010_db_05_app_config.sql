BEGIN;

CREATE TABLE app.app_config (
  key text PRIMARY KEY CHECK (key ~ '^[a-z][a-z0-9_]*$'),
  value jsonb NOT NULL
);

ALTER TABLE app.app_config ENABLE ROW LEVEL SECURITY;
CREATE POLICY app_config_no_direct_api_access
  ON app.app_config
  FOR ALL
  TO anon, authenticated, service_role
  USING (false)
  WITH CHECK (false);
REVOKE ALL ON TABLE app.app_config FROM PUBLIC, anon, authenticated, service_role;

INSERT INTO app.app_config (key, value)
VALUES
  ('ai_search_enabled', 'false'::jsonb),
  ('share_in_enabled', 'false'::jsonb),
  ('posting_enabled', 'false'::jsonb),
  ('comments_enabled', 'false'::jsonb),
  ('signups_enabled', 'false'::jsonb),
  ('read_only', 'true'::jsonb),
  ('require_invite', 'true'::jsonb),
  ('burst_mode', '"flag"'::jsonb),
  (
    'sms_limits',
    '{"per_number":{"codes":5,"window_seconds":120,"resend_cooldown_seconds":60},"monthly_cap_usd":null,"foreign_monthly_cap_usd":null}'::jsonb
  ),
  ('ai_limits', '{"per_member_per_day":30,"daily_budget_usd":5,"monthly_cap_usd":null}'::jsonb),
  ('minimum_app_version', 'null'::jsonb),
  ('risky_word_list_version', 'null'::jsonb)
ON CONFLICT (key) DO NOTHING;

CREATE FUNCTION api.get_app_config()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
  WITH cap_state AS (
    SELECT
      COALESCE(
        bool_or(
          config.key = 'ai_limits'
          AND jsonb_typeof(config.value -> 'monthly_cap_usd') = 'number'
          AND (config.value ->> 'monthly_cap_usd')::numeric > 0
        ),
        false
      ) AS ai_cap_ready,
      COALESCE(
        bool_or(
          config.key = 'sms_limits'
          AND CASE
            WHEN jsonb_typeof(config.value -> 'monthly_cap_usd') = 'number'
              THEN (config.value ->> 'monthly_cap_usd')::numeric > 0
            ELSE false
          END
        ),
        false
      ) AS sms_cap_ready,
      COALESCE(
        bool_or(
          config.key = 'sms_limits'
          AND CASE
            WHEN jsonb_typeof(config.value -> 'foreign_monthly_cap_usd') = 'number'
              THEN (config.value ->> 'foreign_monthly_cap_usd')::numeric > 0
            ELSE false
          END
        ),
        false
      ) AS foreign_sms_cap_ready
    FROM app.app_config AS config
  )
  SELECT COALESCE(
    pg_catalog.jsonb_object_agg(
      config.key,
      CASE
        WHEN config.key = 'ai_search_enabled' AND NOT cap_state.ai_cap_ready THEN 'false'::jsonb
        WHEN config.key = 'signups_enabled' AND NOT cap_state.sms_cap_ready THEN 'false'::jsonb
        WHEN config.key = 'sms_limits' THEN
          config.value || pg_catalog.jsonb_build_object(
            'foreign_codes_enabled', cap_state.foreign_sms_cap_ready
          )
        ELSE config.value
      END
      ORDER BY config.key
    ),
    '{}'::jsonb
  )
  FROM app.app_config AS config
  CROSS JOIN cap_state
$function$;

REVOKE ALL ON FUNCTION api.get_app_config() FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION api.get_app_config() TO anon, authenticated;

COMMIT;