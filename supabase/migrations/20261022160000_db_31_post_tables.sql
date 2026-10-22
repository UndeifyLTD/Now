-- DB-31: post tables (system architecture §4.2; RV3-02; decision 0011; FR-POST-08, FR-AUD-08,
-- NFR-SEC-16, NFR-PRIV-11). posts, post_photos, likes, comments and the feed_items inbox, each
-- closed to the API roles: the app reaches them only through api functions (create_post DB-32,
-- publish DB-34, reads and edits DB-35, reactions DB-39, feeds DB-41). Drafted by Claude for
-- Tolu, 2026-10-22.
BEGIN;

-- A post. Random IDs only (NFR-SEC-16), never a sequence; kept until the author deletes it
-- (FR-AUD-08). Status (RV3-02):
--   scheduled, held   before the first publish: no date and no rank yet
--   live, hidden      after it (hidden = taken down by staff or the safety hide, pending a decision)
--   removed, deleted  final; a deleted post is erased 30 days after deleted_on (DB-35)
-- published_on (a Lagos date) and day_rank (random within the day) are set once, by the one
-- publish step (DB-34), and never change: they order every feed with no clock in it (AD-28).
-- publish_at and created_at are exact times kept only while needed, never returned (RV3-22).
-- Text is up to 500 characters (FR-POST-05; accepted by Tolu on Claude's recommendation, 2026-10-22); pending_text holds an
-- edit waiting for review (DB-35). The verdict and price live in ratings (DB-33).
CREATE TABLE app.posts (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  -- The app's own ID for the post, so a retry from the offline queue never posts twice.
  client_id uuid NOT NULL,
  -- No cascade: an account purge (DB-14) deletes posts on purpose, with their photos.
  author_id uuid NOT NULL REFERENCES app.members (id),
  place_id uuid NOT NULL REFERENCES app.places (id),
  text text CHECK (pg_catalog.length(text) BETWEEN 1 AND 500 AND private.is_clean_text(text, true)),
  pending_text text CHECK (pg_catalog.length(pending_text) BETWEEN 1 AND 500 AND private.is_clean_text(pending_text, true)),
  tags text[] NOT NULL DEFAULT '{}' CHECK (
    pg_catalog.cardinality(tags) <= 8
    AND pg_catalog.array_position(tags, NULL) IS NULL
    AND tags <@ ARRAY['chill', 'turn_up', 'date_spot', 'amapiano', 'dress_code', 'parking', 'noise', 'group_size']
  ),
  audience text NOT NULL CHECK (audience IN ('public', 'friends', 'list', 'picked', 'only_me')),
  -- The list a list post went to. A deleted list leaves this empty; the snapshot rows decide
  -- who still sees the post (AD-14). That the list is the author's is checked by create_post.
  list_id uuid REFERENCES app.audience_lists (id) ON DELETE SET NULL,
  -- A widening that waits for the post timer (F-07, DB-27).
  pending_audience text CHECK (pending_audience IN ('public', 'friends', 'list', 'picked', 'only_me')),
  pending_list_id uuid REFERENCES app.audience_lists (id) ON DELETE SET NULL,
  pending_at timestamptz,
  status text NOT NULL DEFAULT 'scheduled' CHECK (status IN ('scheduled', 'held', 'live', 'hidden', 'removed', 'deleted')),
  publish_at timestamptz NOT NULL,
  published_on date,
  day_rank integer CHECK (day_rank >= 0),
  -- A past visit (FR-POST-15): the first day of the month visited.
  visited_month date CHECK (EXTRACT(day FROM visited_month) = 1),
  comments_off boolean NOT NULL DEFAULT false,
  deleted_on date,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT posts_client_id_once UNIQUE (author_id, client_id),
  -- For feed_items' key, so an inbox row always carries the post's real author, date and rank.
  CONSTRAINT posts_feed_key UNIQUE (id, author_id, published_on, day_rank),
  CONSTRAINT posts_list_only_for_lists CHECK (list_id IS NULL OR audience = 'list'),
  CONSTRAINT posts_pending_list_only_for_lists CHECK (pending_list_id IS NULL OR pending_audience = 'list'),
  CONSTRAINT posts_pending_has_time CHECK ((pending_audience IS NULL) = (pending_at IS NULL)),
  -- RV3-02: no date before the first publish; a date and a rank once live or hidden.
  CONSTRAINT posts_date_follows_status CHECK (
    CASE
      WHEN status IN ('scheduled', 'held') THEN published_on IS NULL
      WHEN status IN ('live', 'hidden') THEN published_on IS NOT NULL
      ELSE true
    END
  ),
  CONSTRAINT posts_date_and_rank_together CHECK ((published_on IS NULL) = (day_rank IS NULL)),
  CONSTRAINT posts_deleted_on CHECK ((status = 'deleted') = (deleted_on IS NOT NULL))
);
CREATE INDEX posts_author_idx ON app.posts (author_id, published_on DESC, day_rank DESC);
CREATE INDEX posts_place_idx ON app.posts (place_id, published_on DESC, day_rank DESC);
CREATE INDEX posts_due_idx ON app.posts (publish_at) WHERE status = 'scheduled';
CREATE INDEX posts_deleted_idx ON app.posts (deleted_on) WHERE status = 'deleted';
CREATE INDEX posts_list_idx ON app.posts (list_id) WHERE list_id IS NOT NULL;

-- RV3-02 rules a check can't hold, because they compare a row with its earlier self:
-- removed and deleted are final, and nothing else about such a post changes except the cut of
-- its exact times to dates (RV3-22, DB-35) and its place when places merge (DB-48); a published
-- post keeps its date and rank for good, so hiding and keeping it can never move it in a feed; a
-- post's ID, author and client ID never change.
CREATE FUNCTION private.posts_guard()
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

CREATE TRIGGER posts_guard
BEFORE UPDATE ON app.posts
FOR EACH ROW EXECUTE FUNCTION private.posts_guard();

-- A post's 1-5 photos (FR-POST-01), in order, each with the phone's photo-location result
-- (decision 0011, FR-POST-20): only matches, far away or unknown, never a place or a time.
CREATE TABLE app.post_photos (
  post_id uuid NOT NULL REFERENCES app.posts (id) ON DELETE CASCADE,
  photo_id uuid NOT NULL UNIQUE REFERENCES app.photos (id) ON DELETE CASCADE,
  position smallint NOT NULL CHECK (position BETWEEN 1 AND 5),
  location_result text NOT NULL CHECK (location_result IN ('matches', 'far_away', 'unknown')),
  PRIMARY KEY (post_id, position)
);

-- A post shows only its author's own photos, so one member's photo can never reach another
-- member's audience. create_post (DB-32) claims each photo for the author through
-- private.verify_receipt; this holds it even if a later path forgets.
CREATE FUNCTION private.post_photo_is_authors()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM app.posts AS post
    JOIN app.photos AS photo ON photo.owner_id = post.author_id
    WHERE post.id = NEW.post_id AND photo.id = NEW.photo_id
  ) THEN
    RAISE EXCEPTION 'a post''s photos must be its author''s' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER post_photos_authors_own
