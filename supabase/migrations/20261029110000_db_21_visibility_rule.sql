-- DB-21, part 2: the visibility rule (system architecture §7.1, AD-14, AD-29; contracts.md §2).
-- private.can_view(viewer, post) is the one answer to "may this person see this post?": every
-- read of a post (Tolu's place reads, feeds and search; Isaac's pins and photo signer) asks it,
-- or reads the public projection, which holds only what a guest may see. post_audience is the
-- snapshot a list or picked post was shared with (taken at publish by DB-26); post_audience_pending
-- holds people waiting for a widening (DB-27) and grants nothing.
--
-- No posts policy wrapper (RV3-14). posts is closed to the API roles (DB-31), so no row level
-- security policy ever calls the rule, and can_view reads the post row itself from its ID: a
-- caller can't hand it made-up values to ask "would X's post be visible to me?". Isaac's call,
-- 2026-10-22; AD-03's "reads run under RLS" no longer describes the repo, flagged for Tolu.
-- Drafted by Junior for Isaac, 2026-10-22.
BEGIN;

-- Who a list or picked post was shared with (AD-14). A row grants nothing on its own: can_view
-- also needs the two to be friends still and the row to match the post's current audience, and
-- a follow ending deletes the rows between the two (follows_ended below). Deleting the list ends
-- access to every post shared with it (EC-92), through the cascade.
CREATE TABLE app.post_audience (
  post_id uuid NOT NULL REFERENCES app.posts (id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  -- The list this person came from; empty for picks. Lets a list edit remove exactly them.
  source_list_id uuid REFERENCES app.audience_lists (id) ON DELETE CASCADE,
  PRIMARY KEY (post_id, member_id)
);
CREATE INDEX post_audience_member_idx ON app.post_audience (member_id, post_id);
CREATE INDEX post_audience_list_idx ON app.post_audience (source_list_id, member_id) WHERE source_list_id IS NOT NULL;

-- People who join a list or picked post's audience when a widening applies (F-07, RV3-13).
-- Grants nothing: can_view never reads it.
CREATE TABLE app.post_audience_pending (
  post_id uuid NOT NULL REFERENCES app.posts (id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  PRIMARY KEY (post_id, member_id)
);
CREATE INDEX post_audience_pending_member_idx ON app.post_audience_pending (member_id);

-- Only the author's unblocked friends go in a snapshot (FR-AUD-03), and only from the author's
-- own lists. The follow rows are locked first (RV3-04): an unfollow or block deleting them waits
-- for this transaction, and its clean-up then sees this row; if it came first, the check fails.
CREATE FUNCTION private.post_audience_check()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_author uuid;
BEGIN
  SELECT post.author_id INTO v_author FROM app.posts AS post WHERE post.id = NEW.post_id;
  PERFORM 1 FROM app.follows AS follow
  WHERE (follow.follower_id = v_author AND follow.followed_id = NEW.member_id)
     OR (follow.follower_id = NEW.member_id AND follow.followed_id = v_author)
  FOR KEY SHARE;
  IF NEW.member_id = v_author
    OR NOT private.is_friend(v_author, NEW.member_id)
    OR private.is_blocked(v_author, NEW.member_id)
  THEN
    RAISE EXCEPTION 'a post''s audience holds only the author''s friends' USING ERRCODE = '23514';
  END IF;
  IF NEW.source_list_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM app.audience_lists AS list WHERE list.id = NEW.source_list_id AND list.owner_id = v_author
  ) THEN
    RAISE EXCEPTION 'a post''s audience comes only from the author''s own lists' USING ERRCODE = '23514';
  END IF;
  -- The member's place on the list is locked too (NOW-SF-065): a removal at the same moment waits,
  -- and its clean-up then deletes this row; if it came first, the check fails.
  IF NEW.source_list_id IS NOT NULL THEN
    PERFORM 1 FROM app.audience_list_members AS list_member
    WHERE list_member.list_id = NEW.source_list_id AND list_member.member_id = NEW.member_id
    FOR KEY SHARE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'a post''s audience from a list holds only people on that list' USING ERRCODE = '23514';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER post_audience_check
BEFORE INSERT OR UPDATE ON app.post_audience
FOR EACH ROW EXECUTE FUNCTION private.post_audience_check();

-- Someone taken off a list loses every post shared with that list at once, old ones included
-- (FR-AUD-04). The function that removes them (DB-25) writes the revocation log, so a replay
-- of list_member_removed deletes the list row and this trigger does the rest.
CREATE FUNCTION private.list_member_removed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  DELETE FROM app.post_audience AS audience
  WHERE audience.source_list_id = OLD.list_id AND audience.member_id = OLD.member_id;
  RETURN NULL;
END;
$function$;

CREATE TRIGGER audience_list_members_removed
AFTER DELETE ON app.audience_list_members
FOR EACH ROW EXECUTE FUNCTION private.list_member_removed();

-- Any follow ending ends the friendship, so every snapshot and waiting row between the two goes
-- with it, both ways (FR-AUD-04, NOW-SF-064): unfollow, remove follower, block, account purge and
-- the revocation replay alike. Without this, a row a clean-up missed would open the old posts
-- again the day the two follow each other back.
CREATE FUNCTION private.follow_ended()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  DELETE FROM app.post_audience AS audience
  USING app.posts AS post
  WHERE post.id = audience.post_id
    AND ((post.author_id = OLD.follower_id AND audience.member_id = OLD.followed_id)
      OR (post.author_id = OLD.followed_id AND audience.member_id = OLD.follower_id));
  DELETE FROM app.post_audience_pending AS pending
  USING app.posts AS post
  WHERE post.id = pending.post_id
    AND ((post.author_id = OLD.follower_id AND pending.member_id = OLD.followed_id)
      OR (post.author_id = OLD.followed_id AND pending.member_id = OLD.follower_id));
  RETURN NULL;
END;
$function$;

CREATE TRIGGER follows_ended
AFTER DELETE ON app.follows
FOR EACH ROW EXECUTE FUNCTION private.follow_ended();

-- THE visibility rule, exactly system architecture §7.1. p_viewer is null for a guest. False,
-- never null, for a missing post. The viewer's own account state is the caller's check
-- (require_member); a viewer ID that isn't a member is treated like a guest who is signed in.
-- Owner only: it takes any member ID, so exposing it would answer questions about others.
CREATE FUNCTION private.can_view(p_viewer uuid, p_post uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT COALESCE((
    SELECT CASE
      -- 1. The author sees their own post in every state but deleted.
      WHEN p_viewer = post.author_id THEN post.status <> 'deleted'
      -- 2. Everyone else: live, by an active author...
      WHEN post.status <> 'live' OR author.status <> 'active' THEN false
      -- A guest sees only the public projection.
      WHEN p_viewer IS NULL THEN
        post.audience = 'public' AND NOT author.is_private AND place.status IN ('live', 'closed')
      -- ...neither has blocked the other, the place is one the viewer can see...
      WHEN private.is_blocked(p_viewer, post.author_id) THEN false
      WHEN NOT private.place_visible(post.place_id, p_viewer) THEN false
      -- ...and the audience lets them in.
      WHEN post.audience = 'public' THEN NOT author.is_private OR private.is_follower(p_viewer, post.author_id)
      WHEN post.audience = 'friends' THEN private.is_friend(p_viewer, post.author_id)
      WHEN post.audience IN ('list', 'picked') THEN
        private.is_friend(p_viewer, post.author_id)
        AND EXISTS (
          SELECT 1 FROM app.post_audience AS audience
          WHERE audience.post_id = post.id AND audience.member_id = p_viewer
            -- Only rows for the post's current audience count (NOW-SF-066): a list post's from its
            -- list, a picked post's from no list, so rows left from an earlier audience open nothing.
            AND CASE WHEN post.audience = 'list' THEN audience.source_list_id = post.list_id
                     ELSE audience.source_list_id IS NULL END
        )
      ELSE false
    END
    FROM app.posts AS post
    JOIN app.members AS author ON author.id = post.author_id
    JOIN app.places AS place ON place.id = post.place_id
    WHERE post.id = p_post
  ), false);
$function$;

-- The public projection (P6): live public posts by public, active accounts at live or closed
-- places, which is what can_view shows a guest. Guests and every shared surface (Near you, the
-- weekend strip, guest search, pins, share pages) read only this; a signed-in reader still
-- removes blocked authors itself (private.is_blocked). The rule is written inline, not through
-- can_view, so a query walks posts_public_idx newest first and stops early (EC-77); the DB-21
-- tests check it against can_view for every post. Exact times, pending text and the client ID
-- are left out, so no reader can return them by mistake (RV3-22). Not readable by the API roles.
CREATE VIEW private.public_posts WITH (security_invoker = true) AS
SELECT
  post.id,
  post.author_id,
  post.place_id,
  post.text,
  post.tags,
  post.published_on,
  post.day_rank,
  post.visited_month,
  post.comments_off
FROM app.posts AS post
JOIN app.members AS author ON author.id = post.author_id
JOIN app.places AS place ON place.id = post.place_id
WHERE post.status = 'live'
  AND post.audience = 'public'
  AND author.status = 'active'
  AND NOT author.is_private
  AND place.status IN ('live', 'closed');

CREATE INDEX posts_public_idx ON app.posts (place_id, published_on DESC, day_rank DESC)
WHERE status = 'live' AND audience = 'public';

-- DB-31's guard, replaced so deleting a list works when one of its posts was removed or deleted
-- (NOW-SF-075): the cascade empties list_id and pending_list_id on every post, and the guard
-- refused that change, rolling back the whole delete (EC-92). Only emptying them is allowed.
CREATE OR REPLACE FUNCTION private.posts_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_rest app.posts;
BEGIN
  IF OLD.status IN ('removed', 'deleted') THEN
    v_rest := NEW;
    v_rest.publish_at := OLD.publish_at;
    v_rest.created_at := OLD.created_at;
    v_rest.place_id := OLD.place_id;
    IF NEW.list_id IS NULL THEN v_rest.list_id := OLD.list_id; END IF;
    IF NEW.pending_list_id IS NULL THEN v_rest.pending_list_id := OLD.pending_list_id; END IF;
    IF v_rest IS DISTINCT FROM OLD THEN
      RAISE EXCEPTION 'a removed or deleted post stays that way' USING ERRCODE = '23514';
    END IF;
  END IF;
  IF OLD.published_on IS NOT NULL
    AND (NEW.published_on IS DISTINCT FROM OLD.published_on OR NEW.day_rank IS DISTINCT FROM OLD.day_rank)
  THEN
    RAISE EXCEPTION 'a published post keeps its date and rank' USING ERRCODE = '23514';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.author_id IS DISTINCT FROM OLD.author_id
    OR NEW.client_id IS DISTINCT FROM OLD.client_id
  THEN
    RAISE EXCEPTION 'a post''s ID, author and client ID never change' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$function$;

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['post_audience', 'post_audience_pending'] LOOP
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

REVOKE ALL ON TABLE private.public_posts FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION
  private.post_audience_check(),
  private.list_member_removed(),
  private.follow_ended(),
  private.can_view(uuid, uuid)
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
