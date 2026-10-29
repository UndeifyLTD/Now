-- DB-62: the risky-word check (F-03 step 5, FR-POST-06, RV3-16, EC-58, EC-114). Replaces the DB-18
-- stub with the same signature: private.check_risky_text(p_text) is true when a post's or
-- comment's text must be held for a person to read first. The text is normalised, then whole
-- words and phrases are matched as plain strings, never as regular expressions built from the
-- list, so a list entry can't become a slow or broken pattern and "scampi" doesn't trip "scam".
-- Spelling tricks such as "sc4m" still pass; reports are the backstop (system architecture §6).
--
-- The list lives in app.risky_terms (Isaac's, closed to every API role): get_app_config shows
-- every app_config key to guests, so a list kept there would tell people what to misspell. Its
-- version is app_config's risky_word_list_version (reserved by DB-05), raised by a trigger
-- whenever the list changes, so a held post can be traced to the list that held it.
-- Drafted by Junior for Isaac, 2026-10-29.
BEGIN;

-- Invisible characters people use to split a word ("sc<zero-width space>am"): removed, not turned
-- into spaces. Soft hyphen, combining grapheme joiner, Arabic letter mark, Hangul fillers,
-- Mongolian vowel separator, zero-width space and joiners, direction marks and embeddings, word
-- joiner and invisible operators, and the byte-order mark.
CREATE FUNCTION private.invisible_chars()
RETURNS text
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.string_agg(pg_catalog.chr(code), '' ORDER BY code)
  FROM (
    SELECT pg_catalog.unnest(ARRAY[173, 847, 1564, 4447, 4448, 6158, 12644, 65279, 65440]) AS code
    UNION ALL SELECT pg_catalog.generate_series(8203, 8207)
    UNION ALL SELECT pg_catalog.generate_series(8234, 8238)
    UNION ALL SELECT pg_catalog.generate_series(8288, 8303)
  ) AS invisible;
$function$;

-- Combining marks left after NFD decomposition: accents and Yoruba tone marks and dots
-- (U+0300-036F, 1AB0-1AFF, 1DC0-1DFF, 20D0-20FF, FE20-FE2F).
CREATE FUNCTION private.combining_marks()
RETURNS text
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.string_agg(pg_catalog.chr(code), '' ORDER BY code)
  FROM (
    SELECT pg_catalog.generate_series(768, 879) AS code
    UNION ALL SELECT pg_catalog.generate_series(6832, 6911)
    UNION ALL SELECT pg_catalog.generate_series(7616, 7679)
    UNION ALL SELECT pg_catalog.generate_series(8400, 8447)
    UNION ALL SELECT pg_catalog.generate_series(65056, 65071)
  ) AS marks;
$function$;

-- Text as the check reads it: compatibility forms folded (full-width and styled letters, NFKC),
-- invisible characters removed, lower case, accents and tone marks removed, Cyrillic and Greek
-- letters that look Latin turned into the Latin letter, and every run of anything that isn't a
-- letter or digit turned into one space, trimmed. Null for null. The fixed character class
-- below is the only pattern used; nothing from the list or the member is ever a pattern.
CREATE FUNCTION private.normalise_text(p_text text)
RETURNS text
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
SECURITY INVOKER
SET search_path = ''
AS $function$
  SELECT pg_catalog.btrim(pg_catalog.regexp_replace(
    pg_catalog.translate(
      pg_catalog.translate(
        normalize(
          pg_catalog.lower(
            pg_catalog.translate(normalize(p_text, NFKC), private.invisible_chars(), '')
          ),
          NFD
        ),
        private.combining_marks(),
        ''
      ),
      -- Look-alikes: Cyrillic а в е к м н о р с т у х і ј ѕ ԁ ԛ ԝ and Greek α ο ρ τ υ ν κ ι.
      U&'\0430\0432\0435\043A\043C\043D\043E\0440\0441\0442\0443\0445\0456\0458\0455\0501\051B\051D\03B1\03BF\03C1\03C4\03C5\03BD\03BA\03B9',
      'abekmhopctyxijsdqwaoptuvki'
    ),
    '[^[:alnum:]]+', ' ', 'g'
  ));
$function$;

-- The list: one normalised word or phrase a row ("scam", "food poisoning"). A row must already
-- be in normal form, so what is stored is exactly what is matched.
CREATE TABLE app.risky_terms (
  term text PRIMARY KEY CHECK (term <> '' AND pg_catalog.length(term) <= 60 AND term = private.normalise_text(term)),
  added_on date NOT NULL DEFAULT (pg_catalog.now() AT TIME ZONE 'Africa/Lagos')::date
);

ALTER TABLE app.risky_terms ENABLE ROW LEVEL SECURITY;
CREATE POLICY risky_terms_no_direct_api_access ON app.risky_terms
  FOR ALL TO anon, authenticated, service_role USING (false) WITH CHECK (false);
REVOKE ALL ON TABLE app.risky_terms FROM PUBLIC, anon, authenticated, service_role;

-- The version goes up by one with every change to the list (statement level, so a bulk edit is
-- one version). DB-05 reserved the key with null; the first change makes it 1. The trigger is
-- created before the starting list goes in, so this migration leaves version 1.
CREATE FUNCTION private.risky_terms_changed()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $function$
BEGIN
  UPDATE app.app_config AS config
  SET value = pg_catalog.to_jsonb(COALESCE((config.value #>> '{}')::integer, 0) + 1)
  WHERE config.key = 'risky_word_list_version';
  RETURN NULL;
END;
$function$;

CREATE TRIGGER risky_terms_changed
AFTER INSERT OR UPDATE OR DELETE OR TRUNCATE ON app.risky_terms
FOR EACH STATEMENT EXECUTE FUNCTION private.risky_terms_changed();

-- Starting list (FR-POST-06: scam, poison, fraud, and the claims that most often bring a legal
-- complaint or point at a safety problem). Founders change it; staff names are added by the
-- founders when the team is set, since a common first name would hold half of Lagos.
INSERT INTO app.risky_terms (term) VALUES
  ('scam'), ('scams'), ('scammer'), ('scammers'), ('scammed'), ('scamming'),
  ('fraud'), ('frauds'), ('fraudster'), ('fraudsters'), ('fraudulent'),
  ('poison'), ('poisoned'), ('poisoning'), ('poisonous'),
  ('419'), ('yahoo boys'), ('rip off'), ('ripoff'), ('ripped off'),
  ('thief'), ('thieves'), ('robbed'), ('robbery'),
  ('drugged'), ('spiked my drink'), ('spiked our drinks'),
  ('rape'), ('raped'), ('molested'), ('assaulted'), ('kidnap'), ('kidnapped'),
  ('cockroach'), ('cockroaches'), ('rats'), ('maggots'), ('expired food');

-- The check (contract unchanged: STABLE, not STRICT, never null). A term matches as a whole word
-- or phrase in the normalised text, or in the text with runs of single letters joined, so
-- "s c a m" and "s.c.a.m" are caught too ("a 419 b" joins nothing: only one-letter runs of two
-- or more are joined, and the original words are still checked).
CREATE OR REPLACE FUNCTION private.check_risky_text(p_text text)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $function$
DECLARE
  v_words text[];
  v_text text;
  v_joined text := '';
  v_run text := '';
  v_word text;
BEGIN
  v_text := private.normalise_text(pg_catalog.left(p_text, 5000));
  IF v_text IS NULL OR v_text = '' THEN
    RETURN false;
  END IF;
  v_words := pg_catalog.string_to_array(v_text, ' ');
  FOREACH v_word IN ARRAY v_words LOOP
    IF pg_catalog.length(v_word) = 1 THEN
      v_run := v_run || v_word;
    ELSE
      IF pg_catalog.length(v_run) > 1 THEN v_joined := v_joined || ' ' || v_run; END IF;
      v_run := '';
    END IF;
  END LOOP;
  IF pg_catalog.length(v_run) > 1 THEN v_joined := v_joined || ' ' || v_run; END IF;
  v_text := ' ' || v_text || ' ';
  v_joined := v_joined || ' ';
  RETURN EXISTS (
    SELECT 1 FROM app.risky_terms AS risky
    WHERE pg_catalog.strpos(v_text, ' ' || risky.term || ' ') > 0
       OR pg_catalog.strpos(v_joined, ' ' || risky.term || ' ') > 0
  );
END;
$function$;

COMMENT ON FUNCTION private.check_risky_text(text) IS NULL;

REVOKE ALL ON FUNCTION
  private.invisible_chars(),
  private.combining_marks(),
  private.normalise_text(text),
  private.risky_terms_changed(),
  private.check_risky_text(text)
FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
