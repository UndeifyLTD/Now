-- DB-46: analytics in our own database (analytics plan; system architecture AD-15; FR-TEAM-02,
-- FR-TEAM-03, NFR-MAINT-02, NFR-PRIV-07, FR-POST-20). Server facts come from triggers and from
-- the features' own private.log_event calls; interface events from the phone through
-- api.log_ui_events; share-page opens from the `edge` function with no identity. An event never
-- carries a member ID, name, username, phone, free text or exact location: only analytics_id, a
-- keyed hash of the member (HMAC, key in Vault), their cohort, a date, and short coded values. An
-- event can never break the feature that logs it. The weekly report keeps the six beta measures
-- and place depth, with founders, team and founding posters left out; on the beta data-deletion
-- date the event rows go and the reports stay. Drafted by Claude for Tolu, 2026-10-23.
BEGIN;

-- Phone events: 120 calls an hour a member; guests' app opens through the edge function, 5,000
-- an hour in all; share-page opens 20,000 an hour in all (proposed, Tolu to confirm). The guest
-- and share-page limits are a backstop for the whole service: the edge function never passes a
-- visitor's address on (DB-19), so per-visitor limits are AWS WAF's (DB-46 review H2).
INSERT INTO app.rate_limits (action, max_count, window_seconds) VALUES
  ('ui_events', 120, 3600),
  ('ui_events_guest', 5000, 3600),
  ('share_page_open', 20000, 3600)
ON CONFLICT (action) DO NOTHING;

-- One row per event. analytics_id is null for a guest or a share-page open. at, the exact time, is
-- kept only while analytics.settings.exact_times is on (the beta, whose rows are all deleted on
-- the data-deletion date; AD-15): events kept after launch have their date only.
CREATE TABLE analytics.events (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name text NOT NULL CHECK (name ~ '^[a-z_]{2,40}$'),
  analytics_id text CHECK (analytics_id ~ '^[0-9a-f]{64}$'),
  cohort text CHECK (cohort IN ('member', 'founding_poster', 'team')),
  props jsonb NOT NULL DEFAULT '{}' CHECK (pg_catalog.jsonb_typeof(props) = 'object'),
  on_date date NOT NULL,
  at timestamptz
);
CREATE INDEX events_name_idx ON analytics.events (name, on_date);
CREATE INDEX events_member_idx ON analytics.events (analytics_id, name) WHERE analytics_id IS NOT NULL;
CREATE INDEX events_date_idx ON analytics.events (on_date);

-- One row: whether exact times are kept. On for the beta; a founder turns it off at public launch.
CREATE TABLE analytics.settings (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  exact_times boolean NOT NULL DEFAULT true
);
INSERT INTO analytics.settings DEFAULT VALUES;

-- Turning exact times off (at public launch) also clears the times already kept, so no event
-- that stays can be joined back to a sign-up, follow or publish time (AD-15, RV3-11; DB-46 review
-- M3).
CREATE FUNCTION private.analytics_times_off()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF NOT NEW.exact_times THEN
    UPDATE analytics.events SET at = NULL WHERE at IS NOT NULL;
  END IF;
  RETURN NULL;
END;
$function$;
CREATE TRIGGER analytics_times_off AFTER UPDATE OF exact_times ON analytics.settings
FOR EACH ROW EXECUTE FUNCTION private.analytics_times_off();

-- The weekly report for both founders (analytics plan §4): the measures as counts and shares.
-- These are the weekly totals kept after the beta's events are deleted.
CREATE TABLE analytics.weekly_reports (
  week_end date PRIMARY KEY,
  report jsonb NOT NULL,
  made_at timestamptz NOT NULL DEFAULT pg_catalog.now()
);

DO $do$
DECLARE
  v_table text;
BEGIN
  FOREACH v_table IN ARRAY ARRAY['events', 'settings', 'weekly_reports'] LOOP
    EXECUTE pg_catalog.format('ALTER TABLE analytics.%I ENABLE ROW LEVEL SECURITY', v_table);
    EXECUTE pg_catalog.format(
      'CREATE POLICY %I ON analytics.%I FOR ALL TO anon, authenticated, service_role USING (false) WITH CHECK (false)',
      v_table || '_no_direct_api_access',
      v_table
    );
    EXECUTE pg_catalog.format('REVOKE ALL ON TABLE analytics.%I FROM PUBLIC, anon, authenticated, service_role', v_table);
  END LOOP;
