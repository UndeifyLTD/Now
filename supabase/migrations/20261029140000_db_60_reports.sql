-- DB-60: reports and the moderation queue (system architecture F-15; FR-MOD-01, FR-MOD-02,
-- FR-MOD-07; threats T-16 and T-28; RV1-26). A member reports a post, comment, photo, profile or
-- place they can see; reports about the same thing gather in one open moderation item, which the
-- staff console (DB-61) works through by deadline. Nothing is removed automatically (T-16) except
-- the safety hide: a live post reported in a safety category by 2 established accounts (over 14
-- days old) is hidden until a person decides, and "keep" restores it exactly as it was (RV3-02).
-- Every safety report alerts both founders at once (private.alert_founders, DB-44).
-- private.queue_review lets other owners' code put an item in the same queue.
-- Tables are Isaac's (contracts.md §3) and closed to every API role. Kept 12 months after the
-- item closes, longer under a legal hold (data map). Drafted by Junior for Isaac, 2026-10-29.
BEGIN;

-- What a member can report and why. The category sets the deadline (moderation playbook §3:
-- safety at once, the rest within 24 hours) and whether the founders are alerted; a safety
-- reason's name is its alert_founders kind. A later task adds a reason with a row here (DB-67
-- adds "wrong_place").
CREATE TABLE app.report_reasons (
  reason text PRIMARY KEY CHECK (reason ~ '^[a-z0-9_]{1,40}$'),
  category text NOT NULL CHECK (category IN ('safety', 'photo_consent', 'under_18', 'other')),
  targets text[] NOT NULL CHECK (targets <@ ARRAY['post', 'comment', 'photo', 'profile', 'place'] AND pg_catalog.cardinality(targets) > 0),
  CONSTRAINT report_reasons_safety_is_alert_kind CHECK (
    category <> 'safety' OR reason IN ('threat', 'home_address', 'child_safety', 'illegal_image', 'stalking')
  )
);
INSERT INTO app.report_reasons (reason, category, targets) VALUES
  ('threat',        'safety',        ARRAY['post', 'comment', 'photo', 'profile']),
  ('home_address',  'safety',        ARRAY['post', 'comment', 'photo', 'profile', 'place']),
  ('child_safety',  'safety',        ARRAY['post', 'comment', 'photo', 'profile']),
  ('illegal_image', 'safety',        ARRAY['post', 'photo', 'profile']),
  ('stalking',      'safety',        ARRAY['post', 'comment', 'profile']),
  ('in_this_photo', 'photo_consent', ARRAY['photo']),
  ('under_18',      'under_18',      ARRAY['profile']),
  ('harassment',    'other',         ARRAY['post', 'comment', 'photo', 'profile']),
  ('hate',          'other',         ARRAY['post', 'comment', 'photo', 'profile']),
  ('sexual',        'other',         ARRAY['post', 'comment', 'photo', 'profile']),
  ('spam',          'other',         ARRAY['post', 'comment', 'profile', 'place']),
  ('false_info',    'other',         ARRAY['post']),
  ('freebies',      'other',         ARRAY['post', 'comment', 'profile']),
  ('impersonation', 'other',         ARRAY['profile']),
  ('other',         'other',         ARRAY['post', 'comment', 'photo', 'profile', 'place']);

-- Kinds of item other owners queue through private.queue_review, each with its deadline. The
-- task that first queues a kind adds its row (DB-63 rating bursts, DB-67 place corrections).
CREATE TABLE app.review_kinds (
  kind text PRIMARY KEY CHECK (
    kind ~ '^[a-z0-9_]{1,40}$' AND kind NOT IN ('post', 'comment', 'photo', 'profile', 'place')
  ),
  due_hours integer NOT NULL CHECK (due_hours BETWEEN 0 AND 168)
);

