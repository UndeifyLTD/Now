-- DB-44: notifications (system architecture §4.9, C-09; FR-NOT-01 to 04, NFR-SEC-18, T-23). A
-- notification is a row first: the in-app list is the source of truth, and a push only says "look
-- in the app", carrying the notification's ID and nothing else. Every read, and every push when
-- it is sent, checks again that the member may still see what it is about, so someone who lost
-- access since (a block, a deleted comment, a removed post) is never shown it. Pushes and safety
-- alerts wait in Supabase Queues (pgmq, AD-06) for the `jobs` function (BE-07). Drafted by Claude
-- for Tolu, 2026-10-23.
BEGIN;

CREATE EXTENSION IF NOT EXISTS pgmq;

-- 60 changes to notification settings and devices an hour (proposed, Tolu to confirm).
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES ('notification_settings', 60, 3600)
ON CONFLICT (action) DO NOTHING;

-- The types (FR-NOT-01) and who did it (actor_id), for the types that have one. ref is what it is
-- about:
--   new_follower, follow_request, follow_back   the person (ref = actor)
--   like                                         the member's post (the actor is the liker)
--   comment                                      the comment on the member's post
--   posted_near_you                              the post (FR-NOT-04)
--   did_you_go                                   the saved place (DB-40)
--   post_held                                    the member's own post (DB-34)
--   new_sign_in, phone_changed,
--   recovery_email_changed                       security messages (DB-13): never switched off,
--                                                and pushed even in quiet hours
-- Place decisions (DB-68) add their type here when they come. created_at orders the list and is
-- never returned (dates only, NFR-PRIV-11). Kept 90 days (proposed, Tolu to confirm).
CREATE TABLE app.notifications (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  type text NOT NULL CHECK (type IN (
    'new_follower', 'follow_request', 'follow_back', 'like', 'comment', 'posted_near_you', 'did_you_go',
    'post_held', 'new_sign_in', 'phone_changed', 'recovery_email_changed'
  )),
  ref uuid,
  actor_id uuid REFERENCES app.members (id) ON DELETE CASCADE,
  seen boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);
CREATE INDEX notifications_member_idx ON app.notifications (member_id, created_at DESC, id DESC);
CREATE INDEX notifications_actor_idx ON app.notifications (actor_id) WHERE actor_id IS NOT NULL;
CREATE INDEX notifications_created_idx ON app.notifications (created_at);

-- The types a member has switched off (FR-NOT-02). Only FR-NOT-01's seven can be; a missing row
-- means all on.
CREATE TABLE app.notification_prefs (
  member_id uuid PRIMARY KEY REFERENCES app.members (id) ON DELETE CASCADE,
  off_types text[] NOT NULL DEFAULT '{}' CHECK (
    off_types <@ ARRAY['new_follower', 'follow_request', 'follow_back', 'like', 'comment', 'posted_near_you', 'did_you_go']
    AND pg_catalog.array_position(off_types, NULL) IS NULL
  )
);

-- A phone's Expo push token (system architecture §4.4): one member at a time, so a token another
-- member registers moves to them (a shared phone). At most 10 a member.
CREATE TABLE app.push_tokens (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  member_id uuid NOT NULL REFERENCES app.members (id) ON DELETE CASCADE,
  token text NOT NULL UNIQUE CHECK (token ~ '^Expo(nent)?PushToken\[[A-Za-z0-9_-]{8,200}\]$'),
  last_seen_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);
CREATE INDEX push_tokens_member_idx ON app.push_tokens (member_id, last_seen_at);

-- Safety alerts to both founders (pass 1, RV1-26): a report in a safety category (DB-60) or a
-- stalled job. ref is the moderation item or nothing; no member data. queued is false for an
-- alert held back by the hourly ceiling (it is still in the moderation queue, and the health check
-- counts it). sent_at is when the `jobs` function confirmed it had pushed and emailed. Kept 30
-- days once sent or held back.
CREATE TABLE app.founder_alerts (
  id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
  kind text NOT NULL CHECK (kind IN ('threat', 'home_address', 'child_safety', 'illegal_image', 'stalking', 'job_stalled')),
  ref uuid,
  queued boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT pg_catalog.now(),
  sent_at timestamptz,
  CONSTRAINT founder_alerts_sent_only_if_queued CHECK (sent_at IS NULL OR queued)
);
CREATE INDEX founder_alerts_recent_idx ON app.founder_alerts (kind, created_at);

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['notifications', 'notification_prefs', 'push_tokens', 'founder_alerts'] LOOP
    EXECUTE pg_catalog.format('ALTER TABLE app.%I ENABLE ROW LEVEL SECURITY', v_table);
    EXECUTE pg_catalog.format(
      'CREATE POLICY %I ON app.%I FOR ALL TO anon, authenticated, service_role USING (false) WITH CHECK (false)',
      v_table || '_no_direct_api_access',
      v_table
    );
    EXECUTE pg_catalog.format('REVOKE ALL ON TABLE app.%I FROM PUBLIC, anon, authenticated, service_role', v_table);
  END LOOP;
