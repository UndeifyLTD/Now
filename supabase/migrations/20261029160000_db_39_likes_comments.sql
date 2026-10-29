-- DB-39: likes and comments (system architecture F-09; FR-FEED-03 to 05, FR-POST-06, EC-02).
-- Anyone who can see a live post can like it and comment, with the same guardrails as posts:
-- read-only mode, the comments switch, a posting pause, clean text of up to 300 characters, and
-- risky words holding the comment ("Your comment is being checked"). A commenter edits or deletes
-- their own comments; the poster deletes any comment on their post and turns comments off. On list
-- and picked posts, likes and comments are seen only by the author and the person who made them
-- (EC-02). A like counts in public ranking only if the post was public when it was liked (DB-45,
-- NOW-SF-168). Drafted by Claude for Tolu, 2026-10-29.
BEGIN;

-- Limits (proposed, Tolu to confirm): 120 likes and unlikes an hour; 30 comments, edits,
-- deletions and comments-off changes an hour; 600 reaction reads an hour.
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES
  ('likes', 120, 3600),
  ('comments', 30, 3600),
  ('reactions_read', 600, 3600)
ON CONFLICT (action) DO NOTHING;

-- The app's own ID for a comment, so a retry never comments twice (as client_id on posts).
-- Empty only for rows written outside the API (tests, seed data).
ALTER TABLE app.comments ADD COLUMN client_id uuid;
CREATE UNIQUE INDEX comments_client_idx ON app.comments (author_id, client_id) WHERE client_id IS NOT NULL;
CREATE INDEX comments_deleted_idx ON app.comments (deleted_on) WHERE status = 'deleted';

-- Whether a like or comment was made on a list or picked post. It stays private to the author and
-- the person who made it for good (EC-02), even if the post is widened later: someone who wrote
-- to a close-friends post never finds their words shown to everyone, and a like count never shows
-- how many people on a list liked it.
ALTER TABLE app.likes ADD COLUMN made_private boolean NOT NULL DEFAULT false;
ALTER TABLE app.comments ADD COLUMN made_private boolean NOT NULL DEFAULT false;

