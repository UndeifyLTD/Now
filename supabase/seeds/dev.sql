-- DB-09: development seed data. Never loaded in production: config.toml keeps seeding off, so
-- `supabase start`, `db reset` and CI never load it; load it by hand with `pnpm db:seed`, which
-- only reaches the local database (never run this file with --linked, --db-url or the SQL editor).
-- It refuses a database that has any login or member it didn't make, or any beta tester (which
-- staging and production have from the first tester), and does nothing a second time. One DO
-- block, so it runs as one statement and all or nothing (`supabase db query` takes one statement).
--
-- Every kind of member (public, private, team, founding poster, banned, deleting), follows,
-- friendships, a follow request, a block, a mute, a list, places (live, pending, closed) and
-- posts in every audience and status. Posts go live through the real publish step (DB-34), so
-- inbox rows and ratings come out as they would in the app. All names are made up; the phone
-- numbers have 12 digits, one short of a Nigerian number (234 and 10 digits), so no SMS can reach
-- them. Seed IDs all start 00000000-5eed-.
DO $seed$
DECLARE
  v_id text := '00000000-5eed-4000-8000-0000000000';
BEGIN
  IF EXISTS (SELECT 1 FROM app.members WHERE id::text NOT LIKE '00000000-5eed-%')
    OR EXISTS (SELECT 1 FROM auth.users WHERE id::text NOT LIKE '00000000-5eed-%')
    OR EXISTS (SELECT 1 FROM app.beta_testers)
  THEN
    RAISE EXCEPTION 'refusing to seed: this database has logins, members or testers the seed did not make';
  END IF;
  IF EXISTS (SELECT 1 FROM app.members WHERE id::text LIKE '00000000-5eed-%') THEN
    RAISE NOTICE 'already seeded';
    RETURN;
  END IF;

  -- Members: 01 Ada (founding poster), 02 Tunde, 03 Chioma (private account), 04 the team,
  -- 05 a banned account, 06 an account being deleted, 07 Kemi.
  INSERT INTO auth.users (id, aud, role, phone)
  SELECT (v_id || n)::uuid, 'authenticated', 'authenticated', '23480000990' || right(n, 1)
  FROM unnest(ARRAY['01', '02', '03', '04', '05', '06', '07']) AS n;
  INSERT INTO app.members (id, username, display_name, bio, home_city, is_private, status, is_team, cohort)
  VALUES
    ((v_id || '01')::uuid, 'ada.eats', 'Ada', 'Suya first, questions later.', 'Lagos', false, 'active', false, 'founding_poster'),
    ((v_id || '02')::uuid, 'tunde_out', 'Tunde', NULL, 'Lagos', false, 'active', false, 'member'),
    ((v_id || '03')::uuid, 'chioma.k', 'Chioma', 'Private account.', 'Lagos', true, 'active', false, 'member'),
    ((v_id || '04')::uuid, 'seed_team', 'NOW team (seed)', NULL, 'Lagos', false, 'active', true, 'team'),
    ((v_id || '05')::uuid, 'spam_seed', NULL, NULL, NULL, false, 'banned', false, 'member'),
    ((v_id || '06')::uuid, 'leaving_seed', NULL, NULL, NULL, false, 'pending_deletion', false, 'member'),
    ((v_id || '07')::uuid, 'kemi_vi', 'Kemi', 'Victoria Island weekends.', 'Lagos', false, 'active', false, 'member');
  INSERT INTO app.member_private (member_id, is_18_plus, rules_version, interests)
  SELECT id, true, 1, ARRAY['eat', 'drinks'] FROM app.members WHERE id::text LIKE '00000000-5eed-%';

  -- Ada and Tunde are friends, as are Tunde and Kemi; Ada follows Chioma (approved); Kemi follows
  -- Ada one way and has asked to follow Chioma; Chioma blocked the banned account; Kemi mutes Tunde.
  INSERT INTO app.follows (follower_id, followed_id)
  VALUES
    ((v_id || '01')::uuid, (v_id || '02')::uuid), ((v_id || '02')::uuid, (v_id || '01')::uuid),
    ((v_id || '02')::uuid, (v_id || '07')::uuid), ((v_id || '07')::uuid, (v_id || '02')::uuid),
    ((v_id || '01')::uuid, (v_id || '03')::uuid),
    ((v_id || '07')::uuid, (v_id || '01')::uuid);
  INSERT INTO app.follow_requests (requester_id, target_id) VALUES ((v_id || '07')::uuid, (v_id || '03')::uuid);
  INSERT INTO app.block_pairs (a_id, b_id, blocker_id)
  VALUES ((v_id || '03')::uuid, (v_id || '05')::uuid, (v_id || '03')::uuid),
         ((v_id || '05')::uuid, (v_id || '03')::uuid, (v_id || '03')::uuid);
  INSERT INTO app.mutes (member_id, muted_id) VALUES ((v_id || '07')::uuid, (v_id || '02')::uuid);
  INSERT INTO app.audience_lists (id, owner_id, name) VALUES ((v_id || 'c1')::uuid, (v_id || '01')::uuid, 'Suya squad');
  INSERT INTO app.audience_list_members (list_id, member_id) VALUES ((v_id || 'c1')::uuid, (v_id || '02')::uuid);

  -- Places around Lekki and Victoria Island: live, a member's pending place, and a closed one.
  INSERT INTO app.places (id, name, category_id, geom, source, status, added_by)
  VALUES
    ((v_id || 'a1')::uuid, 'Seed Suya Spot', 'street_food', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4706, 6.4397), 4326), 'team', 'live', NULL),
    ((v_id || 'a2')::uuid, 'Seed Rooftop Lounge', 'lounge', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4219, 6.4281), 4326), 'team', 'live', NULL),
    ((v_id || 'a3')::uuid, 'Seed Art House', 'art_gallery', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4312, 6.4265), 4326), 'team', 'live', NULL),
    ((v_id || 'a4')::uuid, 'Mama Seed Kitchen', 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4815, 6.4432), 4326), 'member', 'pending', (v_id || '01')::uuid),
    ((v_id || 'a5')::uuid, 'Seed Old Cinema', 'cinema', extensions.ST_SetSRID(extensions.ST_MakePoint(3.4157, 6.4318), 4326), 'team', 'closed', NULL);

  -- Posts: (post, author, place, audience, verdict, price, tags, text). Each is written as
  -- scheduled and due, rated, then published or set to its status below.
  INSERT INTO app.posts (id, client_id, author_id, place_id, audience, list_id, text, tags, publish_at, visited_month)
  SELECT (v_id || p.n)::uuid, (v_id || p.n)::uuid, (v_id || p.author)::uuid, (v_id || p.place)::uuid, p.audience,
         CASE WHEN p.audience = 'list' THEN (v_id || 'c1')::uuid END, p.text, p.tags,
         CASE WHEN p.n = 'b8' THEN pg_catalog.now() + interval '1 hour' ELSE pg_catalog.now() - interval '1 minute' END,
         CASE WHEN p.n = 'bf' THEN pg_catalog.date_trunc('month', pg_catalog.now() - interval '2 months')::date END
  FROM (VALUES
    ('b1', '01', 'a1', 'public', 'Best suya on the island. Go early.', ARRAY['chill']),
    ('b2', '02', 'a1', 'public', 'Decent, but the queue is long.', ARRAY['group_size']),
    ('b3', '07', 'a2', 'public', 'Great view, strict dress code.', ARRAY['turn_up', 'dress_code']),
    ('b4', '02', 'a2', 'friends', 'Too loud for me.', ARRAY['noise']),
    ('b5', '01', 'a3', 'list', 'Quiet afternoon here.', ARRAY['chill']),
    ('b6', '01', 'a2', 'picked', 'Tunde, we have to go back.', ARRAY['date_spot']),
    ('b7', '07', 'a3', 'only_me', 'Note to self: Thursday openings.', '{}'),
    ('b8', '01', 'a3', 'public', 'Going tonight.', '{}'),
    ('b9', '02', 'a1', 'public', 'Waiting for review in the seed.', '{}'),
    ('ba', '01', 'a3', 'public', 'Hidden by staff in the seed.', '{}'),
    ('bb', '07', 'a1', 'public', 'Removed by staff in the seed.', '{}'),
    ('bc', '02', 'a2', 'public', 'Deleted by its author in the seed.', '{}'),
    ('bd', '03', 'a1', 'public', 'From a private account.', ARRAY['chill']),
    ('be', '01', 'a4', 'public', 'My new spot, not checked yet.', '{}'),
    ('bf', '02', 'a5', 'public', 'Before it closed.', '{}'),
    ('b0', '04', 'a1', 'public', 'Team visit.', ARRAY['parking'])
  ) AS p(n, author, place, audience, text, tags);
  INSERT INTO app.post_picks (post_id, member_id) VALUES ((v_id || 'b6')::uuid, (v_id || '02')::uuid);
  INSERT INTO app.photos (id, owner_id, status)
  VALUES ((v_id || 'f1')::uuid, (v_id || '01')::uuid, 'attached'), ((v_id || 'f2')::uuid, (v_id || '07')::uuid, 'attached');
  INSERT INTO app.post_photos (post_id, photo_id, position, location_result)
  VALUES ((v_id || 'b1')::uuid, (v_id || 'f1')::uuid, 1, 'matches'), ((v_id || 'b3')::uuid, (v_id || 'f2')::uuid, 1, 'far_away');

  -- Ratings, as create_post takes them, in post order so a second post at a place always reuses
  -- the first's verdict.
  PERFORM private.take_rating(post.author_id, post.place_id, r.verdict, r.price, 'post', post.id)
  FROM (VALUES
    ('b1', 'worth_it', 'under_10k'), ('b2', 'mid', '10k_20k'), ('b3', 'worth_it', '20k_35k'), ('b4', 'no', NULL),
    ('b5', 'worth_it', NULL), ('b6', 'worth_it', '20k_35k'), ('b7', 'mid', NULL), ('b8', 'worth_it', NULL),
    ('b9', 'no', NULL), ('ba', 'mid', NULL), ('bb', 'no', 'under_10k'), ('bc', 'mid', NULL),
    ('bd', 'worth_it', 'under_10k'), ('be', 'worth_it', 'under_10k'), ('bf', 'mid', '10k_20k'), ('b0', 'worth_it', 'under_10k')
  ) AS r(n, verdict, price)
  JOIN app.posts AS post ON post.id = (v_id || r.n)::uuid
  ORDER BY post.id;

  -- Held for risky words, and deleted, before ever going out. These direct status changes, and the
  -- staff ones below, are seed shortcuts: the app goes through create_post, delete_post (DB-35)
  -- and set_post_state (DB-57), which also log the change. Don't copy them into app code.
  UPDATE app.posts SET status = 'held', held_reason = 'risky_words' WHERE id = (v_id || 'b9')::uuid;
  UPDATE app.posts SET status = 'deleted', deleted_on = private.lagos_date() WHERE id = (v_id || 'bc')::uuid;

  -- Everything else due goes out through the one publish step.
  PERFORM private.publish_due_posts();

  -- Staff decisions after publishing.
  UPDATE app.posts SET status = 'hidden' WHERE id = (v_id || 'ba')::uuid;
  UPDATE app.posts SET status = 'removed' WHERE id = (v_id || 'bb')::uuid;

  -- A like and a comment.
  INSERT INTO app.likes (post_id, member_id) VALUES ((v_id || 'b1')::uuid, (v_id || '02')::uuid);
  INSERT INTO app.comments (post_id, author_id, text) VALUES ((v_id || 'b1')::uuid, (v_id || '07')::uuid, 'Adding it to my list.');

  PERFORM private.refresh_place_stats(true);
END;
$seed$;