END;
$do$;

-- The two queues. Their messages carry only an ID. Nobody but NOW's own functions reaches them:
-- the pgmq schema isn't exposed, and the API roles get nothing in it.
SELECT pgmq.create('push');
SELECT pgmq.create('founder_alerts');
DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['q_push', 'a_push', 'q_founder_alerts', 'a_founder_alerts'] LOOP
    EXECUTE pg_catalog.format('ALTER TABLE pgmq.%I ENABLE ROW LEVEL SECURITY', v_table);
  END LOOP;
END;
$do$;
REVOKE ALL ON SCHEMA pgmq FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL TABLES IN SCHEMA pgmq FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA pgmq FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA pgmq FROM PUBLIC, anon, authenticated, service_role;

-- The member's own clock: a time in their time zone, or Lagos's if theirs isn't a real one.
CREATE FUNCTION private.member_clock(p_time_zone text, p_at timestamptz)
RETURNS timestamp
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  RETURN p_at AT TIME ZONE COALESCE(p_time_zone, 'Africa/Lagos');
EXCEPTION
  WHEN invalid_parameter_value THEN
    RETURN p_at AT TIME ZONE 'Africa/Lagos';
END;
$function$;

-- Quiet hours, 22:00 to 08:00 on the member's own clock (§4.9).
CREATE FUNCTION private.in_quiet_hours(p_time_zone text, p_at timestamptz)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT EXTRACT(hour FROM private.member_clock(p_time_zone, p_at)) >= 22
      OR EXTRACT(hour FROM private.member_clock(p_time_zone, p_at)) < 8;
$function$;

-- Whether the member may still see this notification, checked on every read and again before its
-- push goes (T-23). Whoever did it must still be an active member and not blocked either way; what
-- it is about must still be there and still theirs to see:
--   new_follower,
--   follow_back      only while they still follow the member (DB-44 review L3);
--   follow_request   only while the request is still waiting;
--   like             the like is still there, on the member's own post that is still up;
--   comment          the comment is still shown (live), on the member's own post that is still up;
--   posted_near_you  never, until can_view (DB-21 part 2) is there to check the post. None are
--                    made before the home area exists (EC-14) anyway;
--   did_you_go       the member can still see the place;
--   post_held        their own post, not deleted.
CREATE FUNCTION private.notification_showable(p_notification app.notifications)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT
    (
      p_notification.actor_id IS NULL
      OR (
        EXISTS (SELECT 1 FROM app.members AS actor WHERE actor.id = p_notification.actor_id AND actor.status = 'active')
        AND NOT private.is_blocked(p_notification.member_id, p_notification.actor_id)
      )
    )
    AND CASE p_notification.type
      WHEN 'new_follower' THEN EXISTS (
        SELECT 1 FROM app.follows AS follow
        WHERE follow.follower_id = p_notification.actor_id AND follow.followed_id = p_notification.member_id
      )
      WHEN 'follow_back' THEN EXISTS (
        SELECT 1 FROM app.follows AS follow
        WHERE follow.follower_id = p_notification.actor_id AND follow.followed_id = p_notification.member_id
      )
      WHEN 'follow_request' THEN EXISTS (
        SELECT 1 FROM app.follow_requests AS request
        WHERE request.requester_id = p_notification.actor_id AND request.target_id = p_notification.member_id
      )
      WHEN 'like' THEN EXISTS (
        SELECT 1 FROM app.likes AS liked
        JOIN app.posts AS post ON post.id = liked.post_id
        WHERE liked.post_id = p_notification.ref AND liked.member_id = p_notification.actor_id
          AND post.author_id = p_notification.member_id AND post.status NOT IN ('removed', 'deleted')
      )
      WHEN 'comment' THEN EXISTS (
        SELECT 1 FROM app.comments AS comment
        JOIN app.posts AS post ON post.id = comment.post_id
        WHERE comment.id = p_notification.ref AND comment.status = 'live'
          AND post.author_id = p_notification.member_id AND post.status NOT IN ('removed', 'deleted')
      )
      WHEN 'posted_near_you' THEN false
      WHEN 'did_you_go' THEN private.place_visible(p_notification.ref, p_notification.member_id)
      WHEN 'post_held' THEN EXISTS (
        SELECT 1 FROM app.posts AS post
        WHERE post.id = p_notification.ref AND post.author_id = p_notification.member_id AND post.status <> 'deleted'
      )
      ELSE true
    END;
$function$;