-- One open item per thing: kind is the reported target's type for reports, or a review kind;
-- ref is that target's or review's ID (no foreign key, since targets are erased on their own
-- schedules and the item keeps only the ID). safety marks an item with any safety report. A
-- note comes only from queue_review's callers, never from a member. DB-61 closes items and
-- sets legal_hold for a legal matter (FR-MOD-05).
CREATE TABLE app.moderation_items (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  source text NOT NULL CHECK (source IN ('report', 'review')),
  kind text NOT NULL CHECK (kind ~ '^[a-z0-9_]{1,40}$'),
  ref uuid NOT NULL,
  note text CHECK (pg_catalog.length(note) <= 300 AND private.is_clean_text(note, false)),
  safety boolean NOT NULL DEFAULT false,
  due_at timestamptz NOT NULL,
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'closed')),
  legal_hold boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  closed_at timestamptz,
  CONSTRAINT moderation_items_closed_at CHECK ((status = 'closed') = (closed_at IS NOT NULL)),
  CONSTRAINT moderation_items_source_kind CHECK (
    (source = 'report') = (kind IN ('post', 'comment', 'photo', 'profile', 'place'))
  )
);
CREATE UNIQUE INDEX moderation_items_open_once ON app.moderation_items (kind, ref) WHERE status = 'open';
CREATE INDEX moderation_items_queue_idx ON app.moderation_items (due_at) WHERE status = 'open';
CREATE INDEX moderation_items_closed_idx ON app.moderation_items (closed_at) WHERE status = 'closed';

-- One report per member per open item (de-duplicated per target). The reporter is kept so staff
-- can judge reports and spot a reporting ring; an account purge (DB-14) leaves the report with
-- no reporter. hide_post_id is the post a post or photo report counts towards for the safety
-- hide; established records whether the reporter's account was over 14 days old when reporting.
CREATE TABLE app.reports (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  item_id uuid NOT NULL REFERENCES app.moderation_items (id) ON DELETE CASCADE,
  reporter_id uuid REFERENCES app.members (id) ON DELETE SET NULL,
  reason text NOT NULL REFERENCES app.report_reasons (reason),
  note text CHECK (pg_catalog.length(note) BETWEEN 1 AND 500 AND private.is_clean_text(note, true)),
  hide_post_id uuid,
  established boolean NOT NULL,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT reports_once_per_item UNIQUE (item_id, reporter_id)
);
CREATE INDEX reports_reporter_idx ON app.reports (reporter_id);
CREATE INDEX reports_hide_post_idx ON app.reports (hide_post_id) WHERE hide_post_id IS NOT NULL;

-- What was done about an item. The safety hide writes one with no staff login; DB-61's staff
-- functions write theirs (the reason goes in the audit log, DB-07).
CREATE TABLE app.moderation_actions (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  item_id uuid NOT NULL REFERENCES app.moderation_items (id) ON DELETE CASCADE,
  staff_id uuid,
  action text NOT NULL CHECK (action ~ '^[a-z0-9_]{1,40}$'),
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);
CREATE INDEX moderation_actions_item_idx ON app.moderation_actions (item_id);

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['report_reasons', 'review_kinds', 'moderation_items', 'reports', 'moderation_actions'] LOOP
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

INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('report', 20, 86400)
ON CONFLICT (action) DO NOTHING;

-- The switch for the safety hide (RV1-26), so the founders can turn it off if people abuse it,
-- through set_app_config.
INSERT INTO app.app_config (key, value) VALUES ('safety_hide', 'true'::jsonb)
ON CONFLICT (key) DO NOTHING;

-- Opens an item for (kind, ref), or returns the open one, moving its deadline earlier when this
-- one is sooner. One statement, so two reports at the same moment share an item.
CREATE FUNCTION private.open_item(p_source text, p_kind text, p_ref uuid, p_due_at timestamptz, p_safety boolean, p_note text)
RETURNS uuid
LANGUAGE sql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
  INSERT INTO app.moderation_items AS item (source, kind, ref, due_at, safety, note)
  VALUES (p_source, p_kind, p_ref, p_due_at, p_safety, p_note)
  ON CONFLICT (kind, ref) WHERE status = 'open' DO UPDATE
    SET due_at = LEAST(item.due_at, EXCLUDED.due_at), safety = item.safety OR EXCLUDED.safety
  RETURNING item.id;
$function$;

