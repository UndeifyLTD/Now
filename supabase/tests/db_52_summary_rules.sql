-- DB-52 summary rules: tags from 3 people's counted public posts, top 3 per group, "Mixed" for an
-- opposite pair without a clear lead (FR-PLC-14), the price "Varies" (FR-PLC-15), and nothing
-- below the summary threshold or from posts a stranger can't see (P16).
BEGIN;
SELECT plan(15);

-- The tag summary on its own.
SELECT is(
  private.summarise_tags(NULL, '[["chill", "turn_up"]]', 0.2), '{"vibe": [], "practical": []}'::jsonb,
  'no tags past the threshold: empty groups'
);
SELECT is(
  private.summarise_tags('{"chill": 5, "turn_up": 5, "parking": 3}', '[["chill", "turn_up"]]', 0.2),
  '{"vibe": [{"mixed": ["chill", "turn_up"]}], "practical": [{"tag": "parking"}]}'::jsonb,
  'an opposite pair without a clear lead is Mixed'
);
SELECT is(
  private.summarise_tags('{"chill": 8, "turn_up": 3}', '[["chill", "turn_up"]]', 0.2),
  '{"vibe": [{"tag": "chill"}], "practical": []}'::jsonb,
  'with a clear lead only the leader shows'
);
SELECT is(
  private.summarise_tags('{"dress_code": 6, "parking": 5, "noise": 4, "group_size": 3}', '[]', 0.2),
  '{"vibe": [], "practical": [{"tag": "dress_code"}, {"tag": "parking"}, {"tag": "noise"}]}'::jsonb,
  'at most 3 per group, most people first'
);
SELECT is(
  private.summarise_tags('{"amapiano": 4, "date_spot": 4, "owambe": 9}', '[]', 0.2),
  '{"vibe": [{"tag": "amapiano"}, {"tag": "date_spot"}], "practical": []}'::jsonb,
  'ties go by name, and a tag that isn''t NOW''s is ignored'
);
SELECT ok(
  private.summarise_tags('{"chill": 5}', '[]', 0.2)::text NOT LIKE '%5%', 'no counts are given out'
);

-- Through the hourly refresh.
SELECT set_config('now.bulk_mode', 'on', true);
INSERT INTO auth.users (id, aud, role, phone)
SELECT ('00000000-0000-4000-8000-0000000052' || lpad(n::text, 2, '0'))::uuid, 'authenticated', 'authenticated',
       '2348000052' || lpad(n::text, 2, '0')
FROM generate_series(1, 8) AS n;
INSERT INTO app.members (id, username)
SELECT ('00000000-0000-4000-8000-0000000052' || lpad(n::text, 2, '0'))::uuid, 'db52_' || n FROM generate_series(1, 8) AS n;
CREATE FUNCTION pg_temp.m(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000052' || lpad(p_n::text, 2, '0'))::uuid;
$$;
CREATE FUNCTION pg_temp.pl(p_n int) RETURNS uuid LANGUAGE sql AS $$
  SELECT ('00000000-0000-4000-8000-0000000052a' || p_n)::uuid;
$$;
INSERT INTO app.places (id, name, category_id, geom, source, status)
SELECT pg_temp.pl(n), 'Summary ' || n, 'restaurant', extensions.ST_SetSRID(extensions.ST_MakePoint(3.47 + n / 100.0, 6.44), 4326), 'team', 'live'
FROM generate_series(1, 3) AS n;
-- A public post two hours old with its tags and rating.
CREATE FUNCTION pg_temp.post(
  p_n int, p_member int, p_place int, p_tags text[], p_price text DEFAULT NULL, p_audience text DEFAULT 'public'
) RETURNS void LANGUAGE sql AS $$
  INSERT INTO app.posts (id, client_id, author_id, place_id, audience, status, publish_at, published_on, day_rank, tags, created_at)
  VALUES (('00000000-0000-4000-8000-0000000053' || lpad(p_n::text, 2, '0'))::uuid, ('00000000-0000-4000-8000-0000000053' || lpad(p_n::text, 2, '0'))::uuid,
          pg_temp.m(p_member), pg_temp.pl(p_place), p_audience, 'live', now() - interval '2 hours', current_date, p_n, p_tags,
          now() - interval '2 hours');
  INSERT INTO app.ratings (member_id, place_id, verdict, price_bucket, source, source_id, status, active_from, created_at)
  VALUES (pg_temp.m(p_member), pg_temp.pl(p_place), 'worth_it', p_price, 'post',
          ('00000000-0000-4000-8000-0000000053' || lpad(p_n::text, 2, '0'))::uuid, 'active', now() - interval '2 hours',
          now() - interval '2 hours')
  ON CONFLICT DO NOTHING;
$$;

-- Place 1: three people; chill from all three, turn up from two (a 3-2 split is no clear lead,
-- but turn up is below 3 people so chill stands alone), parking from three.
SELECT pg_temp.post(1, 1, 1, ARRAY['chill', 'parking'], 'under_10k');
SELECT pg_temp.post(2, 2, 1, ARRAY['chill', 'turn_up', 'parking'], '20k_35k');
SELECT pg_temp.post(3, 3, 1, ARRAY['chill', 'turn_up', 'parking'], '35k_plus');
-- A friends post never adds to the public summary.
SELECT pg_temp.post(4, 4, 1, ARRAY['turn_up', 'noise'], p_audience => 'friends');
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT top_tags FROM app.place_stats WHERE place_id = pg_temp.pl(1)),
  '{"vibe": [{"tag": "chill"}], "practical": [{"tag": "parking"}]}'::jsonb,
  'a tag shows once 3 people''s public posts carry it; a friends post adds nothing'
);
SELECT ok(
  (SELECT price_varies AND price_median IS NOT NULL FROM app.place_stats WHERE place_id = pg_temp.pl(1)),
  'prices from under 10k to 35k plus show as Varies'
);