-- The real notify, replacing DB-17's stub. p_actor is needed only for a like (who liked); for the
-- other types it comes from ref. Makes nothing when the member isn't active, did it themselves,
-- is blocked either way from whoever did, has switched the type off (FR-NOT-02), or got the same
-- notification in the last 24 hours (a like taken back and given again); "posted near you" also
-- not from someone they muted, and at most once a day on their own clock (§4.9). Otherwise writes
-- the row and, unless it's quiet hours for them (security messages excepted), queues a push for a
-- member with a registered phone. An unknown type, or a type that needs a person without one, is a
-- programming error and raises. Never used for safety alerts (alert_founders is).
DROP FUNCTION private.notify(uuid, text, uuid);
CREATE FUNCTION private.notify(p_member uuid, p_type text, p_ref uuid, p_actor uuid DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_security boolean := p_type IN ('new_sign_in', 'phone_changed', 'recovery_email_changed');
  v_actor uuid;
  v_status text;
  v_time_zone text;
  v_off text[];
  v_id uuid;
BEGIN
  IF p_member IS NULL OR p_type IS NULL OR p_type NOT IN (
    'new_follower', 'follow_request', 'follow_back', 'like', 'comment', 'posted_near_you', 'did_you_go',
    'post_held', 'new_sign_in', 'phone_changed', 'recovery_email_changed'
  ) THEN
    RAISE EXCEPTION 'notify: unknown notification type';
  END IF;

  v_actor := CASE
    WHEN p_type IN ('new_follower', 'follow_request', 'follow_back') THEN p_ref
    WHEN p_type = 'like' THEN p_actor
    WHEN p_type = 'comment' THEN (SELECT comment.author_id FROM app.comments AS comment WHERE comment.id = p_ref)
    WHEN p_type = 'posted_near_you' THEN (SELECT post.author_id FROM app.posts AS post WHERE post.id = p_ref)
  END;
  IF v_actor IS NULL AND p_type IN ('new_follower', 'follow_request', 'follow_back', 'like', 'comment', 'posted_near_you') THEN
    RAISE EXCEPTION 'notify: % needs who did it', p_type;
  END IF;

  SELECT member.status, details.time_zone, COALESCE(prefs.off_types, '{}')
  INTO v_status, v_time_zone, v_off
  FROM app.members AS member
  LEFT JOIN app.member_private AS details ON details.member_id = member.id
  LEFT JOIN app.notification_prefs AS prefs ON prefs.member_id = member.id
  WHERE member.id = p_member;
  IF v_status IS DISTINCT FROM 'active' OR p_type = ANY (v_off) THEN
    RETURN;
  END IF;
  IF v_actor IS NOT NULL AND (
    v_actor = p_member
    OR private.is_blocked(p_member, v_actor)
    OR NOT EXISTS (SELECT 1 FROM app.members AS actor WHERE actor.id = v_actor AND actor.status = 'active')
  ) THEN
    RETURN;
  END IF;
  IF p_type = 'posted_near_you' AND (
    private.is_muted(p_member, v_actor)
    OR EXISTS (
      SELECT 1 FROM app.notifications AS earlier
      WHERE earlier.member_id = p_member AND earlier.type = 'posted_near_you'
        AND earlier.created_at > pg_catalog.now() - interval '26 hours'
        AND private.member_clock(v_time_zone, earlier.created_at)
              >= pg_catalog.date_trunc('day', private.member_clock(v_time_zone, pg_catalog.now()))
    )
  ) THEN
    RETURN;
  END IF;
  IF NOT v_security AND EXISTS (
    SELECT 1 FROM app.notifications AS earlier
    WHERE earlier.member_id = p_member AND earlier.type = p_type
      AND earlier.ref IS NOT DISTINCT FROM p_ref AND earlier.actor_id IS NOT DISTINCT FROM v_actor
      AND earlier.created_at > pg_catalog.now() - interval '24 hours'
  ) THEN
    RETURN;
  END IF;

  INSERT INTO app.notifications (member_id, type, ref, actor_id)
  VALUES (p_member, p_type, p_ref, v_actor)
  RETURNING id INTO v_id;

  IF (v_security OR NOT private.in_quiet_hours(v_time_zone, pg_catalog.now()))
    AND EXISTS (SELECT 1 FROM app.push_tokens AS device WHERE device.member_id = p_member)
  THEN
    PERFORM pgmq.send('push', pg_catalog.jsonb_build_object('notification', v_id), 0);
  END IF;
END;
$function$;

-- A safety alert to both founders (contracts §2): never held by quiet hours or switches, and
-- pushed and emailed by the `jobs` function, whose own secrets name the founders' addresses and
-- phones (nothing about them is in the database). The same kind and ref within an hour is one
-- alert. At most 10 of a kind an hour are sent, so a wave of reports can't flood both founders'
-- phones and inboxes (DB-44 review M1): the rest are kept, not sent, and counted by the health
-- check, and the reports themselves are all in the moderation queue. Returns the alert's ID. An
-- unknown kind raises.
CREATE FUNCTION private.alert_founders(p_kind text, p_ref uuid)
RETURNS uuid
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_id uuid;
BEGIN
  IF p_kind IS NULL OR p_kind NOT IN ('threat', 'home_address', 'child_safety', 'illegal_image', 'stalking', 'job_stalled') THEN
    RAISE EXCEPTION 'alert_founders: unknown kind';
  END IF;
  -- One at a time per kind, so two reports at the same moment can't both miss the other.
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('alert_founders:' || p_kind, 0));
  SELECT alert.id INTO v_id
  FROM app.founder_alerts AS alert
  WHERE alert.kind = p_kind AND alert.ref IS NOT DISTINCT FROM p_ref
    AND alert.created_at > pg_catalog.now() - interval '1 hour';
  IF v_id IS NOT NULL THEN
    RETURN v_id;
  END IF;
  IF (
    SELECT pg_catalog.count(*) FROM app.founder_alerts AS alert
    WHERE alert.kind = p_kind AND alert.queued AND alert.created_at > pg_catalog.now() - interval '1 hour'
  ) >= 10 THEN
    INSERT INTO app.founder_alerts (kind, ref, queued) VALUES (p_kind, p_ref, false) RETURNING id INTO v_id;
    RETURN v_id;
  END IF;
  INSERT INTO app.founder_alerts (kind, ref) VALUES (p_kind, p_ref) RETURNING id INTO v_id;
  PERFORM pgmq.send('founder_alerts', pg_catalog.jsonb_build_object('alert', v_id), 0);
  RETURN v_id;