-- Adds an item to the moderation queue for another owner's code (contracts.md §2): p_kind must
-- have a row in app.review_kinds (an unknown kind raises), p_ref is what to review, p_note a
-- short line for staff with no member data. The same kind and ref while open is one item.
-- Returns the item.
CREATE FUNCTION private.queue_review(p_kind text, p_ref uuid, p_note text)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_hours integer;
BEGIN
  SELECT kind.due_hours INTO v_hours FROM app.review_kinds AS kind WHERE kind.kind = p_kind;
  IF v_hours IS NULL OR p_ref IS NULL THEN
    RAISE EXCEPTION 'queue_review: unknown kind or no ref';
  END IF;
  RETURN private.open_item('review', p_kind, p_ref, pg_catalog.now() + pg_catalog.make_interval(hours => v_hours), false, p_note);
END;
$function$;

-- Checks the reporter can see the target and returns the post a post or photo report is about,
-- else null. Anything they can't see is "not found", the same as a missing ID; their own post,
-- comment, photo or profile is "bad request".
--   post     can_view (DB-21)
--   comment  live, on a post they can see, no block with its author, and on a list or picked
--            post only the post's author (EC-02: only the two of them see such comments)
--   photo    a post's photo: as its post; a profile photo: as the profile
--   profile  any member, whatever their state, so someone who blocked a harasser can still
--            report them; the answer tells the reporter nothing beyond the ID they already hold
--   place    place_visible (a pending place only for its adder and their friends)
CREATE FUNCTION private.report_target(p_reporter uuid, p_type text, p_id uuid)
RETURNS uuid
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_post uuid;
  v_owner uuid;
  v_ok boolean;
BEGIN
  IF p_type = 'post' THEN
    SELECT post.id, post.author_id INTO v_post, v_owner FROM app.posts AS post WHERE post.id = p_id;
    v_ok := v_post IS NOT NULL AND private.can_view(p_reporter, v_post);
  ELSIF p_type = 'comment' THEN
    SELECT comment.author_id,
           comment.status = 'live'
             AND private.can_view(p_reporter, post.id)
             AND NOT private.is_blocked(p_reporter, comment.author_id)
             AND (post.audience NOT IN ('list', 'picked') OR p_reporter = post.author_id)
      INTO v_owner, v_ok
    FROM app.comments AS comment JOIN app.posts AS post ON post.id = comment.post_id
    WHERE comment.id = p_id;
  ELSIF p_type = 'photo' THEN
    SELECT post.id, post.author_id INTO v_post, v_owner
    FROM app.post_photos AS photo JOIN app.posts AS post ON post.id = photo.post_id
    WHERE photo.photo_id = p_id;
    IF v_post IS NOT NULL THEN
      v_ok := private.can_view(p_reporter, v_post);
    ELSE
      SELECT member.id INTO v_owner FROM app.members AS member WHERE member.photo_id = p_id;
      v_ok := v_owner IS NOT NULL;
    END IF;
  ELSIF p_type = 'profile' THEN
    SELECT member.id INTO v_owner FROM app.members AS member WHERE member.id = p_id;
    v_ok := v_owner IS NOT NULL;
  ELSIF p_type = 'place' THEN
    v_ok := private.place_visible(p_id, p_reporter);
  END IF;
  IF v_owner = p_reporter THEN
    PERFORM private.bad_request();
  END IF;
  IF v_ok IS NOT TRUE THEN
    PERFORM private.not_found();
  END IF;
  RETURN v_post;
END;
$function$;