END;
$do$;

-- The analytics key, made inside the database so its value never appears in Git or the
-- migration history. Deleting it alone doesn't unlink events (AD-15), so it is never the plan.
DO $do$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM vault.secrets AS secret WHERE secret.name = 'analytics_key') THEN
    PERFORM vault.create_secret(
      pg_catalog.encode(extensions.gen_random_bytes(32), 'hex'),
      'analytics_key',
      'NOW keyed hash of member IDs for analytics events (DB-46, AD-15)'
    );
  END IF;
END;
$do$;

-- analytics_id: HMAC-SHA256 of the member ID under the analytics key, as hex; null without a key.
CREATE FUNCTION private.analytics_id(p_member uuid)
RETURNS text
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.encode(extensions.hmac(p_member::text, secret.decrypted_secret, 'sha256'), 'hex')
  FROM vault.decrypted_secrets AS secret
  WHERE secret.name = 'analytics_key' AND p_member IS NOT NULL AND secret.decrypted_secret IS NOT NULL;
$function$;

-- The events NOW records (analytics plan §2). signup_completed is recorded as profile_created.
CREATE FUNCTION private.analytics_event_names()
RETURNS text[]
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT ARRAY[
    'app_opened', 'profile_created', 'profile_updated', 'invite_link_created', 'follow_created', 'follow_removed',
    'save_created', 'save_removed', 'been_here_tapped', 'post_created', 'post_published', 'post_held',
    'comment_created', 'like_created', 'share_link_created', 'share_page_opened', 'share_in_received',
    'share_in_resolved', 'ai_search_used', 'ai_answer_reported', 'did_you_go_answered', 'report_submitted',
    'place_added', 'place_approved', 'post_place_changed', 'place_problem_reported'
  ];
$function$;