END;
$function$;

-- The member's notifications, newest first, 50 at a time behind an encrypted cursor bound to them
-- (DB-04), from the last 90 days, only those they may still see. Each: its ID, type, the day it
-- came (never a time), whether it was new, who did it (username and display name), and the post,
-- comment or place it is about, for the app to open through that item's own read and its checks
-- (NFR-SEC-18). Opening the first page marks everything as seen (not while the app is read-only).
-- {"notifications": [...], "next": cursor or null}.
CREATE FUNCTION api.get_notifications(p_cursor text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_after jsonb := private.decode_cursor('notifications', p_cursor);
  v_after_at timestamptz;
  v_after_id uuid;
  v_rows jsonb;
  v_last record;
  v_count integer;
BEGIN
  IF v_after IS NOT NULL THEN
    IF pg_catalog.jsonb_typeof(v_after -> 'c') <> 'string' OR pg_catalog.jsonb_typeof(v_after -> 'i') <> 'string' THEN
      PERFORM private.bad_request();
    END IF;
    v_after_at := (v_after ->> 'c')::timestamptz;
    v_after_id := (v_after ->> 'i')::uuid;
  END IF;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.notification_page (id uuid, created_at timestamptz, item jsonb, n integer) ON COMMIT DROP;
  TRUNCATE pg_temp.notification_page;
  INSERT INTO pg_temp.notification_page
  SELECT note.id, note.created_at,
         pg_catalog.jsonb_build_object(
           'id', note.id,
           'type', note.type,
           'on', private.lagos_date(note.created_at),
           'new', NOT note.seen,
           'actor', CASE WHEN actor.id IS NOT NULL
             THEN pg_catalog.jsonb_build_object('username', actor.username, 'display_name', actor.display_name)
           END,
           'post', CASE
             WHEN note.type IN ('like', 'posted_near_you', 'post_held') THEN note.ref
             WHEN note.type = 'comment' THEN (SELECT comment.post_id FROM app.comments AS comment WHERE comment.id = note.ref)
           END,
           'comment', CASE WHEN note.type = 'comment' THEN note.ref END,
           'place', CASE WHEN note.type = 'did_you_go' THEN note.ref END
         ),
         pg_catalog.row_number() OVER (ORDER BY note.created_at DESC, note.id DESC)::integer
  FROM app.notifications AS note
  LEFT JOIN app.members AS actor ON actor.id = note.actor_id
  WHERE note.member_id = v_member
    AND note.created_at > pg_catalog.now() - interval '90 days'
    AND (v_after IS NULL OR (note.created_at, note.id) < (v_after_at, v_after_id))
    AND private.notification_showable(note)
  ORDER BY note.created_at DESC, note.id DESC
  LIMIT 51;

  SELECT pg_catalog.count(*)::integer INTO v_count FROM pg_temp.notification_page;
  SELECT COALESCE(pg_catalog.jsonb_agg(page.item ORDER BY page.n), '[]'::jsonb) INTO v_rows
  FROM pg_temp.notification_page AS page WHERE page.n <= 50;
  SELECT page.id, page.created_at INTO v_last FROM pg_temp.notification_page AS page WHERE page.n = 50;

  IF v_after IS NULL AND (api.get_app_config() ->> 'read_only') IS NOT DISTINCT FROM 'false' THEN
    UPDATE app.notifications SET seen = true WHERE member_id = v_member AND NOT seen;
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'notifications', v_rows,
    'next', CASE WHEN v_count > 50
      THEN private.encode_cursor('notifications', pg_catalog.jsonb_build_object('c', v_last.created_at::text, 'i', v_last.id::text))
    END
  );
END;
$function$;

