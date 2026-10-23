-- DB-57: state helpers (contracts.md §2): the only way Isaac's staff functions (DB-61, DB-64),
-- blocks (DB-23), rating integrity (DB-63) and the health check (BE-11) change Tolu's tables. Each
-- checks its input, locks what it changes, and writes revocation_log for anything that takes
-- access away (rule 9). None is callable from the API: the admin_api wrappers check the staff
-- member and write the audit log with who acted and why (DB-07). Drafted by Claude for Tolu,
-- 2026-10-23.
BEGIN;

-- Staff decisions on a post (FR-MOD-02, RV3-02), returning the new status:
--   hide    a live post is taken down pending a decision; its date, rank, audience and inbox rows
--           stay, so "keep" can restore it exactly
--   keep    a hidden post returns to live exactly as it was: no new date, snapshot, inbox rows or
--           notification (the publish-step guard's one exception besides publish_post); only while
--           its author is active. Not logged: revocation_log holds only removals, so after a
--           restore staff re-run keep and unban (accepted, DB-57 review L1; restore procedure)
--   remove  any post not yet removed or deleted is removed for good; its inbox rows go
-- Clearing a hold is not here: a never-live held post goes out only through publish_post (DB-61).
-- Anything else is a bad request.
CREATE FUNCTION private.set_post_state(p_post uuid, p_action text)
RETURNS text
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_status text;
BEGIN
  SELECT post.status INTO v_status FROM app.posts AS post WHERE post.id = p_post FOR UPDATE;
  IF v_status IS NULL THEN
    PERFORM private.not_found();
  END IF;

  IF p_action = 'hide' AND v_status = 'live' THEN
    UPDATE app.posts SET status = 'hidden' WHERE id = p_post;
    PERFORM private.log_revocation('post_hidden', ARRAY[p_post]);
    RETURN 'hidden';
  ELSIF p_action = 'keep' AND v_status = 'hidden' THEN
    -- A banned author's, or one deleting their account, stays down (DB-57 review L2).
    IF NOT EXISTS (
      SELECT 1 FROM app.posts AS post JOIN app.members AS member ON member.id = post.author_id
      WHERE post.id = p_post AND member.status = 'active'
    ) THEN
      PERFORM private.bad_request();
    END IF;
    PERFORM pg_catalog.set_config('now.go_live', p_post::text, true);
    UPDATE app.posts SET status = 'live' WHERE id = p_post;
    PERFORM pg_catalog.set_config('now.go_live', '', true);
    RETURN 'live';
  ELSIF p_action = 'remove' AND v_status IN ('scheduled', 'held', 'live', 'hidden') THEN
    UPDATE app.posts SET status = 'removed', held_reason = NULL WHERE id = p_post;
    DELETE FROM app.feed_items WHERE post_id = p_post;
    PERFORM private.log_revocation('post_removed', ARRAY[p_post]);
    RETURN 'removed';
  END IF;
  PERFORM private.bad_request();
END;
$function$;

-- Approves an edit held for review (FR-POST-06): the post's or comment's pending_text replaces its
-- text, but only if it is still the text the staff member read, given as its SHA-256 in hex, so an
-- edit made after they read it is never approved unseen. A missing target or no held edit is "not
-- found"; a different hash is "bad request".
CREATE FUNCTION private.approve_held_edit(p_target uuid, p_text_hash text)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_pending text;
  v_kind text;
BEGIN
  SELECT post.pending_text, 'post' INTO v_pending, v_kind FROM app.posts AS post
  WHERE post.id = p_target AND post.pending_text IS NOT NULL AND post.status NOT IN ('removed', 'deleted')
  FOR UPDATE;
  IF v_kind IS NULL THEN
    SELECT comment.pending_text, 'comment' INTO v_pending, v_kind FROM app.comments AS comment
    WHERE comment.id = p_target AND comment.pending_text IS NOT NULL AND comment.status <> 'deleted'
    FOR UPDATE;
  END IF;
  IF v_kind IS NULL THEN
    PERFORM private.not_found();
  END IF;
  IF p_text_hash IS NULL
    OR pg_catalog.encode(extensions.digest(v_pending, 'sha256'), 'hex') <> pg_catalog.lower(p_text_hash)
  THEN
    PERFORM private.bad_request();
  END IF;

  IF v_kind = 'post' THEN
    UPDATE app.posts SET text = pending_text, pending_text = NULL WHERE id = p_target;
  ELSE
    UPDATE app.comments SET text = pending_text, pending_text = NULL WHERE id = p_target;
  END IF;
END;
$function$;

-- For blocks (DB-23): hides each member's comments on the other's posts, both ways, each logged as
-- comment_hidden. Returns how many were hidden.
CREATE FUNCTION private.hide_comments_between(p_a uuid, p_b uuid)
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_comment uuid;
  v_count integer := 0;
BEGIN
  IF p_a IS NULL OR p_b IS NULL OR p_a = p_b THEN
    PERFORM private.bad_request();
  END IF;
  FOR v_comment IN
    SELECT comment.id
    FROM app.comments AS comment
    JOIN app.posts AS post ON post.id = comment.post_id
    WHERE comment.status IN ('live', 'held')
      AND ((comment.author_id = p_b AND post.author_id = p_a) OR (comment.author_id = p_a AND post.author_id = p_b))
    ORDER BY comment.id
    FOR UPDATE OF comment
  LOOP
    UPDATE app.comments SET status = 'hidden' WHERE id = v_comment;
    PERFORM private.log_revocation('comment_hidden', ARRAY[v_comment]);
    v_count := v_count + 1;
  END LOOP;
  RETURN v_count;
END;
$function$;

-- Ban or unban (FR-MOD-04): active <-> banned. A ban is logged as account_banned; a banned
-- member's session stops working at once (require_session). Account deletion is DB-14's, so a
-- member being deleted is a bad request here, as is any other change.
CREATE FUNCTION private.set_member_status(p_member uuid, p_status text)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_status text;
BEGIN
  SELECT member.status INTO v_status FROM app.members AS member WHERE member.id = p_member FOR UPDATE;
  IF v_status IS NULL THEN
    PERFORM private.not_found();
  END IF;
  IF NOT ((v_status = 'active' AND p_status = 'banned') OR (v_status = 'banned' AND p_status = 'active')) THEN
    PERFORM private.bad_request();
  END IF;
  UPDATE app.members SET status = p_status WHERE id = p_member;
  IF p_status = 'banned' THEN
    PERFORM private.log_revocation('account_banned', ARRAY[p_member]);
  END IF;
END;
$function$;

-- The team and founding-poster cohorts (FR-TEAM-01, FR-PROF-11, DB-64). is_team must agree with
-- the cohort (the badge and the measures never disagree); anything else is a bad request.
CREATE FUNCTION private.mark_cohort(p_member uuid, p_cohort text, p_is_team boolean)
RETURNS void
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  IF p_cohort IS NULL OR p_cohort NOT IN ('member', 'founding_poster', 'team') OR p_is_team IS DISTINCT FROM (p_cohort = 'team') THEN
    PERFORM private.bad_request();
  END IF;
  UPDATE app.members SET cohort = p_cohort, is_team = p_is_team WHERE id = p_member;
  IF NOT FOUND THEN
    PERFORM private.not_found();
  END IF;
END;
$function$;

-- Sanctions (FR-MOD-04, FR-MOD-08), the only writer of strikes, pauses and rating restrictions:
--   strike           one more strike (p_until unused)
--   pause_posting    no posting until p_until (create_post answers posting_paused, DB-32)
--   restrict_rating  ratings held from counting until p_until
--   lift_pause, lift_rating_restriction  end them now
-- p_until must be in the future and within a year. Returns the member's sanctions now, as dates.
CREATE FUNCTION private.apply_sanction(p_member uuid, p_kind text, p_until timestamptz DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_details app.member_private%ROWTYPE;
BEGIN
  IF p_kind IS NULL OR p_kind NOT IN ('strike', 'pause_posting', 'restrict_rating', 'lift_pause', 'lift_rating_restriction')
    OR (p_kind IN ('pause_posting', 'restrict_rating') AND (
      p_until IS NULL OR p_until <= pg_catalog.now() OR p_until > pg_catalog.now() + interval '1 year'
    ))
  THEN
    PERFORM private.bad_request();
  END IF;

  UPDATE app.member_private
  SET strikes = strikes + CASE WHEN p_kind = 'strike' THEN 1 ELSE 0 END,
      posting_paused_until = CASE p_kind WHEN 'pause_posting' THEN p_until WHEN 'lift_pause' THEN NULL ELSE posting_paused_until END,
      rating_restricted_until = CASE p_kind WHEN 'restrict_rating' THEN p_until WHEN 'lift_rating_restriction' THEN NULL ELSE rating_restricted_until END
  WHERE member_id = p_member
  RETURNING * INTO v_details;
  IF NOT FOUND THEN
    PERFORM private.not_found();
  END IF;

  RETURN pg_catalog.jsonb_build_object(
    'strikes', v_details.strikes,
    'posting_paused_until', CASE WHEN v_details.posting_paused_until > pg_catalog.now() THEN private.lagos_date(v_details.posting_paused_until) END,
    'rating_restricted_until', CASE WHEN v_details.rating_restricted_until > pg_catalog.now() THEN private.lagos_date(v_details.rating_restricted_until) END
  );
END;
$function$;

-- Rating integrity and staff (DB-63, FR-POST-16, FR-POST-17), returning the new status:
--   held     an active or pending rating is held out of every total
--   active   a held rating is released: active again, or superseded if the member has made a newer
--            current rating of the place meanwhile (never two current ratings, DB-33 review M2)
--   removed  an active, pending or held rating is removed for good; it still blocks a new rating
--            for its 30 days (DB-33)
CREATE FUNCTION private.set_rating_status(p_rating uuid, p_status text)
RETURNS text
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_rating app.ratings%ROWTYPE;
BEGIN
  SELECT * INTO v_rating FROM app.ratings WHERE id = p_rating;
  IF NOT FOUND THEN
    PERFORM private.not_found();
  END IF;
  -- The member's ratings of the place take turns, as in take_rating: the advisory lock first, then
  -- the row, in the same order, so the two can never deadlock (DB-57 review M2).
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('rating:' || v_rating.member_id::text || ':' || v_rating.place_id::text, 0)
  );
  SELECT * INTO v_rating FROM app.ratings WHERE id = p_rating FOR UPDATE;

  IF p_status = 'held' AND v_rating.status IN ('active', 'pending') THEN
    UPDATE app.ratings SET status = 'held' WHERE id = p_rating;
    RETURN 'held';
  ELSIF p_status = 'active' AND v_rating.status = 'held' THEN
    IF EXISTS (
      SELECT 1 FROM app.ratings AS other
      WHERE other.member_id = v_rating.member_id AND other.place_id = v_rating.place_id
        AND other.id <> p_rating AND other.status IN ('pending', 'active')
    ) THEN
      UPDATE app.ratings SET status = 'superseded' WHERE id = p_rating;
      RETURN 'superseded';
    END IF;
    UPDATE app.ratings SET status = 'active', active_from = COALESCE(active_from, pg_catalog.now()) WHERE id = p_rating;
    RETURN 'active';
  ELSIF p_status = 'removed' AND v_rating.status IN ('active', 'pending', 'held') THEN
    UPDATE app.ratings SET status = 'removed' WHERE id = p_rating;
    RETURN 'removed';
  END IF;
  PERFORM private.bad_request();
END;
$function$;

-- True when p_new has the shape of p_old (DB-57 review M1): the same JSON type, numbers at least
-- 0, and for an object the same keys, each with a value of the same shape, in turn. A null may
-- become a string or a number (a version or a cap being set), and only a monthly cap may go back
-- to null, which switches its feature off (get_app_config fails closed).
CREATE FUNCTION private.config_shape_ok(p_old jsonb, p_new jsonb, p_key text)
RETURNS boolean
LANGUAGE plpgsql
IMMUTABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_old_type text := pg_catalog.jsonb_typeof(p_old);
  v_new_type text := pg_catalog.jsonb_typeof(p_new);
  v_key text;
BEGIN
  IF p_new IS NULL THEN
    RETURN false;
  END IF;
  IF v_old_type = 'null' THEN
    RETURN v_new_type IN ('null', 'string', 'number') AND (v_new_type <> 'number' OR (p_new #>> '{}')::numeric >= 0);
  END IF;
  IF v_new_type = 'null' THEN
    RETURN v_old_type = 'number' AND p_key IN ('monthly_cap_usd', 'foreign_monthly_cap_usd');
  END IF;
  IF v_new_type <> v_old_type THEN
    RETURN false;
  END IF;
  IF v_new_type = 'number' THEN
    RETURN (p_new #>> '{}')::numeric >= 0;
  END IF;
  IF v_new_type = 'object' THEN
    IF (SELECT pg_catalog.array_agg(key ORDER BY key) FROM pg_catalog.jsonb_object_keys(p_old) AS key)
      IS DISTINCT FROM (SELECT pg_catalog.array_agg(key ORDER BY key) FROM pg_catalog.jsonb_object_keys(p_new) AS key)
    THEN
      RETURN false;
    END IF;
    FOR v_key IN SELECT key FROM pg_catalog.jsonb_object_keys(p_old) AS key LOOP
      IF NOT private.config_shape_ok(p_old -> v_key, p_new -> v_key, v_key) THEN
        RETURN false;
      END IF;
    END LOOP;
  END IF;
  RETURN true;
END;
$function$;

-- Founder settings (FR-POST-17's global mode, the switches, the limits): only keys that exist, and
-- only a value of the same shape (config_shape_ok), so a typo can't add a key, turn a switch into
-- text, or empty the ranking settings or a budget and freeze the totals or lift a cap. burst_mode
-- is flag or hold. Returns the old value for the audit log (DB-07).
CREATE FUNCTION private.set_app_config(p_key text, p_value jsonb)
RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_old jsonb;
BEGIN
  SELECT config.value INTO v_old FROM app.app_config AS config WHERE config.key = p_key FOR UPDATE;
  IF NOT FOUND THEN
    PERFORM private.not_found();
  END IF;
  IF NOT private.config_shape_ok(v_old, p_value, p_key)
    OR (p_key = 'burst_mode' AND p_value NOT IN ('"flag"'::jsonb, '"hold"'::jsonb))
  THEN
    PERFORM private.bad_request();
  END IF;
  UPDATE app.app_config SET value = p_value WHERE key = p_key;
  RETURN v_old;
END;
$function$;

-- For the health check (BE-11): counts only, no member, post or place data. Minutes are whole
-- numbers; nothing here is ever shown to a member.
CREATE FUNCTION private.health_facts()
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
    'accounts_overdue_for_purge', NULL::integer,
    'database_bytes', pg_catalog.pg_database_size(pg_catalog.current_database())
  );
$function$;

-- The hourly refresh (DB-37, DB-52) now leaves out the ratings of a member under a rating
-- restriction; otherwise unchanged.
CREATE OR REPLACE FUNCTION private.refresh_place_stats(p_all boolean DEFAULT false)
RETURNS integer
LANGUAGE plpgsql
VOLATILE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_settings jsonb;
  v_prior numeric;
  v_score_days integer;
  v_price_days integer;
  v_min_posts integer;
  v_min_givers integer;
  v_opposites jsonb;
  v_margin numeric;
  v_spread integer;
  v_mean numeric;
  v_count integer;
BEGIN
  SELECT config.value INTO v_settings FROM app.app_config AS config WHERE config.key = 'place_ranking';
  IF v_settings IS NULL OR EXISTS (
    SELECT 1 FROM pg_catalog.unnest(ARRAY['prior_ratings', 'score_days', 'price_days', 'min_summary_posts', 'min_price_givers']) AS key
    WHERE CASE WHEN pg_catalog.jsonb_typeof(v_settings -> key) = 'number' THEN (v_settings ->> key)::numeric < 0 ELSE true END
  ) OR EXISTS (
    SELECT 1 FROM pg_catalog.unnest(ARRAY['mixed_margin', 'price_varies_spread']) AS key
    WHERE CASE WHEN pg_catalog.jsonb_typeof(v_settings -> key) = 'number' THEN (v_settings ->> key)::numeric < 0 ELSE true END
  ) OR pg_catalog.jsonb_typeof(v_settings -> 'tag_opposites') IS DISTINCT FROM 'array'
  THEN
    RAISE LOG 'refresh_place_stats: place_ranking settings missing or malformed';
    RAISE EXCEPTION 'server error';
  END IF;
  -- The privacy floors (NFR-PRIV-12) and a prior that can't divide by zero hold whatever is set.
  v_prior := GREATEST((v_settings ->> 'prior_ratings')::numeric, 1);
  v_score_days := GREATEST((v_settings ->> 'score_days')::numeric, 1)::integer;
  v_price_days := GREATEST((v_settings ->> 'price_days')::numeric, 1)::integer;
  v_min_posts := GREATEST((v_settings ->> 'min_summary_posts')::numeric, 3)::integer;
  v_min_givers := GREATEST((v_settings ->> 'min_price_givers')::numeric, 3)::integer;
  v_opposites := v_settings -> 'tag_opposites';
  v_margin := LEAST(GREATEST((v_settings ->> 'mixed_margin')::numeric, 0.01), 1);
  v_spread := GREATEST((v_settings ->> 'price_varies_spread')::numeric, 1)::integer;

  CREATE TEMP TABLE IF NOT EXISTS pg_temp.refresh_people (
    place_id uuid, member_id uuid, verdict text, price_bucket text, rated_at timestamptz, weight numeric,
    last_visit date, posts integer, tags text[]
  ) ON COMMIT DROP;
  TRUNCATE pg_temp.refresh_people;

  -- One row per person per place: an active rating shown on an eligible public post, that is the
  -- post that made it, or a later post that reused it (DB-33: a post within 30 days shares the
  -- rating, and one after supersedes it). A verdict given on a friends-only or other private post
  -- never counts because an older public post exists (DB-37 review H1).
  INSERT INTO pg_temp.refresh_people
  SELECT rating.place_id, rating.member_id, rating.verdict, rating.price_bucket, rating.created_at,
         LEAST(GREATEST(COALESCE(private.signal_weight(rating.member_id, rating.place_id), 0), 0), 1),
         linked.last_visit, linked.posts, linked.tags
  FROM app.ratings AS rating
  CROSS JOIN LATERAL (
    -- One scan of the person's linked posts: their last visit, how many, and every tag on them.
    SELECT pg_catalog.max(eligible.visited_on) AS last_visit,
           pg_catalog.count(DISTINCT eligible.post_id)::integer AS posts,
           COALESCE(pg_catalog.array_agg(DISTINCT post_tag.tag) FILTER (WHERE post_tag.tag IS NOT NULL), '{}') AS tags
    FROM private.eligible_public_posts() AS eligible
    LEFT JOIN LATERAL pg_catalog.unnest(eligible.tags) AS post_tag(tag) ON true
    WHERE eligible.author_id = rating.member_id
      AND eligible.place_id = rating.place_id
      AND (eligible.post_id = rating.source_id OR eligible.created_at >= rating.created_at)
  ) AS linked
  WHERE rating.status = 'active'
    AND rating.source = 'post'
    AND linked.posts > 0
    -- A member under a rating restriction counts for nothing until it ends (FR-MOD-08, DB-57).
    AND NOT EXISTS (
      SELECT 1 FROM app.member_private AS details
      WHERE details.member_id = rating.member_id AND details.rating_restricted_until > pg_catalog.now()
    );

  -- The average the imaginary ratings carry: the worth-it share across all places in the window.
  SELECT COALESCE(pg_catalog.sum(person.weight * (person.verdict = 'worth_it')::integer) / NULLIF(pg_catalog.sum(person.weight), 0), 0.5)
  INTO v_mean
  FROM pg_temp.refresh_people AS person
  WHERE person.rated_at > pg_catalog.now() - pg_catalog.make_interval(days => v_score_days);

  WITH places_in_scope AS (
    SELECT place.id AS place_id
    FROM app.places AS place
    WHERE CASE
      WHEN p_all THEN EXISTS (SELECT 1 FROM app.posts AS post WHERE post.place_id = place.id)
        OR EXISTS (SELECT 1 FROM app.place_stats AS stats WHERE stats.place_id = place.id)
      ELSE EXISTS (
        SELECT 1 FROM app.place_stats AS stats
        WHERE stats.place_id = place.id AND (stats.eligible_public_post_count > 0 OR stats.raters > 0 OR stats.public_pin)
      ) OR EXISTS (
        SELECT 1 FROM app.posts AS post
        WHERE post.place_id = place.id AND post.created_at > pg_catalog.now() - pg_catalog.make_interval(days => v_score_days)
      ) OR EXISTS (
        SELECT 1 FROM app.ratings AS rating
        WHERE rating.place_id = place.id AND rating.created_at > pg_catalog.now() - pg_catalog.make_interval(days => v_score_days)
      )
    END
  ),
  posts_per_place AS (
    SELECT eligible.place_id, pg_catalog.bool_or(eligible.has_photo) AS any_photo
    FROM private.eligible_public_posts() AS eligible
    GROUP BY eligible.place_id
  ),
  people_per_place AS (
    SELECT person.place_id,
           pg_catalog.sum(person.posts)::integer AS posts,
           pg_catalog.count(*)::integer AS raters,
           pg_catalog.sum(person.weight) AS rater_weight,
           pg_catalog.sum(person.weight * (person.verdict = 'worth_it')::integer) AS worth_weighted,
           pg_catalog.sum(person.weight) FILTER (
             WHERE person.rated_at > pg_catalog.now() - pg_catalog.make_interval(days => v_score_days)
           ) AS recent_weight,
           pg_catalog.sum(person.weight * (person.verdict = 'worth_it')::integer) FILTER (
             WHERE person.rated_at > pg_catalog.now() - pg_catalog.make_interval(days => v_score_days)
           ) AS recent_worth
    FROM pg_temp.refresh_people AS person
    GROUP BY person.place_id
  ),
  prices_per_place AS (
    SELECT person.place_id,
           pg_catalog.count(*)::integer AS givers,
           (ARRAY['under_10k', '10k_20k', '20k_35k', '35k_plus'])[
             pg_catalog.percentile_disc(0.5) WITHIN GROUP (
               ORDER BY pg_catalog.array_position(ARRAY['under_10k', '10k_20k', '20k_35k', '35k_plus'], person.price_bucket)
             )
           ] AS median,
           pg_catalog.percentile_disc(0.75) WITHIN GROUP (
             ORDER BY pg_catalog.array_position(ARRAY['under_10k', '10k_20k', '20k_35k', '35k_plus'], person.price_bucket)
           ) - pg_catalog.percentile_disc(0.25) WITHIN GROUP (
             ORDER BY pg_catalog.array_position(ARRAY['under_10k', '10k_20k', '20k_35k', '35k_plus'], person.price_bucket)
           ) AS spread
    FROM pg_temp.refresh_people AS person
    WHERE person.price_bucket IS NOT NULL
      AND person.last_visit >= private.lagos_date() - v_price_days
    GROUP BY person.place_id
  ),
  -- FR-PLC-14: how many people's counted public posts carry each tag, from min_summary_posts.
  tags_per_place AS (
    SELECT counted.place_id, pg_catalog.jsonb_object_agg(counted.tag, counted.people) AS counts
    FROM (
      SELECT person.place_id, tag, pg_catalog.count(*)::integer AS people
      FROM pg_temp.refresh_people AS person
      CROSS JOIN pg_catalog.unnest(person.tags) AS tag
      GROUP BY person.place_id, tag
      HAVING pg_catalog.count(*) >= v_min_posts
    ) AS counted
    GROUP BY counted.place_id
  )
  INSERT INTO app.place_stats AS stats (
    place_id, eligible_public_post_count, raters, rater_weight, worth_weighted, worth_rate,
    price_givers, price_median, price_varies, top_tags, score, public_pin
  )
  SELECT scope.place_id,
         COALESCE(people.posts, 0),
         COALESCE(people.raters, 0),
         COALESCE(people.rater_weight, 0),
         COALESCE(people.worth_weighted, 0),
         CASE WHEN COALESCE(people.posts, 0) >= v_min_posts AND people.raters >= v_min_posts AND people.rater_weight > 0
           THEN people.worth_weighted / people.rater_weight END,
         COALESCE(prices.givers, 0),
         CASE WHEN COALESCE(prices.givers, 0) >= v_min_givers THEN prices.median END,
         COALESCE(prices.givers, 0) >= v_min_givers AND prices.spread >= v_spread,
         CASE WHEN COALESCE(people.posts, 0) >= v_min_posts AND people.raters >= v_min_posts
           THEN private.summarise_tags(tags.counts, v_opposites, v_margin)
           ELSE private.summarise_tags(NULL, v_opposites, v_margin) END,
         (COALESCE(people.recent_worth, 0) + v_prior * v_mean) / (COALESCE(people.recent_weight, 0) + v_prior),
         place.status = 'live' AND COALESCE(posts.any_photo, false)
  FROM places_in_scope AS scope
  JOIN app.places AS place ON place.id = scope.place_id
  LEFT JOIN posts_per_place AS posts ON posts.place_id = scope.place_id
  LEFT JOIN people_per_place AS people ON people.place_id = scope.place_id
  LEFT JOIN prices_per_place AS prices ON prices.place_id = scope.place_id
  LEFT JOIN tags_per_place AS tags ON tags.place_id = scope.place_id
  ON CONFLICT (place_id) DO UPDATE
  SET eligible_public_post_count = EXCLUDED.eligible_public_post_count,
      raters = EXCLUDED.raters,
      rater_weight = EXCLUDED.rater_weight,
      worth_weighted = EXCLUDED.worth_weighted,
      worth_rate = EXCLUDED.worth_rate,
      price_givers = EXCLUDED.price_givers,
      price_median = EXCLUDED.price_median,
      price_varies = EXCLUDED.price_varies,
      top_tags = EXCLUDED.top_tags,
      score = EXCLUDED.score,
      public_pin = EXCLUDED.public_pin
  WHERE (stats.eligible_public_post_count, stats.raters, stats.rater_weight, stats.worth_weighted, stats.worth_rate,
         stats.price_givers, stats.price_median, stats.price_varies, stats.top_tags, stats.score, stats.public_pin)
    IS DISTINCT FROM
        (EXCLUDED.eligible_public_post_count, EXCLUDED.raters, EXCLUDED.rater_weight, EXCLUDED.worth_weighted,
         EXCLUDED.worth_rate, EXCLUDED.price_givers, EXCLUDED.price_median, EXCLUDED.price_varies, EXCLUDED.top_tags,
         EXCLUDED.score, EXCLUDED.public_pin);
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$function$;

REVOKE ALL ON FUNCTION
  private.set_post_state(uuid, text),
  private.approve_held_edit(uuid, text),
  private.hide_comments_between(uuid, uuid),
  private.set_member_status(uuid, text),
  private.mark_cohort(uuid, text, boolean),
  private.apply_sanction(uuid, text, timestamptz),
  private.set_rating_status(uuid, text),
  private.set_app_config(text, jsonb),
  private.config_shape_ok(jsonb, jsonb, text),
  private.health_facts()
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