-- Properties are short codes only, so no free text or location can be stored (analytics plan §1):
-- an object of at most 12 keys, each a short lower-case name, each value true/false, a number, null
-- or a code of lower-case letters, digits and underscores up to 40 characters.
CREATE FUNCTION private.analytics_props_ok(p_props jsonb)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF p_props IS NULL OR pg_catalog.jsonb_typeof(p_props) <> 'object' THEN
    RETURN false;
  END IF;
  RETURN (SELECT pg_catalog.count(*) FROM pg_catalog.jsonb_object_keys(p_props)) <= 12
    AND NOT EXISTS (
      SELECT 1 FROM pg_catalog.jsonb_each(p_props) AS prop
      WHERE prop.key !~ '^[a-z_]{1,40}$'
        OR NOT (
          pg_catalog.jsonb_typeof(prop.value) IN ('boolean', 'number', 'null')
          OR (pg_catalog.jsonb_typeof(prop.value) = 'string' AND (prop.value #>> '{}') ~ '^[a-z0-9_]{1,40}$')
        )
    );
END;
$function$;

-- What the phone may say about its own events (analytics plan §2; DB-46 review M2): exactly these
-- properties and values, or nothing. The platform is never the phone's to set here; log_event adds
-- it from the request.
CREATE FUNCTION private.ui_event_props(p_name text, p_props jsonb)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT CASE p_name
    WHEN 'share_in_received' THEN CASE
      WHEN p_props ->> 'source' IN ('tiktok', 'instagram') THEN pg_catalog.jsonb_build_object('source', p_props ->> 'source')
      ELSE '{}'::jsonb
    END
    WHEN 'share_in_resolved' THEN CASE
      WHEN p_props ->> 'outcome' IN ('suggestion_picked', 'searched', 'place_added', 'abandoned')
      THEN pg_catalog.jsonb_build_object('outcome', p_props ->> 'outcome')
      ELSE '{}'::jsonb
    END
    ELSE '{}'::jsonb
  END
  WHERE pg_catalog.jsonb_typeof(p_props) = 'object';
$function$;

-- The real log_event, replacing DB-17's stub. p_member is who it is about; left out, the signed-in
-- member. Nothing is kept for an unknown event, properties that aren't short codes, or a bulk job
-- (imports, restores, seed data) with no member signed in. The phone's platform (the app's
-- x-now-platform header: android or ios) is added, for the photo-location share per platform
-- (FR-POST-20). Any failure is logged without its details and swallowed: analytics never breaks a
-- feature.
DROP FUNCTION private.log_event(text, jsonb);
CREATE FUNCTION private.log_event(p_name text, p_props jsonb, p_member uuid DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_claims jsonb;
  v_member uuid;
  v_platform text;
  v_props jsonb := COALESCE(p_props, '{}'::jsonb);
BEGIN
  BEGIN
    v_claims := COALESCE(NULLIF(pg_catalog.current_setting('request.jwt.claims', true), ''), '{}')::jsonb;
    IF COALESCE(pg_catalog.current_setting('now.bulk_mode', true), '') = 'on' AND (v_claims ->> 'sub') IS NULL THEN
      RETURN;
    END IF;
    IF p_name IS NULL OR NOT p_name = ANY (private.analytics_event_names()) OR NOT private.analytics_props_ok(v_props) THEN
      RAISE LOG 'log_event: event dropped (unknown name or properties not allowed)';
      RETURN;
    END IF;
    v_member := COALESCE(p_member, auth.uid());
    v_platform := pg_catalog.lower(NULLIF(pg_catalog.current_setting('request.headers', true), '')::jsonb ->> 'x-now-platform');
    IF v_platform IN ('android', 'ios') AND NOT v_props ? 'platform' THEN
      v_props := v_props || pg_catalog.jsonb_build_object('platform', v_platform);
    END IF;
    INSERT INTO analytics.events (name, analytics_id, cohort, props, on_date, at)
    SELECT p_name, private.analytics_id(member.id), member.cohort, v_props, private.lagos_date(),
           CASE WHEN settings.exact_times THEN pg_catalog.now() END
    FROM analytics.settings AS settings
    LEFT JOIN app.members AS member ON member.id = v_member;
  EXCEPTION
    WHEN OTHERS THEN
      RAISE LOG 'log_event: event not stored (%)', SQLSTATE;
  END;
END;
$function$;

-- Server facts from triggers (AD-15).
CREATE FUNCTION private.analytics_facts()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  -- A delete made by a cascade (an account or place going) is nobody's act (DB-46 review M4): by
  -- then the account or place is gone, so the row's other end no longer exists. (Foreign-key
  -- cascades don't raise pg_trigger_depth, so that can't tell.)
  -- plpgsql reads every field an expression names before running it, so each table's fields are
  -- named only in that table's branch.
  IF TG_OP = 'DELETE' AND TG_TABLE_NAME = 'saves' THEN
    IF NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = OLD.member_id)
      OR NOT EXISTS (SELECT 1 FROM app.places AS place WHERE place.id = OLD.place_id)
    THEN
      RETURN NULL;
    END IF;
  ELSIF TG_OP = 'DELETE' AND TG_TABLE_NAME = 'follows' THEN
    IF NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = OLD.follower_id)
      OR NOT EXISTS (SELECT 1 FROM app.members AS member WHERE member.id = OLD.followed_id)
    THEN
      RETURN NULL;
    END IF;
  END IF;
  CASE TG_TABLE_NAME
    WHEN 'saves' THEN
      IF TG_OP = 'INSERT' THEN
        PERFORM private.log_event('save_created', '{}', NEW.member_id);
      ELSE
        PERFORM private.log_event('save_removed', '{}', OLD.member_id);
      END IF;
    WHEN 'been_here' THEN
      PERFORM private.log_event('been_here_tapped', pg_catalog.jsonb_build_object('from_did_you_go', NEW.source = 'did_you_go'), NEW.member_id);
    WHEN 'follows' THEN
      IF TG_OP = 'INSERT' THEN
        PERFORM private.log_event('follow_created', pg_catalog.jsonb_build_object(
          'became_friends', EXISTS (
            SELECT 1 FROM app.follows AS back WHERE back.follower_id = NEW.followed_id AND back.followed_id = NEW.follower_id
          )
        ), NEW.follower_id);
      ELSE
        PERFORM private.log_event('follow_removed', '{}', OLD.follower_id);
      END IF;
    WHEN 'likes' THEN
      PERFORM private.log_event('like_created', '{}', NEW.member_id);
    WHEN 'comments' THEN
      PERFORM private.log_event('comment_created', '{}', NEW.author_id);
    WHEN 'invites' THEN
      PERFORM private.log_event('invite_link_created', '{}', NEW.inviter_id);
    WHEN 'places' THEN
      IF TG_OP = 'INSERT' AND NEW.source = 'member' THEN
        PERFORM private.log_event('place_added', '{}', NEW.added_by);
      ELSIF TG_OP = 'UPDATE' AND OLD.status = 'pending' AND NEW.status = 'live' AND NEW.source = 'member' THEN
        -- The team's act, so nobody's event; who added it is never needed here.
        PERFORM private.log_event('place_approved', '{}', '00000000-0000-0000-0000-000000000000'::uuid);
      END IF;
    WHEN 'posts' THEN
      IF NEW.status = 'held' AND (TG_OP = 'INSERT' OR OLD.status IS DISTINCT FROM 'held') THEN
        PERFORM private.log_event('post_held', pg_catalog.jsonb_build_object('reason', COALESCE(NEW.held_reason, 'unknown')), NEW.author_id);
      END IF;
  END CASE;
  RETURN NULL;