-- Sets the types the member has switched off (FR-NOT-02): the whole list each time, any of
-- FR-NOT-01's seven; an empty list switches everything on. Anything else is a bad request.
-- {"status": "saved", "notifications_off": [...]} or {"status": "read_only"}.
CREATE FUNCTION api.set_notification_prefs(p_off text[])
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_off text[];
BEGIN
  IF p_off IS NULL OR pg_catalog.array_position(p_off, NULL) IS NOT NULL OR NOT p_off <@ ARRAY[
    'new_follower', 'follow_request', 'follow_back', 'like', 'comment', 'posted_near_you', 'did_you_go'
  ] THEN
    PERFORM private.bad_request();
  END IF;
  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  PERFORM private.check_rate(v_member::text, 'notification_settings');
  SELECT COALESCE(pg_catalog.array_agg(DISTINCT kind ORDER BY kind), '{}') INTO v_off FROM pg_catalog.unnest(p_off) AS kind;
  INSERT INTO app.notification_prefs (member_id, off_types) VALUES (v_member, v_off)
  ON CONFLICT (member_id) DO UPDATE SET off_types = EXCLUDED.off_types;
  RETURN pg_catalog.jsonb_build_object('status', 'saved', 'notifications_off', pg_catalog.to_jsonb(v_off));
END;
$function$;

-- Registers this phone's push token for the member, at sign-in (§4.4). A token held by another
-- member moves to this one, logged as removed from them (push_token_removed), so a shared phone
-- only ever gets the signed-in member's pushes. Past 10 phones the longest unseen goes, logged the
-- same way. A token that isn't an Expo push token is a bad request.
-- {"status": "registered"} or {"status": "read_only"}.
CREATE FUNCTION api.register_push_token(p_token text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_device record;
  v_stored integer := 0;
BEGIN
  IF p_token IS NULL OR p_token !~ '^Expo(nent)?PushToken\[[A-Za-z0-9_-]{8,200}\]$' THEN
    PERFORM private.bad_request();
  END IF;
  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;
  PERFORM private.check_rate(v_member::text, 'notification_settings');

  -- Twice at most: if another member registers the same phone at the same moment, the second
  -- pass moves it here (DB-44 review M2); if even that loses, the app is told to try again.
  FOR v_pass IN 1..2 LOOP
    FOR v_device IN
      SELECT device.id, device.member_id FROM app.push_tokens AS device
      WHERE device.token = p_token AND device.member_id <> v_member
      FOR UPDATE
    LOOP
      DELETE FROM app.push_tokens WHERE id = v_device.id;
      PERFORM private.log_revocation('push_token_removed', ARRAY[v_device.member_id, v_device.id]);
    END LOOP;
    INSERT INTO app.push_tokens AS device (member_id, token, last_seen_at) VALUES (v_member, p_token, pg_catalog.clock_timestamp())
    ON CONFLICT (token) DO UPDATE SET last_seen_at = pg_catalog.clock_timestamp()
    WHERE device.member_id = EXCLUDED.member_id;
    GET DIAGNOSTICS v_stored = ROW_COUNT;
    EXIT WHEN v_stored = 1;
  END LOOP;
  IF v_stored <> 1 THEN
    RAISE EXCEPTION 'register_push_token: token taken at the same moment' USING ERRCODE = '40001';
  END IF;

  FOR v_device IN
    SELECT device.id FROM app.push_tokens AS device
    WHERE device.member_id = v_member
    ORDER BY device.last_seen_at DESC, device.id DESC
    OFFSET 10
  LOOP
    DELETE FROM app.push_tokens WHERE id = v_device.id;
    PERFORM private.log_revocation('push_token_removed', ARRAY[v_member, v_device.id]);
  END LOOP;
  RETURN pg_catalog.jsonb_build_object('status', 'registered');
END;
$function$;

-- Removes this phone's token from the member at sign-out, so the phone gets no more of their
-- pushes. Works while the app is read-only too, and is never rate-limited: signing out takes
-- access away (DB-44 review L1). Removing a token that isn't theirs, or isn't there, is the same
-- as removing it. {"status": "removed"}.
CREATE FUNCTION api.remove_push_token(p_token text)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_member();
  v_id uuid;
BEGIN
  IF p_token IS NULL OR pg_catalog.length(p_token) > 300 THEN
    PERFORM private.bad_request();
  END IF;
  DELETE FROM app.push_tokens WHERE token = p_token AND member_id = v_member RETURNING id INTO v_id;
  IF v_id IS NOT NULL THEN
    PERFORM private.log_revocation('push_token_removed', ARRAY[v_member, v_id]);
  END IF;
  RETURN pg_catalog.jsonb_build_object('status', 'removed');
END;
$function$;

-- For the `jobs` function (BE-07), with the service key: up to p_limit pushes to send, each hidden
-- from other runs for 60 seconds. Each: the queue message, the notification's ID and type (for
-- the generic text, FR-NOT-03) and the member's phones. A push whose notification the member may
-- no longer see (T-23), whose type they switched off while it waited (DB-44 review L2), or whose
-- member left or has no phone, is dropped here; one tried over 10 times is archived for the health
-- check. [{message, notification, type, tokens}, ...].
CREATE FUNCTION admin_api.claim_pushes(p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_message record;
  v_note app.notifications%ROWTYPE;
  v_tokens text[];
  v_result jsonb := '[]'::jsonb;
BEGIN
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 500 THEN
    PERFORM private.bad_request();
  END IF;
  FOR v_message IN SELECT message.msg_id, message.read_ct, message.message FROM pgmq.read('push', 60, p_limit) AS message LOOP
    IF v_message.read_ct > 10 THEN
      PERFORM pgmq.archive('push', v_message.msg_id);
      CONTINUE;
    END IF;
    v_note := NULL;
    v_tokens := NULL;
    IF pg_catalog.jsonb_typeof(v_message.message -> 'notification') = 'string'
      AND (v_message.message ->> 'notification') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    THEN
      SELECT * INTO v_note FROM app.notifications AS note WHERE note.id = (v_message.message ->> 'notification')::uuid;
    END IF;
    IF v_note.id IS NOT NULL
      AND EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = v_note.member_id AND member.status = 'active')
      AND NOT EXISTS (
        SELECT 1 FROM app.notification_prefs AS prefs
        WHERE prefs.member_id = v_note.member_id AND v_note.type = ANY (prefs.off_types)
      )
      AND private.notification_showable(v_note)
    THEN
      SELECT pg_catalog.array_agg(device.token ORDER BY device.last_seen_at DESC) INTO v_tokens
      FROM app.push_tokens AS device WHERE device.member_id = v_note.member_id;
    END IF;
    IF v_tokens IS NULL THEN
      PERFORM pgmq.delete('push', v_message.msg_id);
      CONTINUE;
    END IF;
    v_result := v_result || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
      'message', v_message.msg_id, 'notification', v_note.id, 'type', v_note.type, 'tokens', pg_catalog.to_jsonb(v_tokens)
    ));
  END LOOP;
  RETURN v_result;
