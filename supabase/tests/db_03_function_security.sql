-- DB-03 runtime function allowlist, EXECUTE grant and search_path checks.
BEGIN;
SELECT plan(9);

CREATE TEMP TABLE db03_function_allowlist (
  schema_name text NOT NULL,
  function_name text NOT NULL,
  identity_arguments text NOT NULL,
  allowed_roles text[] NOT NULL,
  PRIMARY KEY (schema_name, function_name, identity_arguments)
) ON COMMIT DROP;

INSERT INTO db03_function_allowlist (schema_name, function_name, identity_arguments, allowed_roles)
VALUES
  ('api', 'get_app_config', '', ARRAY['anon', 'authenticated']),
  (
    'api',
    'create_profile',
    'p_username text, p_display_name text, p_dob date, p_invite_code text, p_rules_version integer, p_account_type text, p_interests text[]',
    ARRAY['authenticated']
  ),
  ('api', 'accept_rules', 'p_rules_version integer', ARRAY['authenticated']),
  ('api', 'create_invite', '', ARRAY['authenticated']),
  ('api', 'update_profile', 'p_username text, p_display_name text, p_bio text, p_home_city text, p_interests text[]', ARRAY['authenticated']),
  ('api', 'get_settings', '', ARRAY['authenticated']),
  (
    'api',
    'create_post',
    'p_acting_member uuid, p_client_id uuid, p_place uuid, p_photos jsonb, p_verdict text, p_price_bucket text, p_tags text[], p_text text, p_audience text, p_list uuid, p_picks uuid[], p_timer text, p_delay_minutes integer, p_post_now boolean, p_visited_month date',
    ARRAY['authenticated']
  ),
  ('api', 'request_photo_uploads', 'p_count integer', ARRAY['authenticated']),
  ('api', 'save_place', 'p_place uuid', ARRAY['authenticated']),
  ('api', 'unsave_place', 'p_place uuid', ARRAY['authenticated']),
  ('api', 'mark_been_here', 'p_place uuid, p_been boolean', ARRAY['authenticated']),
  ('api', 'answer_did_you_go', 'p_place uuid, p_went boolean, p_verdict text, p_price_bucket text', ARRAY['authenticated']),
  ('api', 'get_saved', 'p_cursor text', ARRAY['authenticated']),
  ('api', 'report', 'p_target_type text, p_target_id uuid, p_reason text, p_note text', ARRAY['authenticated']),
  ('api', 'get_notifications', 'p_cursor text', ARRAY['authenticated']),
  ('api', 'get_following_feed', 'p_cursor text', ARRAY['authenticated']),
  ('api', 'get_near_feed', 'p_lat double precision, p_lng double precision, p_cursor text', ARRAY['anon', 'authenticated']),
  ('api', 'get_weekend_strip', 'p_lat double precision, p_lng double precision', ARRAY['anon', 'authenticated']),
  ('api', 'get_pins_tile', 'p_z integer, p_x integer, p_y integer, p_category text', ARRAY['anon']),
  ('api', 'get_follow_pins', 'p_west double precision, p_south double precision, p_east double precision, p_north double precision, p_category text', ARRAY['authenticated']),
  ('api', 'get_place', 'p_public_id text', ARRAY['anon', 'authenticated']),
  ('api', 'get_place_preview', 'p_place uuid', ARRAY['anon', 'authenticated']),
  ('api', 'get_place_posts', 'p_place uuid, p_order text, p_cursor text', ARRAY['anon', 'authenticated']),
  ('api', 'like', 'p_post uuid', ARRAY['authenticated']),
  ('api', 'unlike', 'p_post uuid', ARRAY['authenticated']),
  ('api', 'comment', 'p_post uuid, p_client_id uuid, p_text text', ARRAY['authenticated']),
  ('api', 'update_comment', 'p_comment uuid, p_text text', ARRAY['authenticated']),
  ('api', 'delete_comment', 'p_comment uuid', ARRAY['authenticated']),
  ('api', 'set_comments_off', 'p_post uuid, p_off boolean', ARRAY['authenticated']),
  ('api', 'get_reactions', 'p_post uuid, p_cursor text', ARRAY['authenticated']),
  ('api', 'register_device', 'p_install_id uuid', ARRAY['authenticated']),
  ('api', 'log_out_all_devices', '', ARRAY['authenticated']),
  ('api', 'add_recovery_email', 'p_email text', ARRAY['authenticated']),
  ('api', 'confirm_recovery_email', 'p_token text', ARRAY['authenticated']),
  ('api', 'cancel_recovery_email_change', '', ARRAY['authenticated']),
  ('admin_api', 'confirm_recovery_email_change', 'p_member uuid, p_change uuid', ARRAY['service_role']),
  ('admin_api', 'change_phone', 'p_member uuid, p_new_phone text', ARRAY['service_role']),
  ('admin_api', 'claim_emails', 'p_limit integer', ARRAY['service_role']),
  ('admin_api', 'sign_in_gate', 'p_member uuid, p_install_id uuid', ARRAY['service_role']),
  ('admin_api', 'verify_sign_in_email_code', 'p_member uuid, p_check uuid, p_install_id uuid, p_code text', ARRAY['service_role']),
  ('admin_api', 'finish_emails', 'p_messages bigint[]', ARRAY['service_role']),
  ('api', 'log_ui_events', 'p_events jsonb', ARRAY['anon', 'authenticated']),
  ('api', 'log_share_page_open', 'p_has_app boolean', ARRAY['anon']),
  ('api', 'find_same_place', 'p_name text, p_lat double precision, p_lng double precision', ARRAY['authenticated']),
  ('api', 'add_place', 'p_name text, p_category text, p_lat double precision, p_lng double precision, p_not_same uuid[]', ARRAY['authenticated']),
  ('api', 'set_notification_prefs', 'p_off text[]', ARRAY['authenticated']),
  ('api', 'register_push_token', 'p_token text', ARRAY['authenticated']),
  ('api', 'remove_push_token', 'p_token text', ARRAY['authenticated']),
  ('admin_api', 'claim_pushes', 'p_limit integer', ARRAY['service_role']),
  ('admin_api', 'finish_pushes', 'p_messages bigint[]', ARRAY['service_role']),
  ('admin_api', 'remove_push_tokens', 'p_tokens text[]', ARRAY['service_role']),
  ('admin_api', 'claim_founder_alerts', 'p_limit integer', ARRAY['service_role']),
  ('admin_api', 'finish_founder_alerts', 'p_messages bigint[]', ARRAY['service_role']),
  ('admin_api', 'add_beta_testers', 'p_phones text[]', ARRAY['service_role']),
  ('admin_api', 'remove_beta_testers', 'p_phones text[]', ARRAY['service_role']),
  ('admin_api', 'sms_allowed', 'p_phone text', ARRAY['service_role']),
  ('admin_api', 'set_burst_mode', 'p_mode text, p_reason text', ARRAY['authenticated']),
  ('admin_api', 'mark_cohort', 'p_member uuid, p_cohort text, p_reason text', ARRAY['authenticated']);

