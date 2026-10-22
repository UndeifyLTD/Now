-- DB-34: the one publish step (system architecture F-04, §4.8; AD-14; RV3-01, RV3-17; FR-POST-07,
-- NFR-REL-08). private.publish_post is the only way a post goes live: it sets the Lagos date and a
-- random day rank, takes the audience snapshot (DB-26), activates the rating (DB-33) and writes
-- inbox rows (feed_items) for followers allowed to see it. A trigger refuses every other way. The
-- publish_due_posts job runs every minute on Supabase Cron (AD-06), one post at a time, so one
-- failure is held with its reason and the rest go out. "Post now" publishes inside create_post.
-- Drafted by Claude for Tolu, 2026-10-23.
BEGIN;

-- Why a post is held (shown to staff; the author is told through private.notify):
--   risky_words      its text has risky words (FR-POST-06), from create_post
--   author_inactive  its author was banned or asked for deletion during the wait (RV3-17)
--   list_deleted     its list was deleted during the wait
--   picks_gone       none of the people picked is still a friend
--   publish_failed   the publish step failed on it (an error, logged without content)
ALTER TABLE app.posts
  ADD COLUMN held_reason text CHECK (held_reason IN ('risky_words', 'author_inactive', 'list_deleted', 'picks_gone', 'publish_failed')),
  ADD CONSTRAINT posts_held_has_reason CHECK ((status = 'held') = (held_reason IS NOT NULL));

-- True when this transaction may make p_post live: inside publish_post or DB-57's "keep" (both
-- set now.go_live to the post's ID for the one statement), or in bulk mode (restores, §4.8) when
-- no member is signed in: a member's session never gets the bulk exemption (pass 3).
CREATE FUNCTION private.may_go_live(p_post uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT COALESCE(pg_catalog.current_setting('now.go_live', true), '') = p_post::text
    OR (
      COALESCE(pg_catalog.current_setting('now.bulk_mode', true), '') = 'on'
      AND (COALESCE(NULLIF(pg_catalog.current_setting('request.jwt.claims', true), ''), '{}')::jsonb ->> 'sub') IS NULL
    );
$function$;

-- EC-76, NFR-REL-08: no other way to make a post live. A post can be written as scheduled or
-- held only, and becomes live only through publish_post (or DB-57's "keep" of a hidden post), and
-- never jumps from before publishing straight to hidden; with posts_guard (DB-31) a once-live post
-- can never be published again.
CREATE FUNCTION private.posts_go_live_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF TG_OP = 'INSERT' AND NEW.status IN ('live', 'hidden') AND NOT private.may_go_live(NEW.id) THEN
    RAISE EXCEPTION 'a post goes live only through the publish step' USING ERRCODE = '23514';
  END IF;
  IF TG_OP = 'UPDATE' AND NOT private.may_go_live(NEW.id) AND (
    (NEW.status = 'live' AND OLD.status IS DISTINCT FROM 'live')
    OR (NEW.status = 'hidden' AND OLD.status IN ('scheduled', 'held'))
  ) THEN
    RAISE EXCEPTION 'a post goes live only through the publish step' USING ERRCODE = '23514';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE TRIGGER posts_go_live_guard
BEFORE INSERT OR UPDATE OF status ON app.posts
FOR EACH ROW EXECUTE FUNCTION private.posts_go_live_guard();

-- Holds a post that can't go out, with its reason, and tells the author, unless the author is
-- banned or deleting their account (author_inactive): they get nothing.
CREATE FUNCTION private.hold_post(p_post uuid, p_reason text)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_author uuid;
BEGIN
  UPDATE app.posts SET status = 'held', held_reason = p_reason
  WHERE id = p_post AND status IN ('scheduled', 'held')
  RETURNING author_id INTO v_author;
  IF v_author IS NOT NULL AND p_reason <> 'author_inactive' THEN
    PERFORM private.notify(v_author, 'post_held', p_post);
  END IF;
END;
$function$;

-- The one publish step (contracts.md §2): "live" or "held". Only a post that has never been live
-- and is scheduled or held can be published (RV3-01): anything else, removed and deleted posts
-- included, is a bad request. Staff clearing a hold (DB-61) call this too.
-- Inbox rows (AD-25) are candidates only, checked again on every read (rule 6): for a public post,
-- every active follower; for a friends post, followers who are friends; never a blocked one, and
-- never one who can't see the place (a member's unchecked place, FR-PLC-07). List
-- and picked posts get their inbox rows once DB-26 gives the snapshot's members to this step; until
-- then they reach followers only through the feed's direct read (DB-41). Only me: none.
-- "Posted near you" (FR-NOT-04) waits for the member's home area (EC-14, DB-44).
CREATE FUNCTION private.publish_post(p_post uuid)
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
  ));
  RETURN 'live';