-- Whether a viewer is shown a comment, once the caller has checked they may see the post (EC-02):
-- a held comment only to its writer; a live one to its writer, and otherwise only from an active
-- account that neither the viewer nor the post's author has a block with (a comment written while
-- the author was blocking its writer, which the block's hide_comments_between couldn't see yet,
-- stays out of sight, NOW-SF-172), and on a list or picked post, or one made while the post was
-- list or picked, only to the post's author. p_viewer is null for a guest. reaction_summary
-- repeats this rule inline for its count; the two must match.
CREATE FUNCTION private.comment_shown(
  p_viewer uuid,
  p_writer uuid,
  p_status text,
  p_made_private boolean,
  p_post_author uuid,
  p_post_audience text
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT CASE
    WHEN p_status = 'held' THEN p_viewer IS NOT NULL AND p_viewer = p_writer
    WHEN p_status IS DISTINCT FROM 'live' THEN false
    WHEN p_viewer IS NOT NULL AND p_viewer = p_writer THEN true
    WHEN (p_made_private OR p_post_audience IN ('list', 'picked')) AND p_viewer IS DISTINCT FROM p_post_author THEN false
    WHEN NOT EXISTS (SELECT 1 FROM app.members AS writer WHERE writer.id = p_writer AND writer.status = 'active') THEN false
    WHEN private.is_blocked(p_writer, p_post_author) THEN false
    WHEN p_viewer IS NOT NULL AND private.is_blocked(p_viewer, p_writer) THEN false
    ELSE true
  END;
$function$;

-- A post's likes and comments as one viewer may see them (EC-02), for the feeds and
-- get_reactions: whether they liked it, how many likes from active accounts they have no block
-- with, and how many comments they are shown. On a list or picked post someone other than the
-- author gets no like count, and only their own comments are counted; after a widening, likes made
-- while it was list or picked are counted only for the author. Each count stops at 100 (the app
-- shows "99+"), so a post with thousands of reactions costs a feed page no more than a busy one
-- (NOW-SF-173); the checks are inline joins, not a function call per row. The caller has checked
-- the viewer may see the post.
CREATE FUNCTION private.reaction_summary(p_viewer uuid, p_post uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.jsonb_build_object(
    'liked', p_viewer IS NOT NULL AND EXISTS (
      SELECT 1 FROM app.likes AS liked WHERE liked.post_id = post.id AND liked.member_id = p_viewer
    ),
    'likes', CASE
      WHEN post.audience IN ('list', 'picked') AND p_viewer IS DISTINCT FROM post.author_id THEN NULL
      ELSE (
        SELECT pg_catalog.count(*)::integer FROM (
          SELECT 1
          FROM app.likes AS liked
          JOIN app.members AS liker ON liker.id = liked.member_id AND liker.status = 'active'
          WHERE liked.post_id = post.id
            AND (NOT liked.made_private OR p_viewer IS NOT DISTINCT FROM post.author_id)
            AND NOT EXISTS (
              SELECT 1 FROM app.block_pairs AS block WHERE block.a_id = p_viewer AND block.b_id = liked.member_id
            )
          LIMIT 100
        ) AS counted
      )
    END,
    'comments', (
      SELECT pg_catalog.count(*)::integer FROM (
        SELECT 1
        FROM app.comments AS comment
        JOIN app.members AS writer ON writer.id = comment.author_id
        WHERE comment.post_id = post.id
          AND comment.status = 'live'
          AND (
            comment.author_id = p_viewer
            OR (
              writer.status = 'active'
              AND (NOT (comment.made_private OR post.audience IN ('list', 'picked')) OR p_viewer = post.author_id)
              AND NOT EXISTS (
                SELECT 1 FROM app.block_pairs AS block
                WHERE block.a_id = comment.author_id AND (block.b_id = post.author_id OR block.b_id = p_viewer)
              )
            )
          )
        LIMIT 100
      ) AS counted
    )
  )
  FROM app.posts AS post
  WHERE post.id = p_post;
$function$;

-- DB-41's feed item, with each post's likes and comments as the viewer may see them ("reactions",
-- from reaction_summary). Otherwise unchanged.
-- One post as the feeds show it, dates only: the author's username, display name
-- and team badge (the app shows "NOW team · visited [month]" from is_team and visited_month); the
-- place; the post's own verdict and price, unless held for integrity review (FR-POST-16); its
-- small photo links in order, none until DB-50 (a missing link is left out, so the count of
-- photos says nothing). The caller has checked the viewer may see the post.
CREATE OR REPLACE FUNCTION private.feed_item(p_viewer uuid, p_post uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.jsonb_build_object(
    'id', post.id,
    'author', pg_catalog.jsonb_build_object(
      'username', author.username, 'display_name', author.display_name, 'is_team', author.is_team
    ),
    'place', pg_catalog.jsonb_build_object(
      'id', place.id, 'public_id', place.public_id, 'name', place.name, 'category', place.category_id
    ),
    'text', post.text,
    'tags', pg_catalog.to_jsonb(post.tags),
    'verdict', rating.verdict,
    'price_bucket', rating.price_bucket,
    'published_on', post.published_on,
    'visited_month', post.visited_month,
    'comments_off', post.comments_off,
    'photos', COALESCE((
      SELECT pg_catalog.jsonb_agg(signed.url ORDER BY signed.position)
      FROM (
        SELECT photo.position, private.sign_photo_url(p_viewer, photo.photo_id, 's') AS url
        FROM app.post_photos AS photo
        WHERE photo.post_id = post.id
      ) AS signed
      WHERE signed.url IS NOT NULL
    ), '[]'::jsonb),
    'reactions', private.reaction_summary(p_viewer, post.id)
  )
  FROM app.posts AS post
  JOIN app.members AS author ON author.id = post.author_id
  JOIN app.places AS place ON place.id = post.place_id
  LEFT JOIN app.ratings AS rating
    ON rating.source = 'post' AND rating.source_id = post.id AND rating.status IN ('pending', 'active', 'superseded')
  WHERE post.id = p_post;
$function$;

-- The checks every reaction write shares once it has its member: false while the app is read-only
-- (the caller answers read_only), otherwise the action's rate limit is counted and it is true.
CREATE FUNCTION private.reactions_open(p_member uuid, p_action text)
RETURNS boolean
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN false;
  END IF;
  PERFORM private.check_rate(p_member::text, p_action);
  RETURN true;
END;
$function$;

-- Likes a live post the member can see (FR-FEED-03). Liking twice is the same as once. The post row
-- is locked while the like is written, so an audience change waits and counts_in_public and
-- made_private record the audience at the moment of the like: public by a public account counts
-- in public (NOW-SF-168); list or picked stays private for good (EC-02). The author's row is
-- locked too, so going private at the same moment waits (NOW-SF-175). The author is told
-- (notify skips their own like, blocked pairs and a repeat within 24 hours).
-- {"status": "liked" | "read_only"}.
CREATE FUNCTION api.like(p_post uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_post record;
  v_added boolean;
BEGIN
  IF NOT private.reactions_open(v_member, 'likes') THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  IF p_post IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  SELECT post.id, post.author_id, post.status, post.audience = 'public' AND NOT author.is_private AS is_public,
         post.audience IN ('list', 'picked') AS is_private
  INTO v_post
  FROM app.posts AS post
  JOIN app.members AS author ON author.id = post.author_id
  WHERE post.id = p_post
  FOR SHARE OF post, author;
  IF v_post.id IS NULL OR v_post.status <> 'live' OR NOT private.can_view(v_member, p_post) THEN
    PERFORM private.not_found();
  END IF;

  INSERT INTO app.likes (post_id, member_id, counts_in_public, made_private)
  VALUES (p_post, v_member, v_post.is_public, v_post.is_private)
  ON CONFLICT (post_id, member_id) DO NOTHING
  RETURNING true INTO v_added;
  IF v_added THEN
    PERFORM private.notify(v_post.author_id, 'like', p_post, v_member);
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'liked');
END;
$function$;

-- Takes a like back; one not given is the same. Works whether or not the member can still see the
-- post. {"status": "unliked" | "read_only"}.
CREATE FUNCTION api.unlike(p_post uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
BEGIN
  IF NOT private.reactions_open(v_member, 'likes') THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  IF p_post IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  DELETE FROM app.likes WHERE post_id = p_post AND member_id = v_member;
  RETURN pg_catalog.jsonb_build_object('status', 'unliked');
END;
$function$;

-- Comments on a live post the member can see (FR-FEED-03). p_client_id is the app's own ID, so a
-- retry returns the first comment with "duplicate": true. Risky words hold it for review
-- (FR-POST-06); a live comment tells the post's author. Returns {"status": "live" | "held",
-- "comment"}; other answers: read_only, comments_paused (the founders' comments switch is off),
-- posting_paused (with posting_paused_until, a date), comments_off (the poster turned them off),
-- text_invalid. A post the member can't see is "not found"; anything missing is "bad request".
CREATE FUNCTION api.comment(p_post uuid, p_client_id uuid, p_text text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_text text := NULLIF(pg_catalog.btrim(p_text), '');
  v_existing app.comments%ROWTYPE;
  v_paused_until timestamptz;
  v_post record;
  v_status text;
  v_comment uuid;
BEGIN
  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  IF (api.get_app_config() ->> 'comments_enabled') IS DISTINCT FROM 'true' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'comments_paused');
  END IF;
  PERFORM private.check_rate(v_member::text, 'comments');
  IF p_post IS NULL OR p_client_id IS NULL THEN
    PERFORM private.bad_request();
  END IF;

  -- A retry of a comment already made answers as the first call did.
  SELECT * INTO v_existing FROM app.comments WHERE author_id = v_member AND client_id = p_client_id;
  IF FOUND THEN
    RETURN pg_catalog.jsonb_build_object(
      'status', CASE WHEN v_existing.status = 'held' THEN 'held' ELSE 'live' END, 'comment', v_existing.id, 'duplicate', true
    );
  END IF;

  SELECT details.posting_paused_until INTO v_paused_until
  FROM app.member_private AS details WHERE details.member_id = v_member;
  IF v_paused_until > pg_catalog.now() THEN
    RETURN pg_catalog.jsonb_build_object('status', 'posting_paused', 'posting_paused_until', private.lagos_date(v_paused_until));
  END IF;

  SELECT post.id, post.author_id, post.status, post.comments_off, post.audience IN ('list', 'picked') AS is_private
  INTO v_post
  FROM app.posts AS post WHERE post.id = p_post FOR SHARE;
  IF v_post.id IS NULL OR v_post.status <> 'live' OR NOT private.can_view(v_member, p_post) THEN
    PERFORM private.not_found();
  END IF;
  IF v_post.comments_off THEN
    RETURN pg_catalog.jsonb_build_object('status', 'comments_off');
  END IF;
  IF v_text IS NULL OR pg_catalog.length(v_text) > 300 OR NOT private.is_clean_text(v_text, true) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'text_invalid');
  END IF;
  -- A block deletes the follows between the two: locking them makes a block at the same moment
  -- wait, so its hide_comments_between then sees this comment (NOW-SF-172; comment_shown covers
  -- people who don't follow each other).
  PERFORM 1 FROM app.follows AS follow
  WHERE (follow.follower_id = v_member AND follow.followed_id = v_post.author_id)
     OR (follow.follower_id = v_post.author_id AND follow.followed_id = v_member)
  FOR KEY SHARE;

  v_status := CASE WHEN private.check_risky_text(v_text) THEN 'held' ELSE 'live' END;
  BEGIN
    INSERT INTO app.comments (post_id, author_id, text, status, client_id, made_private)
    VALUES (p_post, v_member, v_text, v_status, p_client_id, v_post.is_private)
    RETURNING id INTO v_comment;
  EXCEPTION
    -- The same retry arrived twice at once: the first one made the comment.
    WHEN unique_violation THEN
      SELECT * INTO v_existing FROM app.comments WHERE author_id = v_member AND client_id = p_client_id;
      RETURN pg_catalog.jsonb_build_object(
        'status', CASE WHEN v_existing.status = 'held' THEN 'held' ELSE 'live' END, 'comment', v_existing.id, 'duplicate', true
      );
  END;
  IF v_status = 'live' THEN
    PERFORM private.notify(v_post.author_id, 'comment', v_comment);
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', v_status, 'comment', v_comment);
END;
$function$;

-- Edits the member's own live comment on a post they can still see (FR-FEED-05). New text with
-- risky words is held as pending_text and the old text stays (FR-POST-06, as post edits); clean
-- text replaces it and drops any held edit. A held comment can't be edited, only deleted, so an
-- edit never moves a comment out of review. Returns {"status": "saved" | "edit_held"}; other
-- answers: read_only, comments_paused, posting_paused (with posting_paused_until), comments_off,
-- held, text_invalid. Someone else's comment, or one on a post they can't see, is "not found".
CREATE FUNCTION api.update_comment(p_comment uuid, p_text text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_text text := NULLIF(pg_catalog.btrim(p_text), '');
  v_comment record;
  v_paused_until timestamptz;
BEGIN
  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  IF (api.get_app_config() ->> 'comments_enabled') IS DISTINCT FROM 'true' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'comments_paused');
  END IF;
  PERFORM private.check_rate(v_member::text, 'comments');
  IF p_comment IS NULL THEN
    PERFORM private.bad_request();
  END IF;

  SELECT comment.id, comment.post_id, comment.status, post.status AS post_status, post.comments_off
  INTO v_comment
  FROM app.comments AS comment
  JOIN app.posts AS post ON post.id = comment.post_id
  WHERE comment.id = p_comment AND comment.author_id = v_member AND comment.status IN ('live', 'held')
  FOR UPDATE OF comment;
  IF v_comment.id IS NULL OR v_comment.post_status <> 'live' OR NOT private.can_view(v_member, v_comment.post_id) THEN
    PERFORM private.not_found();
  END IF;

  SELECT details.posting_paused_until INTO v_paused_until
  FROM app.member_private AS details WHERE details.member_id = v_member;
  IF v_paused_until > pg_catalog.now() THEN
    RETURN pg_catalog.jsonb_build_object('status', 'posting_paused', 'posting_paused_until', private.lagos_date(v_paused_until));
  END IF;
  IF v_comment.comments_off THEN
    RETURN pg_catalog.jsonb_build_object('status', 'comments_off');
  END IF;
  IF v_comment.status = 'held' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'held');
  END IF;
  IF v_text IS NULL OR pg_catalog.length(v_text) > 300 OR NOT private.is_clean_text(v_text, true) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'text_invalid');
  END IF;

  IF private.check_risky_text(v_text) THEN
    UPDATE app.comments SET pending_text = v_text WHERE id = p_comment;
    RETURN pg_catalog.jsonb_build_object('status', 'edit_held');
  END IF;
  UPDATE app.comments SET text = v_text, pending_text = NULL WHERE id = p_comment;
  RETURN pg_catalog.jsonb_build_object('status', 'saved');
END;
$function$;

-- Deletes a comment (FR-FEED-04, FR-FEED-05): the member's own, in any state, whether or not they
-- can still see the post; or any comment on their own post. Logged as comment_deleted. Deleting
-- one already deleted is the same. {"status": "deleted" | "read_only"}; anything else is "not
-- found".
CREATE FUNCTION api.delete_comment(p_comment uuid)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_status text;
BEGIN
  IF NOT private.reactions_open(v_member, 'comments') THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  IF p_comment IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  SELECT comment.status INTO v_status
  FROM app.comments AS comment
  JOIN app.posts AS post ON post.id = comment.post_id
  WHERE comment.id = p_comment
    AND (comment.author_id = v_member OR (post.author_id = v_member AND post.status <> 'deleted'))
  FOR UPDATE OF comment;
  IF v_status IS NULL THEN
    PERFORM private.not_found();
  END IF;
  IF v_status <> 'deleted' THEN
    UPDATE app.comments
    SET status = 'deleted', deleted_on = private.lagos_date(), pending_text = NULL
    WHERE id = p_comment;
    PERFORM private.log_revocation('comment_deleted', ARRAY[p_comment]);
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'deleted');
END;
$function$;

-- The poster turns comments on their own post off or on (FR-FEED-04). Off stops new comments and
-- edits; comments already there stay, and the poster can delete them. Returns {"status": "saved",
-- "comments_off"} or {"status": "read_only"}; a post that isn't theirs, or is removed or deleted,
-- is "not found".
CREATE FUNCTION api.set_comments_off(p_post uuid, p_off boolean)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
BEGIN
  IF NOT private.reactions_open(v_member, 'comments') THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  IF p_post IS NULL OR p_off IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  UPDATE app.posts SET comments_off = p_off
  WHERE id = p_post AND author_id = v_member AND status NOT IN ('removed', 'deleted');
  IF NOT FOUND THEN
    PERFORM private.not_found();
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'saved', 'comments_off', p_off);
END;
$function$;