END;
$function$;

-- The `jobs` function confirms the pushes it handed to Expo; those messages are deleted. Returns
-- how many.
CREATE FUNCTION admin_api.finish_pushes(p_messages bigint[])
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_count integer;
BEGIN
  IF p_messages IS NULL OR pg_catalog.cardinality(p_messages) NOT BETWEEN 1 AND 500 THEN
    PERFORM private.bad_request();
  END IF;
  SELECT pg_catalog.count(*)::integer INTO v_count FROM pgmq.delete('push', p_messages);
  RETURN v_count;
END;
$function$;

-- `push_receipts` (BE-07) removes tokens Expo says are dead (DeviceNotRegistered), each logged
-- push_token_removed. Returns how many.
CREATE FUNCTION admin_api.remove_push_tokens(p_tokens text[])
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_device record;
  v_count integer := 0;
BEGIN
  IF p_tokens IS NULL OR pg_catalog.cardinality(p_tokens) NOT BETWEEN 1 AND 500 THEN
    PERFORM private.bad_request();
  END IF;
  FOR v_device IN DELETE FROM app.push_tokens WHERE token = ANY (p_tokens) RETURNING id, member_id LOOP
    PERFORM private.log_revocation('push_token_removed', ARRAY[v_device.member_id, v_device.id]);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

-- For the `jobs` function: up to p_limit safety alerts to push and email to both founders, hidden
-- from other runs for 60 seconds. [{message, alert, kind, ref}, ...]; no member data.
CREATE FUNCTION admin_api.claim_founder_alerts(p_limit integer)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_message record;
  v_alert app.founder_alerts%ROWTYPE;
  v_result jsonb := '[]'::jsonb;
BEGIN
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
    PERFORM private.bad_request();
  END IF;
  FOR v_message IN SELECT message.msg_id, message.message FROM pgmq.read('founder_alerts', 60, p_limit) AS message LOOP
    v_alert := NULL;
    IF pg_catalog.jsonb_typeof(v_message.message -> 'alert') = 'string'
      AND (v_message.message ->> 'alert') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    THEN
      SELECT * INTO v_alert FROM app.founder_alerts AS alert WHERE alert.id = (v_message.message ->> 'alert')::uuid;
    END IF;
    IF v_alert.id IS NULL THEN
      PERFORM pgmq.delete('founder_alerts', v_message.msg_id);
      CONTINUE;
    END IF;
    v_result := v_result || pg_catalog.jsonb_build_array(pg_catalog.jsonb_build_object(
      'message', v_message.msg_id, 'alert', v_alert.id, 'kind', v_alert.kind, 'ref', v_alert.ref
    ));
  END LOOP;
  RETURN v_result;
END;
$function$;

