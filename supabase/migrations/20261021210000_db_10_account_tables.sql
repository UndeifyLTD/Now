-- DB-10: account tables (system architecture §4.2; data model; contracts.md §3).
-- members, member_private, invites, age_refusals and beta_testers, each closed to the API roles:
-- the app reaches them only through api functions (AD-02), which apply the row rules.
-- Draft by Junior for Tolu's review, 2026-10-21; security review findings folded in.
BEGIN;

-- Text that others see (display name, home city, bio, and push text built from them): trimmed,
-- NFC-normalised, and free of control, zero-width and direction-override characters, so nobody
-- can fake a "NOW team" label, reverse text or make a push look like a system message.
-- p_allow_newlines lets a bio have line breaks.
CREATE FUNCTION private.is_clean_text(p_text text, p_allow_newlines boolean)
RETURNS boolean
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT p_text IS NULL OR (
    p_text = pg_catalog.btrim(p_text)
    AND pg_catalog.length(p_text) > 0
    AND p_text IS NFC NORMALIZED
    AND p_text !~ '[\u0001-\u0009\u000B-\u001F\u007F-\u009F​-‏‪-‮⁠-⁩﻿]'
    AND (p_allow_newlines OR p_text !~ '\n')
  );
$function$;

-- A member is a Supabase Auth login that has made a profile. The member ID is the login's ID,
-- so require_session's caller is the member. Deleting the login while the member row exists is
-- refused: an account goes through NOW's deletion and purge (DB-14), which logs every removal,
-- never straight through Supabase Auth (runbook: never delete or ban users in the dashboard).
-- The phone number and any recovery email stay in auth.users and are never returned by the API
-- (FR-AUTH-15). created_at is an exact time for internal use; the API shows the date only.
CREATE TABLE app.members (
  id uuid PRIMARY KEY REFERENCES auth.users (id) ON DELETE NO ACTION,
  -- FR-PROF-01: letters, numbers, dot and underscore; plain ASCII only; stored in lower case, so
  -- uniqueness ignores case. No leading, trailing or double dots. Reserved words and look-alikes
  -- of reserved or team names are DB-11's job.
  username text NOT NULL UNIQUE CHECK (
    username ~ '^[a-z0-9_](?:[a-z0-9_]|\.(?!\.))*[a-z0-9_]$'
    AND pg_catalog.length(username) BETWEEN 2 AND 30
  ),
  display_name text CHECK (
    pg_catalog.length(display_name) BETWEEN 1 AND 80 AND private.is_clean_text(display_name, false)
  ),
  photo_id uuid, -- the photos table comes with DB-50, which adds the foreign key
  bio text CHECK (pg_catalog.length(bio) <= 160 AND private.is_clean_text(bio, true)),
  home_city text CHECK (
    pg_catalog.length(home_city) BETWEEN 1 AND 60 AND private.is_clean_text(home_city, false)
  ),
  -- Set at sign-up by create_profile (account type), changed afterwards only by Isaac's
  -- set_private (contracts.md §3).
  is_private boolean NOT NULL DEFAULT false,
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'pending_deletion', 'banned')),
  -- The NOW team badge (FR-TEAM) and the cohort every measure leaves out always agree.
  is_team boolean NOT NULL DEFAULT false,
  cohort text NOT NULL DEFAULT 'member' CHECK (cohort IN ('member', 'founding_poster', 'team')),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  username_changed_at timestamptz,
  CONSTRAINT members_team_badge_matches_cohort CHECK (is_team = (cohort = 'team'))
);