-- One more person saying turn up makes it 3 against 3: Mixed.
SELECT pg_temp.post(5, 5, 1, ARRAY['turn_up']);
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT top_tags -> 'vibe' FROM app.place_stats WHERE place_id = pg_temp.pl(1)), '[{"mixed": ["chill", "turn_up"]}]'::jsonb,
  'chill and turn up from as many people is Mixed'
);

-- People, not posts: one person's three posts make no tag.
SELECT pg_temp.post(6, 6, 2, ARRAY['date_spot'], '10k_20k');
SELECT pg_temp.post(7, 6, 2, ARRAY['date_spot']);
SELECT pg_temp.post(8, 6, 2, ARRAY['date_spot']);
SELECT pg_temp.post(9, 7, 2, ARRAY['noise'], '10k_20k');
SELECT pg_temp.post(10, 8, 2, ARRAY['noise'], '20k_35k');
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT top_tags FROM app.place_stats WHERE place_id = pg_temp.pl(2)), '{"vibe": [], "practical": []}'::jsonb,
  'one person''s three posts make no tag, and two people make none'
);
SELECT ok(
  (SELECT NOT price_varies AND price_median = '10k_20k' FROM app.place_stats WHERE place_id = pg_temp.pl(2)),
  'prices close together show the middle bucket, not Varies'
);

-- Below the summary threshold: no tags at all.
SELECT pg_temp.post(11, 1, 3, ARRAY['amapiano']);
SELECT pg_temp.post(12, 2, 3, ARRAY['amapiano']);
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT row(top_tags, price_varies)::text FROM app.place_stats WHERE place_id = pg_temp.pl(3)),
  '("{""vibe"": [], ""practical"": []}",f)',
  'below 3 people there is no tag summary and no Varies'
);

-- The settings: the pairs and the margin are founder settings, checked like the others.
SELECT pg_temp.post(13, 6, 1, ARRAY['chill']);
SELECT pg_temp.post(14, 7, 1, ARRAY['chill']);
SELECT pg_temp.post(15, 8, 1, ARRAY['chill']);
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT top_tags -> 'vibe' FROM app.place_stats WHERE place_id = pg_temp.pl(1)), '[{"tag": "chill"}]'::jsonb,
  'six people for chill against three for turn up is a clear lead at the 0.2 margin'
);
UPDATE app.app_config SET value = value || '{"mixed_margin": 0.5}'::jsonb WHERE key = 'place_ranking';
SELECT private.refresh_place_stats();
SELECT is(
  (SELECT top_tags -> 'vibe' FROM app.place_stats WHERE place_id = pg_temp.pl(1)), '[{"mixed": ["chill", "turn_up"]}]'::jsonb,
  'and Mixed when the founders set the margin to 0.5'
);
UPDATE app.app_config SET value = value - 'tag_opposites' WHERE key = 'place_ranking';
SELECT throws_ok($$SELECT private.refresh_place_stats()$$, 'P0001', 'server error', 'a missing setting fails closed');

SELECT * FROM finish();
ROLLBACK;
