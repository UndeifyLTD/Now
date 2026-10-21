-- DB-10: account tables (system architecture §4.2; data model; contracts.md §3).
-- members, member_private, invites, age_refusals and beta_testers, each closed to the API roles:
-- the app reaches them only through api functions (AD-02), which apply the row rules.
-- Draft by Junior for Tolu's review, 2026-10-21.
BEGIN;

-- A member is a Supabase Auth login that has made a profile. The member ID is the login's ID,
-- so require_session's caller is the member. Deleting the login while the member row exists is
-- refused: an account goes through NOW's deletion and purge (DB-14), which logs every removal,
-- never straight through Supabase Auth. The phone number and any recovery email stay in
-- auth.users and are never returned by the API (FR-AUTH-15).
CREATE TABLE app.members (
  id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE NO ACTION,
  -- FR-PROF-01: letters, numbers, dot and underscore; stored in lower case, so uniqueness
  -- ignores case. No leading, trailing or double dots. Reserved words are DB-11's job.
  username text NOT NULL UNIQUE CHECK (
    username ~ '^[a-z0-9_](?:[a-z0-9_]|\.(?!\.))*[a-z0-9_]$'
    AND pg_catalog.length(username) BETWEEN 2 AND 30
  ),
  display_name text CHECK (pg_catalog.length(display_name) BETWEEN 1 AND 80),
  photo_id uuid, -- the photos table comes with DB-50, which adds the foreign key
  bio text CHECK (pg_catalog.length(bio) <= 160),
  home_city text CHECK (pg_catalog.length(home_city) BETWEEN 1 AND 60),
  -- Written only by Isaac's set_private (contracts.md §3).
  is_private boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'pending_deletion', 'banned')),
  -- The NOW team badge (FR-TEAM). cohort keeps founding posters and the team out of every measure.
  is_team boolean NOT NULL DEFAULT false,
  cohort text NOT NULL DEFAULT 'member' CHECK (cohort IN ('member', 'founding_poster', 'team')),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  username_changed_at timestamptz
);

-- Owner and staff only. Sanctions are written only through apply_sanction (contracts.md §3).
CREATE TABLE app.member_private (
  member_id uuid PRIMARY KEY REFERENCES app.members (id) ON DELETE CASCADE,
  -- Only "18 or over" is kept; the date of birth is checked and thrown away (DB-11). Nobody
  -- under 18 gets a row, so the flag can only be true.
  is_18_plus boolean NOT NULL CHECK (is_18_plus),
  -- The community rules version the member accepted (FR-AUTH-10). require_member compares it
  -- with app_config.rules_version.
  rules_version integer NOT NULL CHECK (rules_version >= 1),
  home_area_id uuid, -- areas come with the place tables, which add the foreign key
  time_zone text NOT NULL DEFAULT 'Africa/Lagos' CHECK (pg_catalog.length(time_zone) BETWEEN 1 AND 64),
  interests text[] NOT NULL DEFAULT '{}' CHECK (pg_catalog.cardinality(interests) <= 20),
  strikes integer NOT NULL DEFAULT 0 CHECK (strikes >= 0),
  posting_paused_until timestamptz,
  rating_restricted_until timestamptz,
  legal_hold boolean NOT NULL DEFAULT false
);

-- Invite links and QR codes (FR-PROF-08; create_invite comes with DB-16). One use each; the
-- inviter is the invite group moderators see (FR-TEAM-04), and used_by gives the referral measure.
CREATE TABLE app.invites (
  code text PRIMARY KEY CHECK (code ~ '^[A-Za-z0-9_-]{8,32}$'),
  inviter_id uuid REFERENCES app.members (id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  expires_at timestamptz NOT NULL,
  revoked boolean NOT NULL DEFAULT false,
  used_by uuid UNIQUE REFERENCES app.members (id) ON DELETE SET NULL,
  used_at timestamptz,
  -- used_at stays when a purged member's ID is cleared, so the referral count survives.
  CHECK (used_by IS NULL OR used_at IS NOT NULL)
);
CREATE INDEX invites_inviter_idx ON app.invites (inviter_id);

-- Under-18 refusals, remembered 30 days as a keyed hash of the sign-in identity (the phone
-- number in the beta), so the clean-up of logins without a profile doesn't erase them (RV3-18).
CREATE TABLE app.age_refusals (
  identity_hmac text PRIMARY KEY CHECK (identity_hmac ~ '^[0-9a-f]{64}$'),
  refused_until timestamptz NOT NULL
);

-- The beta tester list (EC-125): keyed hashes of testers' numbers, never the numbers. Filled by
-- a founder-run script and checked by send-sms (DB-16); nothing answers differently for a tester.
CREATE TABLE app.beta_testers (
  phone_hmac text PRIMARY KEY CHECK (phone_hmac ~ '^[0-9a-f]{64}$'),
  added_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['members', 'member_private', 'invites', 'age_refusals', 'beta_testers'] LOOP
    EXECUTE pg_catalog.format('ALTER TABLE app.%I ENABLE ROW LEVEL SECURITY', v_table);
    EXECUTE pg_catalog.format(
      'CREATE POLICY %I ON app.%I FOR ALL TO anon, authenticated, service_role USING (false) WITH CHECK (false)',
      v_table || '_no_direct_api_access',
      v_table
    );
    EXECUTE pg_catalog.format(
      'REVOKE ALL ON TABLE app.%I FROM PUBLIC, anon, authenticated, service_role',
      v_table
    );
  END LOOP;
END;
$do$;

-- The current community rules version (FR-AUTH-10). A member whose member_private.rules_version
-- is lower must accept the new rules before anything else (require_member).
INSERT INTO app.app_config (key, value) VALUES ('rules_version', '1'::jsonb)
ON CONFLICT (key) DO NOTHING;

COMMIT;