END;
$function$;

CREATE TRIGGER analytics_facts AFTER INSERT OR DELETE ON app.saves
FOR EACH ROW EXECUTE FUNCTION private.analytics_facts();
CREATE TRIGGER analytics_facts AFTER INSERT ON app.been_here
FOR EACH ROW EXECUTE FUNCTION private.analytics_facts();
CREATE TRIGGER analytics_facts AFTER INSERT OR DELETE ON app.follows
FOR EACH ROW EXECUTE FUNCTION private.analytics_facts();
CREATE TRIGGER analytics_facts AFTER INSERT ON app.likes
FOR EACH ROW EXECUTE FUNCTION private.analytics_facts();
CREATE TRIGGER analytics_facts AFTER INSERT ON app.comments
FOR EACH ROW EXECUTE FUNCTION private.analytics_facts();
CREATE TRIGGER analytics_facts AFTER INSERT ON app.invites
FOR EACH ROW EXECUTE FUNCTION private.analytics_facts();
CREATE TRIGGER analytics_facts AFTER INSERT OR UPDATE OF status ON app.places
FOR EACH ROW EXECUTE FUNCTION private.analytics_facts();
CREATE TRIGGER analytics_facts AFTER INSERT OR UPDATE OF status ON app.posts
FOR EACH ROW EXECUTE FUNCTION private.analytics_facts();

-- Interface events from the phone (AD-15): up to 20 a call, [{name, props}]. Members may send
-- app_opened, share_link_created, share_in_received and share_in_resolved, with only the
-- properties private.ui_event_props allows; a guest, through the edge function, one app_opened a
-- call (with is_member false). The day's first app_opened per member is kept, the rest dropped
-- (repeat use counts days), and at most 50 share events a member a day. Anything else in the
-- batch is dropped, never an error, so an old app can't fail on a renamed event. Times come from
-- the server.
-- {"accepted": n}. A batch that isn't 1 to 20 objects is a bad request.
CREATE FUNCTION api.log_ui_events(p_events jsonb)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid := private.require_edge_or_member();
  v_event jsonb;
  v_name text;
  v_accepted integer := 0;
  v_analytics_id text;