-- A post's likes and comments for the member (FR-FEED-03, EC-02): reaction_summary's liked, likes
-- and comments, whether comments are off, and the comments they are shown, oldest first, 50 a page
-- behind an encrypted cursor bound to the member and the post. Each comment: its ID, the writer's
-- username, display name and team badge, its text, the day it was written (never a time), whether
-- it is the member's own, whether they may delete it, and for their own comments whether it is
-- held or has an edit held. A post they can't see is "not found".
-- {"liked", "likes", "comments", "comments_off", "items": [...], "next": cursor or null}.
CREATE FUNCTION api.get_reactions(p_post uuid, p_cursor text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_after jsonb := private.decode_cursor('comments', p_cursor);
  v_after_at timestamptz;
  v_after_id uuid;
  v_post record;
  v_rows jsonb;
  v_last record;
  v_count integer;
BEGIN
  PERFORM private.check_rate(v_member::text, 'reactions_read');
  IF p_post IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  IF v_after IS NOT NULL THEN
    IF pg_catalog.jsonb_typeof(v_after -> 'c') <> 'string' OR pg_catalog.jsonb_typeof(v_after -> 'i') <> 'string'
      OR (v_after ->> 'p') IS DISTINCT FROM p_post::text
    THEN
      PERFORM private.bad_request();
    END IF;
    v_after_at := (v_after ->> 'c')::timestamptz;
    v_after_id := (v_after ->> 'i')::uuid;
  END IF;
  IF NOT private.can_view(v_member, p_post) THEN
    PERFORM private.not_found();
  END IF;
  SELECT post.id, post.author_id, post.audience, post.comments_off INTO v_post FROM app.posts AS post WHERE post.id = p_post;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.comments_page (id uuid, created_at timestamptz, item jsonb, n integer) ON COMMIT DROP;
  TRUNCATE pg_temp.comments_page;
  INSERT INTO pg_temp.comments_page
  SELECT comment.id, comment.created_at,
         pg_catalog.jsonb_build_object(
           'id', comment.id,
           'author', pg_catalog.jsonb_build_object(
             'username', writer.username, 'display_name', writer.display_name, 'is_team', writer.is_team
           ),
           'text', comment.text,
           'on', private.lagos_date(comment.created_at),
           'mine', comment.author_id = v_member,
           'can_delete', comment.author_id = v_member OR v_post.author_id = v_member
         ) || CASE WHEN comment.author_id = v_member
           THEN pg_catalog.jsonb_build_object('held', comment.status = 'held', 'edit_held', comment.pending_text IS NOT NULL)
           ELSE '{}'::jsonb
         END,
         pg_catalog.row_number() OVER (ORDER BY comment.created_at, comment.id)::integer
  FROM app.comments AS comment
  JOIN app.members AS writer ON writer.id = comment.author_id
  WHERE comment.post_id = p_post
    AND comment.status IN ('live', 'held')
    AND private.comment_shown(v_member, comment.author_id, comment.status, comment.made_private, v_post.author_id, v_post.audience)
    AND (v_after IS NULL OR (comment.created_at, comment.id) > (v_after_at, v_after_id))
  ORDER BY comment.created_at, comment.id
  LIMIT 51;

  SELECT pg_catalog.count(*)::integer INTO v_count FROM pg_temp.comments_page;
  SELECT COALESCE(pg_catalog.jsonb_agg(page.item ORDER BY page.n), '[]'::jsonb) INTO v_rows
  FROM pg_temp.comments_page AS page WHERE page.n <= 50;
  SELECT page.id, page.created_at INTO v_last FROM pg_temp.comments_page AS page WHERE page.n = 50;

  RETURN private.reaction_summary(v_member, p_post) || pg_catalog.jsonb_build_object(
    'comments_off', v_post.comments_off,
    'items', v_rows,
    'next', CASE WHEN v_count > 50
      THEN private.encode_cursor('comments', pg_catalog.jsonb_build_object(
        'p', p_post::text, 'c', v_last.created_at::text, 'i', v_last.id::text
      ))
    END
  );
END;
$function$;

-- For Isaac's staff functions (DB-61), the only way they change a comment's state (contracts §2,
-- as set_post_state for posts): release a held comment (held -> live; the post's author is told
-- now, as for any new live comment), or hide one (live or held -> hidden, logged comment_hidden).
-- Returns the new status. A missing comment is "not found"; any other change is "bad request".
CREATE FUNCTION private.set_comment_state(p_comment uuid, p_action text)
RETURNS text
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_comment record;
BEGIN
  SELECT comment.id, comment.status, post.author_id AS post_author INTO v_comment
  FROM app.comments AS comment
  JOIN app.posts AS post ON post.id = comment.post_id
  WHERE comment.id = p_comment
  FOR UPDATE OF comment;
  IF v_comment.id IS NULL THEN
    PERFORM private.not_found();
  END IF;
  IF p_action = 'release' AND v_comment.status = 'held' THEN
    UPDATE app.comments SET status = 'live' WHERE id = p_comment;
    PERFORM private.notify(v_comment.post_author, 'comment', p_comment);
    RETURN 'live';
  ELSIF p_action = 'hide' AND v_comment.status IN ('live', 'held') THEN
    UPDATE app.comments SET status = 'hidden' WHERE id = p_comment;
    PERFORM private.log_revocation('comment_hidden', ARRAY[p_comment]);
    RETURN 'hidden';
  END IF;
  PERFORM private.bad_request();
END;
$function$;

-- Erases comments deleted more than 30 days ago, as posts are (DB-35), unless a report on one is
-- still open or under legal hold (DB-60). Daily. Returns how many were erased.
CREATE FUNCTION private.purge_deleted_comments()
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_count integer;
BEGIN
  DELETE FROM app.comments AS comment
  WHERE comment.status = 'deleted'
    AND comment.deleted_on < private.lagos_date() - 30
    AND NOT EXISTS (
      SELECT 1 FROM app.moderation_items AS item
      WHERE item.kind = 'comment' AND item.ref = comment.id AND (item.status = 'open' OR item.legal_hold)
    );
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION
  private.comment_shown(uuid, uuid, text, boolean, uuid, text),
  private.reaction_summary(uuid, uuid),
  private.reactions_open(uuid, text),
  private.set_comment_state(uuid, text),
  private.purge_deleted_comments(),
  api.like(uuid),
  api.unlike(uuid),
  api.comment(uuid, uuid, text),
  api.update_comment(uuid, text),
  api.delete_comment(uuid),
  api.set_comments_off(uuid, boolean),
  api.get_reactions(uuid, text)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
  api.like(uuid),
  api.unlike(uuid),
  api.comment(uuid, uuid, text),
  api.update_comment(uuid, text),
  api.delete_comment(uuid),
  api.set_comments_off(uuid, boolean),
  api.get_reactions(uuid, text)
TO authenticated;

-- 02:40 UTC is 03:40 Lagos time.
SELECT cron.schedule('purge_deleted_comments', '40 2 * * *', $cron$SELECT private.purge_deleted_comments()$cron$);

COMMIT;