BEFORE INSERT OR UPDATE OF post_id, photo_id ON app.post_photos
FOR EACH ROW EXECUTE FUNCTION private.post_photo_is_authors();

-- One like per member per post (DB-39). No time is kept: nothing needs one (NFR-PRIV-11).
CREATE TABLE app.likes (
  post_id uuid NOT NULL REFERENCES app.posts (id) ON DELETE CASCADE,
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  PRIMARY KEY (post_id, member_id)
);
CREATE INDEX likes_member_idx ON app.likes (member_id);

-- Comments (DB-39): up to 300 characters (accepted by Tolu, 2026-10-22), held for review when they
-- carry risky words (FR-POST-06), with pending_text for an edit waiting for review, as posts.
--   live, held      shown, or waiting for review before it is shown
--   hidden          taken down by staff or by a block (hide_comments_between, DB-57)
--   deleted         by its author or the post's author; final
-- created_at orders a post's comments and is never returned; DB-35's cut of exact times to
-- dates covers it too (RV3-22).
CREATE TABLE app.comments (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  post_id uuid NOT NULL REFERENCES app.posts (id) ON DELETE CASCADE,
  author_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  text text NOT NULL CHECK (pg_catalog.length(text) BETWEEN 1 AND 300 AND private.is_clean_text(text, true)),
  pending_text text CHECK (pg_catalog.length(pending_text) BETWEEN 1 AND 300 AND private.is_clean_text(pending_text, true)),
  status text NOT NULL DEFAULT 'live' CHECK (status IN ('live', 'held', 'hidden', 'deleted')),
  deleted_on date,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT comments_deleted_on CHECK ((status = 'deleted') = (deleted_on IS NOT NULL))
);
CREATE INDEX comments_post_idx ON app.comments (post_id, created_at);
CREATE INDEX comments_author_idx ON app.comments (author_id);

-- A deleted comment stays deleted, with its date.
CREATE FUNCTION private.comments_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF OLD.status = 'deleted' AND (NEW.status, NEW.deleted_on) IS DISTINCT FROM (OLD.status, OLD.deleted_on) THEN
    RAISE EXCEPTION 'a deleted comment stays deleted' USING ERRCODE = '23514';
  END IF;
  IF NEW.id IS DISTINCT FROM OLD.id OR NEW.post_id IS DISTINCT FROM OLD.post_id
    OR NEW.author_id IS DISTINCT FROM OLD.author_id
  THEN
    RAISE EXCEPTION 'a comment''s ID, post and author never change' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER comments_guard
BEFORE UPDATE ON app.comments
FOR EACH ROW EXECUTE FUNCTION private.comments_guard();

-- The Following inbox (AD-25, DB-41): candidates only, every one checked again on read (rule 6).
-- The publish step (DB-34) writes a row for each follower allowed to see the post; the newest 300
-- per member are kept. The key on (post_id, author_id, published_on, day_rank) means a row exists
-- only for a published post and always carries its real author (which an unfollow uses to clear
-- the inbox), date and rank (which order the feed, AD-28).
CREATE TABLE app.feed_items (
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  post_id uuid NOT NULL,
  author_id uuid NOT NULL,
  published_on date NOT NULL,
  day_rank integer NOT NULL CHECK (day_rank >= 0),
  PRIMARY KEY (member_id, post_id),
  FOREIGN KEY (post_id, author_id, published_on, day_rank)
    REFERENCES app.posts (id, author_id, published_on, day_rank) ON DELETE CASCADE,
  CHECK (member_id <> author_id)
);
CREATE INDEX feed_items_order_idx ON app.feed_items (member_id, published_on DESC, day_rank DESC, post_id);
CREATE INDEX feed_items_post_idx ON app.feed_items (post_id);
CREATE INDEX feed_items_author_idx ON app.feed_items (author_id, member_id);

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['posts', 'post_photos', 'likes', 'comments', 'feed_items'] LOOP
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

REVOKE ALL ON FUNCTION private.posts_guard() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.post_photo_is_authors() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION private.comments_guard() FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