-- Owner and staff, column by column: the owner may see their own rules version, home area,
-- time zone, interests, strikes and restrictions. legal_hold is staff only and never returned to
-- the member (NFR-PRIV-04: a member is told of a legal request only when the law allows).
-- Sanctions are written only through apply_sanction (contracts.md §3).
CREATE TABLE app.member_private (
  member_id uuid PRIMARY KEY REFERENCES app.members (id) ON DELETE CASCADE,
  -- Only "18 or over" is kept; the date of birth is checked and thrown away (DB-11). Nobody
  -- under 18 gets a row, so the flag can only be true.
  is_18_plus boolean NOT NULL CHECK (is_18_plus),
  -- The community rules version the member accepted (FR-AUTH-10). require_member requires it to
  -- equal app_config.rules_version; a trigger refuses a version that doesn't exist yet.
  rules_version integer NOT NULL CHECK (rules_version >= 1),
  home_area_id uuid, -- areas come with the place tables, which add the foreign key
  time_zone text NOT NULL DEFAULT 'Africa/Lagos' CHECK (time_zone ~ '^[A-Za-z]+(/[A-Za-z0-9_+-]+){1,2}$'),
  -- FR-PROF-09's six interests.
  interests text[] NOT NULL DEFAULT '{}' CHECK (
    pg_catalog.array_position(interests, NULL) IS NULL
    AND interests <@ ARRAY['eat', 'drinks', 'cafes', 'go_out', 'outdoors', 'free_or_cheap']
  ),
  strikes integer NOT NULL DEFAULT 0 CHECK (strikes >= 0),
  posting_paused_until timestamptz,
  rating_restricted_until timestamptz,
  legal_hold boolean NOT NULL DEFAULT false -- staff only
);

CREATE FUNCTION private.member_private_rules_version_exists()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF NEW.rules_version > (
    SELECT (config.value #>> '{}')::integer FROM app.app_config AS config WHERE config.key = 'rules_version'
  ) THEN
    RAISE EXCEPTION 'member_private: rules version % does not exist yet', NEW.rules_version
      USING ERRCODE = 'check_violation';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER member_private_rules_version_exists
  BEFORE INSERT OR UPDATE OF rules_version ON app.member_private
  FOR EACH ROW EXECUTE FUNCTION private.member_private_rules_version_exists();

-- Invite links and QR codes (FR-PROF-08; create_invite comes with DB-16). The ID is what
-- revocation_log records when an invite is revoked (invite_revoked [invite]). The code is a
-- bearer token: DB-16 makes it from random bytes, redemption is rate-limited and fails the same
-- way for every bad code. An invite is unused while used_at IS NULL, it isn't revoked and it
-- hasn't expired; used_at stays when a purged member's ID is cleared, so a code is never reused
-- and the referral count survives. The inviter is the invite group moderators see (FR-TEAM-04);
-- DB-14 revokes a member's unused invites when they ask to delete their account.
CREATE TABLE app.invites (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  code text NOT NULL UNIQUE CHECK (code ~ '^[A-Za-z0-9]{12,32}$'),
  inviter_id uuid REFERENCES app.members (id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  expires_at timestamptz NOT NULL,
  revoked boolean NOT NULL DEFAULT false,
  used_by uuid UNIQUE REFERENCES app.members (id) ON DELETE SET NULL,
  used_at timestamptz,
  CHECK (expires_at > created_at),
  CHECK (used_by IS NULL OR used_at IS NOT NULL)
);
CREATE INDEX invites_inviter_idx ON app.invites (inviter_id);

-- Under-18 refusals, remembered 30 days as a keyed hash of the sign-in identity (the phone
-- number in the beta), so the clean-up of logins without a profile doesn't erase them (RV3-18).
-- The hash is an HMAC with the FND-11 key over the normalised number, made by one helper
-- (DB-11); this table can only check its shape.
CREATE TABLE app.age_refusals (
  identity_hmac text PRIMARY KEY CHECK (identity_hmac ~ '^[0-9a-f]{64}$'),
  refused_until timestamptz NOT NULL
);
CREATE INDEX age_refusals_refused_until_idx ON app.age_refusals (refused_until);

-- The beta tester list (EC-125): keyed hashes (as above) of testers' numbers, never the numbers.
-- Filled by a founder-run script and checked by send-sms (DB-16); nothing answers differently
-- for a tester.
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

REVOKE ALL ON FUNCTION
  private.is_clean_text(text, boolean),
  private.member_private_rules_version_exists()
FROM PUBLIC, anon, authenticated, service_role;

-- The current community rules version (FR-AUTH-10). A member whose accepted version is lower
-- must accept the new rules before anything else (require_member).
INSERT INTO app.app_config (key, value) VALUES ('rules_version', '1'::jsonb)
ON CONFLICT (key) DO NOTHING;

COMMIT;