END;
$function$;

-- Every minute (Supabase Cron): due scheduled posts, oldest first, at most 100 a run. Each one
-- is locked only when its turn comes, so members editing the others aren't kept waiting, and is
-- published on its own: a post another run has is skipped (SKIP LOCKED) and one that changed is
-- skipped; a lock timeout or deadlock leaves it for the next run; any other error holds it as
-- publish_failed, logged with its SQLSTATE only, and the rest still go out. The cron command
-- stops a run at 50 seconds (statement_timeout), before the next one starts. Returns the counts.
CREATE FUNCTION private.publish_due_posts()
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_id uuid;
  v_result text;
  v_live integer := 0;
  v_held integer := 0;
  v_failed integer := 0;
  v_later integer := 0;
BEGIN
  PERFORM pg_catalog.set_config('lock_timeout', '2s', true);
  FOR v_id IN
    SELECT post.id FROM app.posts AS post
    WHERE post.status = 'scheduled' AND post.publish_at <= pg_catalog.now()
    ORDER BY post.publish_at, post.id
    LIMIT 100
  LOOP
    BEGIN
      PERFORM 1 FROM app.posts AS post
      WHERE post.id = v_id AND post.status = 'scheduled' AND post.publish_at <= pg_catalog.now()
      FOR UPDATE SKIP LOCKED;
      IF NOT FOUND THEN
        CONTINUE;
      END IF;
      v_result := private.publish_post(v_id);
      IF v_result = 'live' THEN
        v_live := v_live + 1;
      ELSE
        v_held := v_held + 1;
      END IF;
    EXCEPTION
      WHEN lock_not_available OR deadlock_detected THEN
        v_later := v_later + 1;
      WHEN OTHERS THEN
        RAISE LOG 'publish_due_posts: post % failed with %', v_id, SQLSTATE;
        PERFORM private.hold_post(v_id, 'publish_failed');
        v_failed := v_failed + 1;
    END;
  END LOOP;
  RETURN pg_catalog.jsonb_build_object('live', v_live, 'held', v_held, 'failed', v_failed, 'later', v_later);
END;
$function$;