-- Reports a post, comment, photo, profile or place the member can see (FR-MOD-01): "in_this_photo"
-- for a photo of the reporter taken without their agreement (FR-MOD-02), "under_18" for a profile
-- (FR-MOD-07), and the reasons in app.report_reasons. The note is optional, up to 500 characters.
-- 20 reports a day. Reporting the same thing again while its item is open changes nothing, except
-- that a safety reason replaces an earlier one that wasn't, so a threat is never lost behind
-- "spam". A safety report alerts both founders at once; a second safety report on a live post (or
-- one of its photos) from an established account hides it until staff decide.
-- {"status": "received" | "read_only"}; the answer never says what happened to the target.
CREATE FUNCTION api.report(p_target_type text, p_target_id uuid, p_reason text, p_note text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_category text;
  v_post uuid;
  v_established boolean;
  v_item uuid;
  v_new boolean;
BEGIN
  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  SELECT reason.category INTO v_category
  FROM app.report_reasons AS reason
  WHERE reason.reason = p_reason AND p_target_type = ANY (reason.targets);
  IF v_category IS NULL OR p_target_id IS NULL
    OR pg_catalog.length(p_note) > 500 OR NOT private.is_clean_text(p_note, true)
  THEN
    PERFORM private.bad_request();
  END IF;
  PERFORM private.check_rate(v_member::text, 'report');
  v_post := private.report_target(v_member, p_target_type, p_target_id);

  v_item := private.open_item(
    'report', p_target_type, p_target_id,
    CASE WHEN v_category = 'safety' THEN pg_catalog.now() ELSE pg_catalog.now() + interval '24 hours' END,
    v_category = 'safety', NULL
  );
  SELECT member.created_at < pg_catalog.now() - interval '14 days' INTO v_established
  FROM app.members AS member WHERE member.id = v_member;

  INSERT INTO app.reports (item_id, reporter_id, reason, note, hide_post_id, established)
  VALUES (v_item, v_member, p_reason, p_note, v_post, v_established)
  ON CONFLICT (item_id, reporter_id) DO NOTHING;
  v_new := FOUND;
  IF NOT v_new THEN
    IF v_category <> 'safety' THEN
      RETURN pg_catalog.jsonb_build_object('status', 'received');
    END IF;
    UPDATE app.reports AS report SET reason = p_reason, note = p_note
    FROM app.report_reasons AS earlier
    WHERE report.item_id = v_item AND report.reporter_id = v_member
      AND earlier.reason = report.reason AND earlier.category <> 'safety';
    IF NOT FOUND THEN
      RETURN pg_catalog.jsonb_build_object('status', 'received');
    END IF;
  END IF;

  IF v_category = 'safety' THEN
    PERFORM private.alert_founders(p_reason, v_item);
    IF v_post IS NOT NULL AND v_established AND (api.get_app_config() -> 'safety_hide') = 'true'::jsonb THEN
      -- A post's and its photos' reports sit on different items, so the post's row lock is what
      -- makes two established reports at the same moment see each other: the count below runs
      -- once the lock is held, after the other report has committed.
      PERFORM 1 FROM app.posts AS post WHERE post.id = v_post AND post.status = 'live' FOR UPDATE;
      IF FOUND AND (
        SELECT pg_catalog.count(DISTINCT report.reporter_id)
        FROM app.reports AS report
        JOIN app.report_reasons AS reason ON reason.reason = report.reason
        JOIN app.moderation_items AS item ON item.id = report.item_id
        WHERE report.hide_post_id = v_post AND report.established
          AND reason.category = 'safety' AND item.status = 'open'
      ) >= 2 THEN
        PERFORM private.set_post_state(v_post, 'hide');
        INSERT INTO app.moderation_actions (item_id, action) VALUES (v_item, 'safety_hide');
      END IF;
    END IF;
  END IF;

  IF v_new THEN
    PERFORM private.log_event('report_submitted', pg_catalog.jsonb_build_object(
      'target_type', p_target_type, 'reason_category', v_category
    ), v_member);
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'received');
END;
$function$;

-- Daily: items closed over 12 months ago, with their reports and actions, unless on a legal hold
-- (data map: reports and moderation actions). Returns how many items were deleted.
CREATE FUNCTION private.purge_moderation()
RETURNS integer
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_deleted integer;
BEGIN
  DELETE FROM app.moderation_items AS item
  WHERE item.status = 'closed' AND NOT item.legal_hold AND item.closed_at < pg_catalog.now() - interval '12 months';
  GET DIAGNOSTICS v_deleted = ROW_COUNT;
  RETURN v_deleted;
END;
$function$;

REVOKE ALL ON FUNCTION
  private.open_item(text, text, uuid, timestamptz, boolean, text),
  private.queue_review(text, uuid, text),
  private.report_target(uuid, text, uuid),
  private.purge_moderation(),
  api.report(text, uuid, text, text)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION api.report(text, uuid, text, text) TO authenticated;

SELECT cron.schedule('purge_moderation', '40 3 * * *', $cron$SELECT private.purge_moderation()$cron$);

COMMIT;