-- Add a row whenever a reviewed function becomes callable. Keep roles explicit.
CREATE TEMP VIEW db03_functions AS
SELECT
  namespace.nspname::text AS schema_name,
  procedure.proname::text AS function_name,
  pg_catalog.pg_get_function_identity_arguments(procedure.oid) AS identity_arguments,
  procedure.oid AS function_oid,
  -- The body without comments, so a commented-out call doesn't satisfy a guard (DB-07 review L3).
  pg_catalog.regexp_replace(
    pg_catalog.regexp_replace(procedure.prosrc, '/\*([^*]|\*+[^*/])*\*+/', '', 'g'),
    '--[^
]*', '', 'g'
  ) AS code,
  procedure.proconfig,
  procedure.proacl,
  procedure.proowner
FROM pg_catalog.pg_proc AS procedure
JOIN pg_catalog.pg_namespace AS namespace ON namespace.oid = procedure.pronamespace
WHERE namespace.nspname IN ('api', 'admin_api', 'private')
  AND procedure.prokind = 'f';

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM db03_functions AS function_row
    WHERE function_row.schema_name IN ('api', 'admin_api')
      AND NOT EXISTS (
        SELECT 1
        FROM db03_function_allowlist AS allowed
        WHERE allowed.schema_name = function_row.schema_name
          AND allowed.function_name = function_row.function_name
          AND allowed.identity_arguments = function_row.identity_arguments
      )
  ),
  'every function in an exposed schema is allowlisted'
);

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM db03_function_allowlist AS allowed
    WHERE NOT EXISTS (
      SELECT 1
      FROM db03_functions AS function_row
      WHERE function_row.schema_name = allowed.schema_name
        AND function_row.function_name = allowed.function_name
        AND function_row.identity_arguments = allowed.identity_arguments
    )
  ),
  'every allowlist entry names an existing function'
);

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM db03_functions AS function_row
    WHERE function_row.schema_name IN ('api', 'admin_api', 'private')
      AND NOT EXISTS (
        SELECT 1
        FROM pg_catalog.pg_options_to_table(function_row.proconfig) AS option
        WHERE option.option_name = 'search_path'
          AND trim(both '"' from option.option_value) = ''
      )
  ),
  'every api, admin_api and private function has an empty search_path'
);

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM db03_functions AS function_row
    CROSS JOIN (VALUES ('anon'), ('authenticated'), ('service_role')) AS role_name(name)
    LEFT JOIN db03_function_allowlist AS allowed
      ON allowed.schema_name = function_row.schema_name
      AND allowed.function_name = function_row.function_name
      AND allowed.identity_arguments = function_row.identity_arguments
    WHERE has_function_privilege(role_name.name, function_row.function_oid, 'EXECUTE')
      IS DISTINCT FROM coalesce(role_name.name = ANY(allowed.allowed_roles), false)
  ),
  'function EXECUTE grants match the explicit role allowlist'
);

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM db03_functions AS function_row
    CROSS JOIN LATERAL aclexplode(
      coalesce(function_row.proacl, acldefault('f'::"char", function_row.proowner))
    ) AS privilege
    WHERE privilege.grantee = 0
      AND privilege.privilege_type = 'EXECUTE'
  ),
  'no project function is executable by PUBLIC'
);