-- The member's new post (contracts.md §4). Arguments:
--   p_acting_member  the member the app believes is posting (a shared-phone guard, EC-61): it
--                    must be the signed-in member; the author always comes from the token
--   p_client_id      the app's own ID for the post, so a retry never posts twice
--   p_place          a live place, or a pending one the member can see (FR-PLC-07)
--   p_photos         1-5 of {"receipt": ..., "location_result": "matches"|"far_away"|"unknown"}
--   p_verdict        worth_it, mid or no (FR-POST-02); p_price_bucket optional (FR-POST-03)
--   p_tags           vibe and practical tags (FR-POST-04)
--   p_text           optional, up to 500 characters (FR-POST-05)
--   p_audience       public, friends, list (with p_list, one of the member's lists), picked
--                    (with p_picks, 1-100 members: only current friends who aren't blocked are
--                    kept, FR-AUD-03, in app.post_picks until publish; E19) or only_me
--   p_timer          when it shows (FR-POST-07, FR-POST-19 as amended 2026-10-22): default (about
--                    1 hour), custom (p_delay_minutes, 5-1440, used exactly), tonight,
--                    tomorrow_morning or now; p_post_now true is the same as now
--   p_visited_month  a past visit: the first day of this month or one of the 3 before (FR-POST-15)
-- Returns {"status": "scheduled", "held", or "live" for "Post now" (published in this call,
-- DB-34), "post", "rating": {"reused", "verdict",
-- "price_bucket", "rated_on"}}; a retry with the same client ID returns the first post's ID with
-- "duplicate": true and "held", "scheduled" or otherwise "live", so a retry never shows a staff
-- decision (hidden or removed). Other answers: wrong_member, read_only, posting_paused (with
-- posting_paused_until, a date), place_closed, text_invalid, timer_unavailable, and picks_empty
-- when none of the people picked is still a friend. A place or list
-- the member can't use is "not found"; anything malformed, or a receipt that fails, is "bad
-- request". Never returns a time (NFR-PRIV-11).
CREATE OR REPLACE FUNCTION api.create_post(
  p_acting_member uuid,
  p_client_id uuid,
  p_place uuid,
  p_photos jsonb,
  p_verdict text,
  p_price_bucket text,
  p_tags text[],
  p_text text,
  p_audience text,
  p_list uuid,
  p_picks uuid[],
  p_timer text,
  p_delay_minutes integer,
  p_post_now boolean,
  p_visited_month date
)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_member uuid;
  v_existing app.posts%ROWTYPE;
  v_paused_until timestamptz;
  v_place_status text;
  v_text text := NULLIF(pg_catalog.btrim(p_text), '');
  v_tags text[];
  v_publish_at timestamptz;
  v_status text;
  v_post uuid;
  v_photo jsonb;
  v_photo_id uuid;
  v_position smallint := 0;
  v_rating jsonb;
  v_month_start date := pg_catalog.date_trunc('month', private.lagos_date()::timestamp)::date;
  v_picks uuid[];
BEGIN
  v_member := private.require_member();

  -- EC-61: the app's queue belongs to another member on this phone. The app keeps the post.
  IF p_acting_member IS DISTINCT FROM v_member THEN
    RETURN pg_catalog.jsonb_build_object('status', 'wrong_member');
  END IF;

  IF (api.get_app_config() ->> 'read_only') IS DISTINCT FROM 'false' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'read_only');
  END IF;

  PERFORM private.check_rate(v_member::text, 'create_post');

  -- Malformed input: the app never sends these, so they are errors, not answers.
  IF p_client_id IS NULL OR p_place IS NULL
    -- The array checks only run on an array, whatever order the planner picks. (In brackets, so
    -- PL/pgSQL doesn't take the CASE's THEN for the IF's.)
    OR (CASE WHEN pg_catalog.jsonb_typeof(p_photos) IS DISTINCT FROM 'array' THEN true
       ELSE pg_catalog.jsonb_array_length(p_photos) NOT BETWEEN 1 AND 5
         OR EXISTS (
           SELECT 1 FROM pg_catalog.jsonb_array_elements(p_photos) AS photo(value)
           WHERE pg_catalog.jsonb_typeof(photo.value) <> 'object'
             OR pg_catalog.jsonb_typeof(photo.value -> 'receipt') IS DISTINCT FROM 'string'
             OR (photo.value ->> 'location_result') IS NULL
             OR (photo.value ->> 'location_result') NOT IN ('matches', 'far_away', 'unknown')
         )
       END)
    OR p_verdict IS NULL OR p_verdict NOT IN ('worth_it', 'mid', 'no')
    OR (p_price_bucket IS NOT NULL AND p_price_bucket NOT IN ('under_10k', '10k_20k', '20k_35k', '35k_plus'))
    OR pg_catalog.cardinality(COALESCE(p_tags, '{}')) > 8
    OR pg_catalog.array_position(COALESCE(p_tags, '{}'), NULL) IS NOT NULL
    OR NOT COALESCE(p_tags, '{}') <@ ARRAY['chill', 'turn_up', 'date_spot', 'amapiano', 'dress_code', 'parking', 'noise', 'group_size']
    OR p_audience IS NULL OR p_audience NOT IN ('public', 'friends', 'list', 'picked', 'only_me')
    OR (p_audience = 'list') <> (p_list IS NOT NULL)
    OR (p_audience = 'picked') <> (p_picks IS NOT NULL)
    OR pg_catalog.cardinality(COALESCE(p_picks, '{}')) > 100
    OR (p_picks IS NOT NULL AND pg_catalog.cardinality(p_picks) = 0)
    OR pg_catalog.array_position(COALESCE(p_picks, '{}'), NULL) IS NOT NULL
    OR (p_post_now IS NOT TRUE AND p_timer IS NULL)
    OR (p_timer = 'custom' AND p_delay_minutes IS NULL)
    OR (p_delay_minutes IS NOT NULL AND (p_timer IS DISTINCT FROM 'custom' OR p_post_now IS TRUE))
    OR p_delay_minutes NOT BETWEEN 5 AND 1440
    OR (p_visited_month IS NOT NULL AND (
      EXTRACT(day FROM p_visited_month) <> 1
      OR p_visited_month > v_month_start
      OR p_visited_month < (v_month_start - interval '3 months')::date
    ))
  THEN
    PERFORM private.bad_request();
  END IF;

  -- A retry of a post already made answers as the first call did, without claiming anything.
  SELECT * INTO v_existing FROM app.posts WHERE author_id = v_member AND client_id = p_client_id;
  IF FOUND THEN
    RETURN pg_catalog.jsonb_build_object(
      'status', CASE v_existing.status WHEN 'held' THEN 'held' WHEN 'scheduled' THEN 'scheduled' ELSE 'live' END, 'post', v_existing.id, 'duplicate', true
    );
  END IF;

  SELECT details.posting_paused_until INTO v_paused_until
  FROM app.member_private AS details WHERE details.member_id = v_member;
  IF v_paused_until > pg_catalog.now() THEN
    RETURN pg_catalog.jsonb_build_object(
      'status', 'posting_paused', 'posting_paused_until', private.lagos_date(v_paused_until)
    );
  END IF;

  -- A place the member can see; a closed one keeps its history but takes no new posts.
  SELECT place.status INTO v_place_status FROM app.places AS place WHERE place.id = p_place FOR SHARE;
  IF v_place_status IS NULL OR v_place_status NOT IN ('live', 'pending', 'closed')
    OR NOT private.place_visible(p_place, v_member)
  THEN
    PERFORM private.not_found();
  END IF;
  IF v_place_status = 'closed' THEN
    RETURN pg_catalog.jsonb_build_object('status', 'place_closed');
  END IF;

  IF v_text IS NOT NULL AND (pg_catalog.length(v_text) > 500 OR NOT private.is_clean_text(v_text, true)) THEN
    RETURN pg_catalog.jsonb_build_object('status', 'text_invalid');
  END IF;

  IF p_audience = 'list' AND NOT EXISTS (
    SELECT 1 FROM app.audience_lists AS list WHERE list.id = p_list AND list.owner_id = v_member
  ) THEN
    PERFORM private.not_found();
  END IF;

  IF p_audience = 'picked' THEN
    v_picks := private.friends_among(v_member, p_picks);
    IF pg_catalog.cardinality(v_picks) = 0 THEN
      RETURN pg_catalog.jsonb_build_object('status', 'picks_empty');
    END IF;
  END IF;

  v_publish_at := private.post_publish_at(CASE WHEN p_post_now THEN 'now' ELSE p_timer END, p_delay_minutes);
  IF v_publish_at IS NULL THEN
    RETURN pg_catalog.jsonb_build_object('status', 'timer_unavailable');
  END IF;

  SELECT COALESCE(pg_catalog.array_agg(DISTINCT tag ORDER BY tag), '{}') INTO v_tags
  FROM pg_catalog.unnest(COALESCE(p_tags, '{}')) AS tag;

  -- Risky words hold the post for review (FR-POST-06): "Your post is being checked."
  v_status := CASE WHEN v_text IS NOT NULL AND private.check_risky_text(v_text) THEN 'held' ELSE 'scheduled' END;

  BEGIN
    INSERT INTO app.posts (
      client_id, author_id, place_id, text, tags, audience, list_id, status, held_reason, publish_at, visited_month
    )
    VALUES (
      p_client_id, v_member, p_place, v_text, v_tags, p_audience, p_list, v_status,
      CASE WHEN v_status = 'held' THEN 'risky_words' END, v_publish_at, p_visited_month
    )
    RETURNING id INTO v_post;
  EXCEPTION
    -- The same retry arrived twice at once: the first one made the post.
    WHEN unique_violation THEN
      SELECT * INTO v_existing FROM app.posts WHERE author_id = v_member AND client_id = p_client_id;
      RETURN pg_catalog.jsonb_build_object(
        'status', CASE v_existing.status WHEN 'held' THEN 'held' WHEN 'scheduled' THEN 'scheduled' ELSE 'live' END, 'post', v_existing.id, 'duplicate', true
      );
  END;

  IF v_picks IS NOT NULL THEN
    INSERT INTO app.post_picks (post_id, member_id)
    SELECT v_post, pick FROM pg_catalog.unnest(v_picks) AS pick;
  END IF;

  -- Each receipt claims its photo for the member, once; any failure undoes the whole post.
  FOR v_photo IN SELECT photo.value FROM pg_catalog.jsonb_array_elements(p_photos) AS photo(value) LOOP
    v_position := v_position + 1;
    v_photo_id := private.verify_receipt(v_photo ->> 'receipt', v_member);
    INSERT INTO app.post_photos (post_id, photo_id, position, location_result)
    VALUES (v_post, v_photo_id, v_position, v_photo ->> 'location_result');
  END LOOP;

  v_rating := private.take_rating(v_member, p_place, p_verdict, p_price_bucket, 'post', v_post);

  -- "Post now" goes live in this call, through the one publish step (DB-34), so it shows at once.
  IF v_status = 'scheduled' AND v_publish_at <= pg_catalog.now() THEN
    v_status := private.publish_post(v_post);
  END IF;

  PERFORM private.log_event('post_created', pg_catalog.jsonb_build_object(
    'audience', p_audience,
    'photos', v_position,
    'location_matches', (SELECT pg_catalog.count(*) FROM pg_catalog.jsonb_array_elements(p_photos) AS photo(value) WHERE photo.value ->> 'location_result' = 'matches'),
    'location_far_away', (SELECT pg_catalog.count(*) FROM pg_catalog.jsonb_array_elements(p_photos) AS photo(value) WHERE photo.value ->> 'location_result' = 'far_away'),
    'held', v_status = 'held',
    'rating_reused', (v_rating ->> 'reused')::boolean,
    'past_visit', p_visited_month IS NOT NULL,
    'post_now', p_post_now IS TRUE OR p_timer = 'now',
    'custom_timer', p_post_now IS NOT TRUE AND p_timer = 'custom'
  ));

  RETURN pg_catalog.jsonb_build_object(
    'status', v_status,
    'post', v_post,
    'rating', v_rating - 'rating'
  );
END;
$function$;

REVOKE ALL ON FUNCTION
  private.may_go_live(uuid),
  private.posts_go_live_guard(),
  private.hold_post(uuid, text),
  private.publish_post(uuid),
  private.publish_due_posts()
FROM PUBLIC, anon, authenticated, service_role;

-- Supabase Cron (AD-06), installed as Supabase's guide does. The jobs run as the migration's owner.
-- Supabase Cron never prunes its run log (about 1,440 rows a day from publish_due_posts), and an
-- upgrade copies it, so runs older than 3 days are removed daily.
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
SELECT cron.schedule(
  'publish_due_posts', '* * * * *', $cron$SET statement_timeout = '50s'; SELECT private.publish_due_posts()$cron$
);
SELECT cron.schedule(
  'prune_cron_runs', '15 3 * * *', $cron$DELETE FROM cron.job_run_details WHERE end_time < now() - interval '3 days'$cron$
);

COMMIT;