-- The `jobs` function confirms the alerts it pushed and emailed to both founders; they are marked
-- sent and their messages deleted. One it couldn't send stays in the queue, comes back after 60
-- seconds, and shows in the health check. Returns how many.
CREATE FUNCTION admin_api.finish_founder_alerts(p_messages bigint[])
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_count integer;
BEGIN
  IF p_messages IS NULL OR pg_catalog.cardinality(p_messages) NOT BETWEEN 1 AND 100 THEN
    PERFORM private.bad_request();
  END IF;
  UPDATE app.founder_alerts AS alert SET sent_at = pg_catalog.now()
  FROM pgmq.q_founder_alerts AS message
  WHERE message.msg_id = ANY (p_messages)
    AND pg_catalog.jsonb_typeof(message.message -> 'alert') = 'string'
    AND alert.id::text = message.message ->> 'alert'
    AND alert.sent_at IS NULL;
  SELECT pg_catalog.count(*)::integer INTO v_count FROM pgmq.delete('founder_alerts', p_messages);
  RETURN v_count;
END;
$function$;

-- DB-15's daily clean-up, with DB-44's retention steps added at the end.
CREATE OR REPLACE FUNCTION private.cleanup()
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_result jsonb := '{}'::jsonb;
  v_failed text[] := '{}';
  v_count integer;
BEGIN
  BEGIN
    DELETE FROM auth.users AS login
    WHERE login.id IN (
      SELECT candidate.id
      FROM auth.users AS candidate
      WHERE GREATEST(candidate.created_at, COALESCE(candidate.last_sign_in_at, candidate.created_at))
              < pg_catalog.now() - interval '7 days'
        AND COALESCE(candidate.phone, '') <> ''
        AND NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = candidate.id)
        AND NOT EXISTS (SELECT 1 FROM auth.mfa_factors AS factor WHERE factor.user_id = candidate.id)
      FOR UPDATE OF candidate SKIP LOCKED
    )
      AND NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = login.id);
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('logins_without_profile', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: logins step failed with %', SQLSTATE;
    v_failed := v_failed || 'logins_without_profile';
  END;

  BEGIN
    -- Unused invites a day past expiry (revoked ones included): nobody can use them any more.
    DELETE FROM app.invites AS invite
    WHERE invite.used_by IS NULL AND invite.used_at IS NULL
      AND invite.expires_at < pg_catalog.now() - interval '1 day';
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('expired_invites', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: invites step failed with %', SQLSTATE;
    v_failed := v_failed || 'expired_invites';
  END;

  BEGIN
    DELETE FROM app.age_refusals AS refusal WHERE refusal.refused_until < pg_catalog.now();
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('age_refusals', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: age refusals step failed with %', SQLSTATE;
    v_failed := v_failed || 'age_refusals';
  END;

  BEGIN
    v_result := v_result || pg_catalog.jsonb_build_object('rate_buckets', private.purge_rate_buckets());
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: rate buckets step failed with %', SQLSTATE;
    v_failed := v_failed || 'rate_buckets';
  END;

  BEGIN
    v_result := v_result || pg_catalog.jsonb_build_object('unattached_photos', private.expire_unattached_photos());
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: photos step failed with %', SQLSTATE;
    v_failed := v_failed || 'unattached_photos';
  END;

  BEGIN
    -- DB-44: notifications past their 90 days (proposed, Tolu to confirm).
    DELETE FROM app.notifications AS note WHERE note.created_at < pg_catalog.now() - interval '90 days';
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('old_notifications', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: notifications step failed with %', SQLSTATE;
    v_failed := v_failed || 'old_notifications';
  END;

  BEGIN
    -- DB-44: founder alerts 30 days after they were sent or held back.
    DELETE FROM app.founder_alerts AS alert
    WHERE alert.sent_at < pg_catalog.now() - interval '30 days'
       OR (NOT alert.queued AND alert.created_at < pg_catalog.now() - interval '30 days');
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('old_founder_alerts', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: founder alerts step failed with %', SQLSTATE;
    v_failed := v_failed || 'old_founder_alerts';
  END;

  RETURN v_result || pg_catalog.jsonb_build_object('failed', pg_catalog.to_jsonb(v_failed));
END;
$function$;

-- DB-57's health facts, with the queues added (BE-11).
CREATE OR REPLACE FUNCTION private.health_facts()
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.jsonb_build_object(
    'posts_overdue', (
      SELECT pg_catalog.count(*) FROM app.posts AS post
      WHERE post.status = 'scheduled' AND post.publish_at < pg_catalog.now() - interval '5 minutes'
    ),
    'oldest_overdue_minutes', (
      SELECT pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now() - pg_catalog.min(post.publish_at)) / 60)::integer
      FROM app.posts AS post WHERE post.status = 'scheduled' AND post.publish_at < pg_catalog.now()
    ),
    'posts_publish_failed', (SELECT pg_catalog.count(*) FROM app.posts AS post WHERE post.held_reason = 'publish_failed'),
    'cron_failures_last_hour', (
      SELECT pg_catalog.count(*) FROM cron.job_run_details AS run
      WHERE run.status = 'failed' AND run.start_time > pg_catalog.now() - interval '1 hour'
    ),
    'minutes_since_publish_job', (
      SELECT pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now() - pg_catalog.max(run.end_time)) / 60)::integer
      FROM cron.job_run_details AS run
      JOIN cron.job AS job ON job.jobid = run.jobid
      WHERE job.jobname = 'publish_due_posts' AND run.status = 'succeeded'
    ),
    'minutes_since_stats_refresh', (
      SELECT pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now() - pg_catalog.max(run.end_time)) / 60)::integer
      FROM cron.job_run_details AS run
      JOIN cron.job AS job ON job.jobid = run.jobid
      WHERE job.jobname = 'refresh_place_stats' AND run.status = 'succeeded'
    ),
    -- DB-44: the push and founder-alert queues (§4.8: alert when the oldest message is over 10
    -- minutes old or one has been read over 5 times).
    'queue_oldest_minutes', (
      SELECT pg_catalog.floor(EXTRACT(epoch FROM pg_catalog.now() - pg_catalog.min(message.enqueued_at)) / 60)::integer
      FROM (
        SELECT queued.enqueued_at FROM pgmq.q_push AS queued
        UNION ALL SELECT queued.enqueued_at FROM pgmq.q_founder_alerts AS queued
      ) AS message
    ),
    'queue_messages_read_over_5', (
      SELECT pg_catalog.count(*)
      FROM (
        SELECT queued.read_ct FROM pgmq.q_push AS queued
        UNION ALL SELECT queued.read_ct FROM pgmq.q_founder_alerts AS queued
      ) AS message
      WHERE message.read_ct > 5
    ),
    'pushes_given_up_last_day', (
      SELECT pg_catalog.count(*) FROM pgmq.a_push AS archived WHERE archived.archived_at > pg_catalog.now() - interval '1 day'
    ),
    'founder_alerts_unsent', (
      SELECT pg_catalog.count(*) FROM app.founder_alerts AS alert
      WHERE alert.queued AND alert.sent_at IS NULL AND alert.created_at < pg_catalog.now() - interval '5 minutes'
    ),
    'founder_alerts_held_back_last_day', (
      SELECT pg_catalog.count(*) FROM app.founder_alerts AS alert
      WHERE NOT alert.queued AND alert.created_at > pg_catalog.now() - interval '1 day'
    ),
    'accounts_overdue_for_purge', NULL::integer,
    'database_bytes', pg_catalog.pg_database_size(pg_catalog.current_database())
  );