-- DB-19 (EC-72): every function guests can call goes through the edge function's check, so the
-- public key alone can't reach it. Exemptions are named here with their reason.
CREATE TEMP TABLE db03_edge_exempt (
  schema_name text NOT NULL,
  function_name text NOT NULL,
  identity_arguments text NOT NULL,
  reason text NOT NULL,
  PRIMARY KEY (schema_name, function_name, identity_arguments)
) ON COMMIT DROP;

INSERT INTO db03_edge_exempt (schema_name, function_name, identity_arguments, reason)
VALUES ('api', 'get_app_config', '', 'DB-05: read by the app at start-up, before sign-in, directly from Supabase');

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM db03_functions AS function_row
    WHERE function_row.schema_name IN ('api', 'admin_api')
      AND has_function_privilege('anon', function_row.function_oid, 'EXECUTE')
      AND function_row.code !~ 'private\.require_edge(_or_member)?\(\)'
      AND NOT EXISTS (
        SELECT 1
        FROM db03_edge_exempt AS exempt
        WHERE exempt.schema_name = function_row.schema_name
          AND exempt.function_name = function_row.function_name
          AND exempt.identity_arguments = function_row.identity_arguments
      )
  ),
  'every function guests can call checks the edge function''s key'
);

-- DB-11 review M3: every function signed-in members can call applies the full member check
-- (live session, profile, active, current rules), so a banned login, a login without a profile
-- or a member on old rules can't slip in. Exemptions are named with their reason.
CREATE TEMP TABLE db03_member_exempt (
  schema_name text NOT NULL,
  function_name text NOT NULL,
  identity_arguments text NOT NULL,
  reason text NOT NULL,
  PRIMARY KEY (schema_name, function_name, identity_arguments)
) ON COMMIT DROP;

