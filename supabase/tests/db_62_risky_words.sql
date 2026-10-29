-- DB-62 the risky-word check (FR-POST-06, RV3-16, EC-58, EC-114): the list is closed to the API,
-- stored in normal form and versioned; whole words and phrases are held through case,
-- punctuation, accents, tone marks, full-width and look-alike letters, invisible characters and
-- spaced-out letters, and words that merely contain a term are not.
BEGIN;
SELECT plan(36);

-- The list and its version.
SELECT ok(
  NOT has_table_privilege('anon', 'app.risky_terms', 'SELECT')
    AND NOT has_table_privilege('authenticated', 'app.risky_terms', 'SELECT')
    AND NOT has_table_privilege('service_role', 'app.risky_terms', 'SELECT'),
  'no API role can read the list (get_app_config would show it to guests)'
);
SELECT ok(
  NOT has_function_privilege('anon', 'private.normalise_text(text)', 'EXECUTE')
    AND NOT has_function_privilege('authenticated', 'private.normalise_text(text)', 'EXECUTE')
    AND NOT has_function_privilege('service_role', 'private.normalise_text(text)', 'EXECUTE'),
  'no API role can call the normaliser'
);
SELECT is((SELECT value FROM app.app_config WHERE key = 'risky_word_list_version'), '1'::jsonb,
  'the starting list is version 1');
INSERT INTO app.risky_terms (term) VALUES ('db62 test phrase'), ('db62word');
SELECT is((SELECT value FROM app.app_config WHERE key = 'risky_word_list_version'), '2'::jsonb,
  'adding terms in one statement raises the version once');
DELETE FROM app.risky_terms WHERE term = 'db62word';
SELECT is((SELECT value FROM app.app_config WHERE key = 'risky_word_list_version'), '3'::jsonb,
  'removing a term raises it again');
SELECT throws_ok($$INSERT INTO app.risky_terms (term) VALUES ('Scam!')$$, '23514', NULL,
  'a term must be stored in normal form');
SELECT throws_ok($$INSERT INTO app.risky_terms (term) VALUES ('')$$, '23514', NULL, 'an empty term is refused');
SELECT is((SELECT count(*)::integer FROM app.risky_terms WHERE term = private.normalise_text(term)),
  (SELECT count(*)::integer FROM app.risky_terms), 'every stored term is in normal form');

-- The normaliser.
SELECT is(private.normalise_text(NULL), NULL, 'null stays null');
SELECT is(private.normalise_text(E'  Ọjà  ÒYÍNBÓ,\tèkó!! '), 'oja oyinbo eko', 'tone marks, dots and case go; runs of anything else become one space');
SELECT is(private.normalise_text(U&'\FF33\FF23\FF21\FF2D'), 'scam', 'full-width letters fold');
SELECT is(private.normalise_text(U&'sc\200Bam'), 'scam', 'a zero-width space is removed, not turned into a space');
SELECT is(private.normalise_text(U&'s\00ADc\2060a\FEFFm'), 'scam', 'soft hyphen, word joiner and byte-order mark are removed');
SELECT is(private.normalise_text(U&'\0455\0441\0430\043C'), 'scam', 'Cyrillic look-alikes become Latin');
SELECT is(private.normalise_text(U&'fr\03B1ud'), 'fraud', 'a Greek alpha becomes a');

-- Held (FR-POST-06).
SELECT is(private.check_risky_text('Avoid, total SCAM.'), true, 'a risky word is held, any case');
SELECT is(private.check_risky_text('scàm'), true, 'an accent does not hide it');
SELECT is(private.check_risky_text(U&'sc\200Bam artists'), true, 'a zero-width space does not hide it');
SELECT is(private.check_risky_text(U&'pure \0455\0441\0430\043C'), true, 'look-alike letters do not hide it');
SELECT is(private.check_risky_text('they will s c a m you'), true, 'spaced-out letters do not hide it');
SELECT is(private.check_risky_text('s.c.a.m'), true, 'dotted letters do not hide it');
SELECT is(private.check_risky_text(E'Everything was expired\nfood, avoid'), true, 'a phrase broken across a line is held');
SELECT is(private.check_risky_text(E'my friend got\nfood poisoning? no, poisoned'), true, 'a word on a new line is held');
SELECT is(private.check_risky_text(E'yahoo-boys\neverywhere'), true, 'a phrase joined by punctuation is held');
SELECT is(private.check_risky_text('db62 test   phrase!'), true, 'a phrase added to the list is held at once');
SELECT is(private.check_risky_text('expired, food'), true, 'a phrase split by a comma is still the phrase');

-- Not held.
SELECT is(private.check_risky_text(NULL), false, 'no text is not held (false, not null)');
SELECT is(private.check_risky_text(' .,! '), false, 'punctuation alone is not held');
SELECT is(private.check_risky_text('The scampi was lovely'), false, 'a word containing a term is not held');
SELECT is(private.check_risky_text('Grapes and rapeseed oil'), false, 'neither is one containing a short term');
SELECT is(private.check_risky_text('Worth it. Jollof was 10/10, go before 8pm'), false, 'an ordinary review is not held');
SELECT is(private.check_risky_text('I am a b c fan'), false, 'joined single letters that spell nothing are not held');
SELECT is(private.check_risky_text('db62word'), false, 'a removed term is no longer held');

-- Speed: the longest text a member can send, many times over the post limit, is checked quickly.
SELECT ok(
  (SELECT clock_timestamp() - t < interval '2 seconds'
   FROM (SELECT clock_timestamp() AS t) AS start, LATERAL (SELECT private.check_risky_text(repeat('a b ', 2500))) AS c),
  'a 10,000-character text of single letters is checked in under 2 seconds'
);

-- The check is the one create_post uses: a post with a risky word waits for a person.
SELECT is(
  (SELECT count(*)::integer FROM pg_catalog.pg_proc
   WHERE oid = 'private.check_risky_text(text)'::regprocedure AND prosrc LIKE '%risky_terms%'),
  1,
  'the real check, not the stub, is in place'
);
SELECT is(obj_description('private.check_risky_text(text)'::regprocedure, 'pg_proc'), NULL,
  'and it is no longer tagged as a contract stub');

SELECT * FROM finish();
ROLLBACK;