$function$;

-- DB-12's own_settings, with the switched-off notification types added (FR-SET-01).
CREATE OR REPLACE FUNCTION private.own_settings(p_member uuid)
RETURNS jsonb
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.jsonb_build_object(
    'username', member.username,
    'display_name', member.display_name,
    'bio', member.bio,
    'home_city', member.home_city,
    'account_type', CASE WHEN member.is_private THEN 'private' ELSE 'public' END,
    'interests', pg_catalog.to_jsonb(details.interests),
    'time_zone', details.time_zone,
    'username_next_change_on', CASE
      WHEN private.lagos_date() < private.lagos_date(member.username_changed_at + interval '30 days')
      THEN private.lagos_date(member.username_changed_at + interval '30 days')
    END,
    'strikes', details.strikes,
    'posting_paused_until', CASE
      WHEN details.posting_paused_until > pg_catalog.now() THEN private.lagos_date(details.posting_paused_until)
    END,
    'rating_restricted_until', CASE
      WHEN details.rating_restricted_until > pg_catalog.now() THEN private.lagos_date(details.rating_restricted_until)
    END,
    'notifications_off', pg_catalog.to_jsonb(COALESCE(
      (SELECT prefs.off_types FROM app.notification_prefs AS prefs WHERE prefs.member_id = member.id), '{}'::text[]
    ))
  )
  FROM app.members AS member
  JOIN app.member_private AS details ON details.member_id = member.id
  WHERE member.id = p_member;
$function$;

REVOKE ALL ON FUNCTION
  private.member_clock(text, timestamptz),
  private.in_quiet_hours(text, timestamptz),
  private.notification_showable(app.notifications),
  private.notify(uuid, text, uuid, uuid),
  private.alert_founders(text, uuid),
  api.get_notifications(text),
  api.set_notification_prefs(text[]),
  api.register_push_token(text),
  api.remove_push_token(text),
  admin_api.claim_pushes(integer),
  admin_api.finish_pushes(bigint[]),
  admin_api.remove_push_tokens(text[]),
  admin_api.claim_founder_alerts(integer),
  admin_api.finish_founder_alerts(bigint[])
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION
  api.get_notifications(text),
  api.set_notification_prefs(text[]),
  api.register_push_token(text),
  api.remove_push_token(text)
TO authenticated;
GRANT EXECUTE ON FUNCTION
  admin_api.claim_pushes(integer),
  admin_api.finish_pushes(bigint[]),
  admin_api.remove_push_tokens(text[]),
  admin_api.claim_founder_alerts(integer),
  admin_api.finish_founder_alerts(bigint[])
TO service_role;

COMMIT;