BEGIN
  IF pg_catalog.jsonb_typeof(p_events) IS DISTINCT FROM 'array' OR pg_catalog.jsonb_array_length(p_events) NOT BETWEEN 1 AND 20 THEN
    PERFORM private.bad_request();
  END IF;
  IF v_member IS NULL THEN
    -- One bucket for all guests (DB-46 review H1: check_rate takes only IDs or keyed hashes).
    PERFORM private.check_rate('00000000-0000-0000-0000-000000000000', 'ui_events_guest');
  ELSE
    PERFORM private.check_rate(v_member::text, 'ui_events');
    v_analytics_id := private.analytics_id(v_member);
  END IF;
  FOR v_event IN SELECT value FROM pg_catalog.jsonb_array_elements(p_events) LOOP
    IF pg_catalog.jsonb_typeof(v_event) <> 'object' THEN
      CONTINUE;
    END IF;
    v_name := v_event ->> 'name';
    IF v_member IS NULL THEN
      IF v_name = 'app_opened' AND v_accepted = 0 THEN
        PERFORM private.log_event('app_opened', '{"is_member": false}');
        v_accepted := 1;
      END IF;
      CONTINUE;
    END IF;
    IF v_name = 'app_opened' THEN
      IF NOT EXISTS (
        SELECT 1 FROM analytics.events AS event
        WHERE event.analytics_id = v_analytics_id AND event.name = 'app_opened' AND event.on_date = private.lagos_date()
      ) THEN
        PERFORM private.log_event('app_opened', '{"is_member": true}', v_member);
        v_accepted := v_accepted + 1;
      END IF;
    ELSIF v_name IN ('share_link_created', 'share_in_received', 'share_in_resolved')
      AND (
        SELECT pg_catalog.count(*) FROM analytics.events AS event
        WHERE event.analytics_id = v_analytics_id AND event.on_date = private.lagos_date()
          AND event.name IN ('share_link_created', 'share_in_received', 'share_in_resolved')
      ) < 50
    THEN
      PERFORM private.log_event(v_name, COALESCE(private.ui_event_props(v_name, v_event -> 'props'), '{}'::jsonb), v_member);
      v_accepted := v_accepted + 1;
    END IF;
  END LOOP;
  RETURN pg_catalog.jsonb_build_object('accepted', v_accepted);
END;
$function$;

