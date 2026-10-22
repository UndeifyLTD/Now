-- DB-20: social and list tables (system architecture §4.2, F-05 to F-07; following and friends;
-- contracts.md §3). follows, follow_requests, block_pairs, mutes, audience_lists and
-- audience_list_members, each closed to the API roles: the app reaches them only through api
-- functions (AD-02), which apply the row rules ("only the blocker sees a block", "lists are the
-- owner's only"); closed tables are the stricter form of those rules. Friends are never stored:
-- both follows existing is friendship (AD-26). The functions come with DB-21 to DB-25.
-- Drafted by Junior for Isaac, 2026-10-22.
BEGIN;

CREATE TABLE app.follows (
  follower_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  followed_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  PRIMARY KEY (follower_id, followed_id),
  CHECK (follower_id <> followed_id)
);
CREATE INDEX follows_followed_idx ON app.follows (followed_id, follower_id);

-- A request to follow a private account (FR-SOC-03). A row is a pending request; answering it
-- deletes the row (and an approval writes the follow), so no history of refusals is kept.
CREATE TABLE app.follow_requests (
  requester_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  target_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  PRIMARY KEY (requester_id, target_id),
  CHECK (requester_id <> target_id)
);
CREATE INDEX follow_requests_target_idx ON app.follow_requests (target_id);

-- A block is stored in both orders, so "is either blocked by the other" is one index lookup
-- (a_id = viewer, b_id = author). The blocker is part of the key: if both people block each
-- other, each block is its own pair of rows, and one person unblocking never lifts the other's
-- block. The mirror key makes the pairs whole: a row without its mirror can't be committed, and
-- deleting either row deletes its mirror.
CREATE TABLE app.block_pairs (
  a_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  b_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  blocker_id uuid NOT NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  PRIMARY KEY (a_id, b_id, blocker_id),
  CHECK (a_id <> b_id),
  CHECK (blocker_id IN (a_id, b_id)),
  CONSTRAINT block_pairs_mirror FOREIGN KEY (b_id, a_id, blocker_id)
    REFERENCES app.block_pairs (a_id, b_id, blocker_id)
    ON DELETE CASCADE
    DEFERRABLE INITIALLY DEFERRED
);
CREATE INDEX block_pairs_mirror_idx ON app.block_pairs (b_id, a_id, blocker_id);

-- Mute hides the muted member's posts everywhere for the muter (F-06).
CREATE TABLE app.mutes (
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  muted_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  PRIMARY KEY (member_id, muted_id),
  CHECK (member_id <> muted_id)
);
CREATE INDEX mutes_muted_idx ON app.mutes (muted_id);

-- Saved audience lists (FR-AUD-05; F-07). Name and members are the owner's only; viewers see
-- "shared with a list", never the name. Members must be the owner's friends: set_list_members
-- checks that under a lock on the follow rows (DB-25), and any follow ending removes them (DB-22).
CREATE TABLE app.audience_lists (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  name text NOT NULL CHECK (pg_catalog.length(name) BETWEEN 1 AND 40 AND private.is_clean_text(name, false)),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);
CREATE INDEX audience_lists_owner_idx ON app.audience_lists (owner_id);

CREATE TABLE app.audience_list_members (
  list_id uuid NOT NULL REFERENCES app.audience_lists (id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  PRIMARY KEY (list_id, member_id)
);
CREATE INDEX audience_list_members_member_idx ON app.audience_list_members (member_id);

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY[
    'follows', 'follow_requests', 'block_pairs', 'mutes', 'audience_lists', 'audience_list_members'
  ] LOOP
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

COMMIT;