INSERT INTO db03_member_exempt (schema_name, function_name, identity_arguments, reason)
VALUES
  ('api', 'get_app_config', '', 'DB-05: settings, read before sign-in'),
  (
    'api',
    'create_profile',
    'p_username text, p_display_name text, p_dob date, p_invite_code text, p_rules_version integer, p_account_type text, p_interests text[]',
    'DB-11: makes the profile, so there is no member yet; checks the session itself'
  ),
  ('api', 'accept_rules', 'p_rules_version integer', 'DB-11: the way out of "rules"; checks session, profile and status itself'),
  ('api', 'register_device', 'p_install_id uuid', 'DB-13: the way out of "device required"; checks session, profile and status itself'),
  ('api', 'log_out_all_devices', '', 'DB-13: takes access away, so a live session is enough');

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM db03_functions AS function_row
    WHERE function_row.schema_name = 'api'
      AND has_function_privilege('authenticated', function_row.function_oid, 'EXECUTE')
      AND function_row.code !~ 'private\.require_(member|edge_or_member)\(\)'
      AND NOT EXISTS (
        SELECT 1
        FROM db03_member_exempt AS exempt
        WHERE exempt.schema_name = function_row.schema_name
          AND exempt.function_name = function_row.function_name
          AND exempt.identity_arguments = function_row.identity_arguments
      )
  ),
  'every function members can call applies the member check'
);

-- DB-07: every admin_api function a signed-in login can call is a staff function: it applies the
-- staff check (staff role, aal2, TOTP within 12 hours), which also writes the audit log. Staff
-- logins are never members, so these don't use the member check.
SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM db03_functions AS function_row
    WHERE function_row.schema_name = 'admin_api'
      AND has_function_privilege('authenticated', function_row.function_oid, 'EXECUTE')
      AND function_row.code !~ 'private\.require_staff\('
  ),
  'every admin_api function signed-in logins can call applies the staff check'
);

-- DB-16 review M1: admin_api is for staff (require_staff and its audit row, DB-07). The only admin_api
-- functions the service key may run are these, called by server code, each with its reason.
CREATE TEMP TABLE db03_service_key_functions (
  function_name text NOT NULL,
  identity_arguments text NOT NULL,
  reason text NOT NULL,
  PRIMARY KEY (function_name, identity_arguments)
) ON COMMIT DROP;

INSERT INTO db03_service_key_functions (function_name, identity_arguments, reason)
VALUES
  ('add_beta_testers', 'p_phones text[]', 'DB-16: the founder tester-list script'),
  ('remove_beta_testers', 'p_phones text[]', 'DB-16: the founder tester-list script'),
  ('sms_allowed', 'p_phone text', 'DB-16: request-code and send-sms ask whether a code may go to a number'),
  ('claim_pushes', 'p_limit integer', 'DB-44: the jobs function takes pushes to send'),
  ('finish_pushes', 'p_messages bigint[]', 'DB-44: the jobs function confirms pushes sent'),
  ('remove_push_tokens', 'p_tokens text[]', 'DB-44: push_receipts removes dead tokens'),
  ('claim_founder_alerts', 'p_limit integer', 'DB-44: the jobs function takes safety alerts to send'),
  ('finish_founder_alerts', 'p_messages bigint[]', 'DB-44: the jobs function confirms safety alerts sent'),
  ('change_phone', 'p_member uuid, p_new_phone text', 'DB-13: check-code applies a phone change after both codes'),
  ('claim_emails', 'p_limit integer', 'DB-13: the jobs function takes emails to send'),
  ('sign_in_gate', 'p_member uuid, p_install_id uuid', 'DB-59: check-code asks whether a dormant account needs the recovery email'),
  ('verify_sign_in_email_code', 'p_member uuid, p_check uuid, p_install_id uuid, p_code text', 'DB-59: check-code checks the recovery-email code'),
  ('finish_emails', 'p_messages bigint[]', 'DB-13: the jobs function confirms emails sent'),
  ('confirm_recovery_email_change', 'p_member uuid, p_change uuid', 'DB-13: check-code applies a recovery-email replacement after a fresh code');

SELECT ok(
  NOT EXISTS (
    SELECT 1
    FROM db03_functions AS function_row
    WHERE function_row.schema_name = 'admin_api'
      AND has_function_privilege('service_role', function_row.function_oid, 'EXECUTE')
      AND NOT EXISTS (
        SELECT 1 FROM db03_service_key_functions AS listed
        WHERE listed.function_name = function_row.function_name
          AND listed.identity_arguments = function_row.identity_arguments
      )
  ),
  'the service key runs only the named server-side admin_api functions'
);

SELECT * FROM finish();
ROLLBACK;