-- For the `edge` function: someone opened a shared place page (analytics plan §2), with no
-- identity at all; p_has_app is whether the page found the app installed, if it knows.
CREATE FUNCTION api.log_share_page_open(p_has_app boolean DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  PERFORM private.require_edge();
  PERFORM private.check_rate('00000000-0000-0000-0000-000000000000', 'share_page_open');
  PERFORM private.log_event('share_page_opened', pg_catalog.jsonb_build_object('has_app', p_has_app),
    '00000000-0000-0000-0000-000000000000'::uuid);
END;
$function$;

-- The weekly report (analytics plan §3, §4) for the week ending p_week_end (exclusive, a Lagos
-- date), kept in analytics.weekly_reports. Every measure counts beta members only: cohort
-- 'member', so founders, team and founding posters are left out (FR-TEAM-03), and no banned
-- account. Each is {members, count, share}:
--   activation  joined at least a day before the week ended; a follow, save or post within 24
--               hours of joining (within a day of the joining date once exact times are off)
--   posting     joined 14 days or more before; a post published within 14 days of joining
--   following   following at least 3 people when the report is made
--   saves       at least 3 saves when the report is made
--   repeat_use  joined before the week began; the app opened on 2 or more days that week, or a
--               save, post, follow or comment that week
--   referral    at least one of their invites used
-- plus place_depth (places with a live post: the share with 3 or more eligible public posts,
-- overall and for member-added places), the week's event counts, and photo-location results per
-- platform from that week's posts (FR-POST-20). Counts only; no member is named.
CREATE FUNCTION private.weekly_report(p_week_end date DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_end date := COALESCE(p_week_end, private.lagos_date() - (EXTRACT(isodow FROM private.lagos_date())::integer - 1));
  v_start date := v_end - 7;
  v_end_at timestamptz := (v_end::timestamp AT TIME ZONE 'Africa/Lagos');
  v_report jsonb;
BEGIN
  CREATE TEMP TABLE IF NOT EXISTS pg_temp.report_members (
    member_id uuid, analytics_id text, joined_at timestamptz, joined_on date
  ) ON COMMIT DROP;
  TRUNCATE pg_temp.report_members;
  INSERT INTO pg_temp.report_members
  SELECT member.id, private.analytics_id(member.id), member.created_at, private.lagos_date(member.created_at)
  FROM app.members AS member
  WHERE member.cohort = 'member' AND member.status <> 'banned' AND member.created_at < v_end_at;

  WITH
  activation AS (
    SELECT pg_catalog.count(*) AS members,
           pg_catalog.count(*) FILTER (WHERE EXISTS (
             SELECT 1 FROM analytics.events AS event
             WHERE event.analytics_id = person.analytics_id
               AND event.name IN ('follow_created', 'save_created', 'post_published')
               AND CASE WHEN event.at IS NOT NULL
                 THEN event.at >= person.joined_at AND event.at < person.joined_at + interval '24 hours'
                 ELSE event.on_date BETWEEN person.joined_on AND person.joined_on + 1
               END
           )) AS hits
    FROM pg_temp.report_members AS person WHERE person.joined_at <= v_end_at - interval '24 hours'
  ),
  posting AS (
    SELECT pg_catalog.count(*) AS members,
           pg_catalog.count(*) FILTER (WHERE EXISTS (
             SELECT 1 FROM analytics.events AS event
             WHERE event.analytics_id = person.analytics_id AND event.name = 'post_published'
               AND event.on_date BETWEEN person.joined_on AND person.joined_on + 14
           )) AS hits
    FROM pg_temp.report_members AS person WHERE person.joined_on <= v_end - 14
  ),
  following AS (
    SELECT pg_catalog.count(*) AS members,
           pg_catalog.count(*) FILTER (WHERE (SELECT pg_catalog.count(*) FROM app.follows AS follow WHERE follow.follower_id = person.member_id) >= 3) AS hits
    FROM pg_temp.report_members AS person
  ),
  saving AS (
    SELECT pg_catalog.count(*) AS members,
           pg_catalog.count(*) FILTER (WHERE (SELECT pg_catalog.count(*) FROM app.saves AS save WHERE save.member_id = person.member_id) >= 3) AS hits
    FROM pg_temp.report_members AS person
  ),
  repeat_use AS (
    SELECT pg_catalog.count(*) AS members,
           pg_catalog.count(*) FILTER (WHERE
             (SELECT pg_catalog.count(DISTINCT event.on_date) FROM analytics.events AS event
              WHERE event.analytics_id = person.analytics_id AND event.name = 'app_opened'
                AND event.on_date >= v_start AND event.on_date < v_end) >= 2
             OR EXISTS (
               SELECT 1 FROM analytics.events AS event
               WHERE event.analytics_id = person.analytics_id
                 AND event.name IN ('save_created', 'post_published', 'follow_created', 'comment_created')
                 AND event.on_date >= v_start AND event.on_date < v_end
             )
           ) AS hits
    FROM pg_temp.report_members AS person WHERE person.joined_on < v_start
  ),
  referral AS (
    SELECT pg_catalog.count(*) AS members,
           pg_catalog.count(*) FILTER (WHERE EXISTS (
             SELECT 1 FROM app.invites AS invite
             WHERE invite.inviter_id = person.member_id AND invite.used_by IS NOT NULL AND invite.used_at < v_end_at
           )) AS hits
    FROM pg_temp.report_members AS person
  ),
  depth AS (
    SELECT pg_catalog.count(*) AS places,
           pg_catalog.count(*) FILTER (WHERE COALESCE(stats.eligible_public_post_count, 0) >= 3) AS deep,
           pg_catalog.count(*) FILTER (WHERE place.source = 'member') AS member_places,
           pg_catalog.count(*) FILTER (WHERE place.source = 'member' AND COALESCE(stats.eligible_public_post_count, 0) >= 3) AS member_deep
    FROM app.places AS place
    LEFT JOIN app.place_stats AS stats ON stats.place_id = place.id
    WHERE EXISTS (SELECT 1 FROM app.posts AS post WHERE post.place_id = place.id AND post.status = 'live')
  ),
  counts AS (
    SELECT COALESCE(pg_catalog.jsonb_object_agg(counted.name, counted.n), '{}'::jsonb) AS events
    FROM (
      SELECT event.name, pg_catalog.count(*) AS n FROM analytics.events AS event
      WHERE event.on_date >= v_start AND event.on_date < v_end AND COALESCE(event.cohort, 'member') = 'member'
      GROUP BY event.name
    ) AS counted
  ),
  photos AS (
    SELECT COALESCE(pg_catalog.jsonb_object_agg(per.platform, pg_catalog.jsonb_build_object(
             'photos', per.photos, 'matches', per.matches, 'far_away', per.far_away
           )), '{}'::jsonb) AS by_platform
    FROM (
      SELECT COALESCE(event.props ->> 'platform', 'unknown') AS platform,
             pg_catalog.sum(COALESCE((event.props ->> 'photos')::numeric, 0)) AS photos,
             pg_catalog.sum(COALESCE((event.props ->> 'location_matches')::numeric, 0)) AS matches,
             pg_catalog.sum(COALESCE((event.props ->> 'location_far_away')::numeric, 0)) AS far_away
      FROM analytics.events AS event
      WHERE event.name = 'post_created' AND event.on_date >= v_start AND event.on_date < v_end
        AND COALESCE(event.cohort, 'member') = 'member'
        AND pg_catalog.jsonb_typeof(event.props -> 'photos') = 'number'
      GROUP BY 1
    ) AS per
  )
  SELECT pg_catalog.jsonb_build_object(
    'week_start', v_start, 'week_end', v_end,
    'activation', private.measure(activation.members, activation.hits),
    'posting', private.measure(posting.members, posting.hits),
    'following', private.measure(following.members, following.hits),
    'saves', private.measure(saving.members, saving.hits),
    'repeat_use', private.measure(repeat_use.members, repeat_use.hits),
    'referral', private.measure(referral.members, referral.hits),
    'place_depth', pg_catalog.jsonb_build_object(
      'all', private.measure(depth.places, depth.deep),
      'member_added', private.measure(depth.member_places, depth.member_deep)
    ),
    'events', counts.events,
    'photo_location', photos.by_platform
  )
  INTO v_report
  FROM activation, posting, following, saving, repeat_use, referral, depth, counts, photos;

  INSERT INTO analytics.weekly_reports (week_end, report) VALUES (v_end, v_report)
  ON CONFLICT (week_end) DO UPDATE SET report = EXCLUDED.report, made_at = pg_catalog.now();
  RETURN v_report;
END;
$function$;

-- {members, count, share}: the share to three places, null when there is nobody to count.
CREATE FUNCTION private.measure(p_members bigint, p_count bigint)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.jsonb_build_object(
    'members', p_members, 'count', p_count,
    'share', CASE WHEN p_members > 0 THEN pg_catalog.round(p_count::numeric / p_members, 3) END
  );
$function$;

-- On the beta's data-deletion date (NFR-PRIV-07; the beta-end clean-up calls it): every event row
-- on or before p_through goes; the weekly reports stay. Make the last week's report first. Returns
-- how many rows went.
CREATE FUNCTION private.delete_beta_events(p_through date)
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_count integer;
BEGIN
  IF p_through IS NULL THEN
    PERFORM private.bad_request();
  END IF;
  DELETE FROM analytics.events AS event WHERE event.on_date <= p_through;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$function$;

-- DB-34's publish step, unchanged except that its post_published event names the author: it
-- runs from the scheduler, where nobody is signed in.
CREATE OR REPLACE FUNCTION private.publish_post(p_post uuid)
RETURNS text
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_post app.posts%ROWTYPE;
  v_author_status text;
  v_was_held boolean;
BEGIN
  SELECT * INTO v_post FROM app.posts WHERE id = p_post FOR UPDATE;
  IF NOT FOUND OR v_post.status NOT IN ('scheduled', 'held') OR v_post.published_on IS NOT NULL THEN
    PERFORM private.bad_request();
  END IF;
  v_was_held := v_post.status = 'held';

  SELECT member.status INTO v_author_status FROM app.members AS member WHERE member.id = v_post.author_id;
  IF v_author_status IS DISTINCT FROM 'active' THEN
    PERFORM private.hold_post(p_post, 'author_inactive');
    RETURN 'held';
  END IF;
  IF v_post.audience = 'list' AND v_post.list_id IS NULL THEN
    PERFORM private.hold_post(p_post, 'list_deleted');
    RETURN 'held';
  END IF;
  IF v_post.audience = 'picked' AND pg_catalog.cardinality(private.friends_among(
    v_post.author_id, ARRAY(SELECT pick.member_id FROM app.post_picks AS pick WHERE pick.post_id = p_post)
  )) = 0 THEN
    PERFORM private.hold_post(p_post, 'picks_gone');
    RETURN 'held';
  END IF;

  IF v_post.audience IN ('list', 'picked') THEN
    PERFORM private.take_audience_snapshot(p_post);
  END IF;

  PERFORM pg_catalog.set_config('now.go_live', p_post::text, true);
  UPDATE app.posts
  SET status = 'live',
      held_reason = NULL,
      published_on = private.lagos_date(),
      day_rank = pg_catalog.floor(pg_catalog.random() * 2147483647)::integer
  WHERE id = p_post
  RETURNING * INTO v_post;
  PERFORM pg_catalog.set_config('now.go_live', '', true);

  PERFORM private.activate_post_rating(p_post);

  IF v_post.audience IN ('public', 'friends') THEN
    INSERT INTO app.feed_items (member_id, post_id, author_id, published_on, day_rank)
    SELECT follower, v_post.id, v_post.author_id, v_post.published_on, v_post.day_rank
    FROM private.followers_of(v_post.author_id) AS follower
    WHERE follower <> v_post.author_id
      AND NOT private.is_blocked(v_post.author_id, follower)
      AND (v_post.audience = 'public' OR private.is_friend(v_post.author_id, follower))
      AND private.place_visible(v_post.place_id, follower)
    ON CONFLICT (member_id, post_id) DO NOTHING;
  END IF;

  PERFORM private.log_event('post_published', pg_catalog.jsonb_build_object(
    'audience', v_post.audience, 'after_hold', v_was_held
  ), v_post.author_id);
  RETURN 'live';
END;
$function$;

-- The daily clean-up (DB-15, DB-44, DB-36), with the analytics retention added at the end.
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

  BEGIN
    -- DB-36: rejected places lose their name, pin and adder (decision 0011 point 10).
    v_result := v_result || pg_catalog.jsonb_build_object('rejected_places', private.erase_rejected_places());
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: rejected places step failed with %', SQLSTATE;
    v_failed := v_failed || 'rejected_places';
  END;

  BEGIN
    -- DB-46: analytics events past 13 months (analytics plan §1); the weekly reports stay.
    DELETE FROM analytics.events AS event WHERE event.on_date < private.lagos_date() - interval '13 months';
    GET DIAGNOSTICS v_count = ROW_COUNT;
    v_result := v_result || pg_catalog.jsonb_build_object('old_events', v_count);
  EXCEPTION WHEN OTHERS THEN
    RAISE LOG 'cleanup: analytics step failed with %', SQLSTATE;
    v_failed := v_failed || 'old_events';
  END;

  RETURN v_result || pg_catalog.jsonb_build_object('failed', pg_catalog.to_jsonb(v_failed));
END;
$function$;

-- Mondays at 05:30 UTC (06:30 Lagos time), for the week that ended at midnight.
SELECT cron.schedule('weekly_report', '30 5 * * 1', $cron$SELECT private.weekly_report()$cron$);

REVOKE ALL ON FUNCTION
  private.analytics_id(uuid),
  private.analytics_event_names(),
  private.analytics_props_ok(jsonb),
  private.ui_event_props(text, jsonb),
  private.analytics_times_off(),
  private.log_event(text, jsonb, uuid),
  private.analytics_facts(),
  api.log_ui_events(jsonb),
  api.log_share_page_open(boolean),
  private.weekly_report(date),
  private.measure(bigint, bigint),
  private.delete_beta_events(date)
FROM PUBLIC, anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION api.log_ui_events(jsonb) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION api.log_share_page_open(boolean) TO anon;

COMMIT;
