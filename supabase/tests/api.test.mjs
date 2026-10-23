import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { existsSync } from 'node:fs';
import path from 'node:path';
import { after, before, describe, test } from 'node:test';
import { createClient } from '@supabase/supabase-js';

import { assertVisibilityPair } from './api/assertions.mjs';
import { createDomainFactories, createMemberFactory } from './api/factories.mjs';

const windowsCliScript = path.join(
  process.env.APPDATA ?? '',
  'npm',
  'node_modules',
  'supabase',
  'dist',
  'supabase.js',
);
const supabaseCommand =
  process.platform === 'win32' && existsSync(windowsCliScript) ? process.execPath : 'supabase';
const supabasePrefix = supabaseCommand === process.execPath ? [windowsCliScript] : [];
const runId = randomUUID().replaceAll('-', '');
const identityFunction = `db02_test_identity_${runId}`;
const writeProbeFunction = `db02_test_write_${runId}`;
// The write probe's own scratch table; follows, places and posts use the real tables.
const fixtureTables = {
  writeProbe: `db02_test_write_${runId}`,
};
const createdFixtureTables = new Set();

let apiUrl;
let anonKey;
let serviceRoleKey;
let admin;
let guest;
let member;
let factories;
const profileMembers = [];
const createdPlaces = [];
let identityProbeCreated = false;
let writeProbeCreated = false;

function localEnvironment() {
  const output = execFileSync(supabaseCommand, [...supabasePrefix, 'status', '-o', 'env'], {
    encoding: 'utf8',
  });
  const values = {};
  for (const line of output.split(/\r?\n/)) {
    const separator = line.indexOf('=');
    if (separator < 1) continue;
    const key = line.slice(0, separator);
    const raw = line.slice(separator + 1);
    try {
      values[key] = JSON.parse(raw);
    } catch {
      values[key] = raw;
    }
  }
  return values;
}

function runQuery(sql) {
  const output = execFileSync(
    supabaseCommand,
    // `--agent no` pins the output shape: when the CLI detects an AI agent it wraps rows as
    // `data: { rows }`, otherwise (as in CI) `data` is the bare array of rows.
    [...supabasePrefix, 'db', 'query', '--local', '--agent', 'no', '--output-format', 'stream-json', sql],
    { encoding: 'utf8' },
  );

  // stream-json is NDJSON: one JSON event per line.
  for (const line of output.split(/\r?\n/)) {
    if (!line.startsWith('{')) continue;
    let event;
    try {
      event = JSON.parse(line);
    } catch {
      continue;
    }
    if (event?.type !== 'result') continue;
    if (Array.isArray(event.data)) return event.data;
    if (Array.isArray(event.data?.rows)) return event.data.rows;
    throw new Error(`Unexpected supabase db query result shape: ${line.slice(0, 200)}`);
  }

  return [];
}

function createIdentityProbe() {
  runQuery(`
    CREATE FUNCTION api.${identityFunction}()
    RETURNS uuid
    LANGUAGE sql
    STABLE
    SET search_path = ''
    AS $function$ SELECT auth.uid() $function$;
  `);
  identityProbeCreated = true;
  runQuery(`GRANT EXECUTE ON FUNCTION api.${identityFunction}() TO anon, authenticated`);
}

function createFixtureTables() {
  for (const table of Object.values(fixtureTables)) {
    runQuery(`CREATE TABLE private.${table} (id uuid PRIMARY KEY, payload jsonb NOT NULL)`);
    createdFixtureTables.add(table);
  }
}

// A function that writes one row, to check a client can't make PostgREST roll back a write
// (DB-11 review L10): rate-limit counts and under-18 refusals depend on committing.
function createWriteProbe() {
  runQuery(`
    CREATE FUNCTION api.${writeProbeFunction}()
    RETURNS void
    LANGUAGE sql
    VOLATILE
    SECURITY DEFINER
    SET search_path = ''
    AS $function$
      INSERT INTO private.${fixtureTables.writeProbe} (id, payload)
      VALUES (extensions.gen_random_uuid(), '{"probe":"tx"}'::jsonb)
    $function$;
  `);
  writeProbeCreated = true;
  runQuery(`GRANT EXECUTE ON FUNCTION api.${writeProbeFunction}() TO authenticated`);
}

function countWriteProbeRows() {
  return Number(
    runQuery(`SELECT count(*)::int AS n FROM private.${fixtureTables.writeProbe} WHERE payload ->> 'probe' = 'tx'`)[0].n,
  );
}

describe('DB-02 local API harness', () => {
before(async () => {
  const environment = localEnvironment();
  apiUrl = environment.API_URL;
  anonKey = environment.ANON_KEY;
  serviceRoleKey = environment.SERVICE_ROLE_KEY;
  assert.ok(apiUrl && anonKey && serviceRoleKey, 'local Supabase API keys are required');

  const authOptions = { auth: { autoRefreshToken: false, persistSession: false, detectSessionInUrl: false } };
  admin = createClient(apiUrl, serviceRoleKey, authOptions);
  guest = createClient(apiUrl, anonKey, authOptions);
  createIdentityProbe();
  createFixtureTables();
  createWriteProbe();

  factories = createDomainFactories({
    createMember: createMemberFactory({ admin, apiUrl, anonKey, createClient }),
    runQuery,
  });
  member = await factories.member();
});

after(async () => {
  if (!apiUrl) return;
  const failures = [];
  // Profiles (and their posts) before the places those posts point at.
  for (const profileMember of profileMembers) {
    try {
      await profileMember.dispose();
    } catch (error) {
      failures.push(error);
    }
  }
  for (const placeId of createdPlaces) {
    try {
      // Any post a failed clean-up above left behind would block the place's delete.
      runQuery(`DELETE FROM app.posts WHERE place_id = '${placeId}'`);
      runQuery(`DELETE FROM app.places WHERE id = '${placeId}'`);
    } catch (error) {
      failures.push(error);
    }
  }
  if (member) {
    try {
      await member.dispose();
    } catch (error) {
      failures.push(error);
    }
  }
  for (const table of createdFixtureTables) {
    try {
      runQuery(`DROP TABLE IF EXISTS private.${table}`);
    } catch (error) {
      failures.push(error);
    }
  }
  if (identityProbeCreated) {
    try {
      runQuery(`DROP FUNCTION IF EXISTS api.${identityFunction}()`);
    } catch (error) {
      failures.push(error);
    }
  }
  if (writeProbeCreated) {
    try {
      runQuery(`DROP FUNCTION IF EXISTS api.${writeProbeFunction}()`);
    } catch (error) {
      failures.push(error);
    }
  }
  if (failures.length > 0) throw new AggregateError(failures, 'Failed to clean up local DB-02 fixtures.');
});

test('signed-in member sees their identity while a guest does not', async () => {
  await assertVisibilityPair({
    canSee: () => member.client.schema('api').rpc(identityFunction),
    cannotSee: () => guest.schema('api').rpc(identityFunction),
    expected: member.id,
  });
});

test('a client cannot make PostgREST roll back a write with Prefer: tx=rollback', async () => {
  const before = countWriteProbeRows();
  const { error } = await member.client
    .schema('api')
    .rpc(writeProbeFunction)
    .setHeader('Prefer', 'tx=rollback');
  assert.equal(error, null);
  assert.equal(countWriteProbeRows(), before + 1, 'the write must commit whatever the client asks');
});

test('the service key reaches its named admin_api functions and nothing in api', async () => {
  const allowed = await admin.schema('admin_api').rpc('sms_allowed', { p_phone: '2348000009999' });
  assert.equal(allowed.error, null);
  assert.equal(allowed.data, false);
  const refused = await admin.schema('api').rpc('create_invite');
  assert.notEqual(refused.error, null);
});

test('member, follow, place and post factories seed rows in the real tables', async () => {
  const author = await factories.profileMember();
  profileMembers.push(author);
  const follower = await factories.profileMember();
  profileMembers.push(follower);

  const follow = await factories.follow({ follower_id: follower.id, followed_id: author.id });
  assert.equal(follow.follower_id, follower.id);
  assert.equal(follow.followed_id, author.id);

  const place = await factories.place({
    name: 'DB-02 fixture place',
    category_id: 'restaurant',
    geom: 'SRID=4326;POINT(3.47 6.44)',
    source: 'team',
    status: 'live',
  });
  createdPlaces.push(place.id);
  assert.equal(place.name, 'DB-02 fixture place');

  const post = await factories.post({
    client_id: randomUUID(),
    author_id: author.id,
    place_id: place.id,
    audience: 'public',
    publish_at: new Date().toISOString(),
  });
  assert.equal(post.author_id, author.id);
  assert.equal(post.status, 'scheduled');
  assert.equal(post.published_on, null, 'no date before the first publish');

  // Clean up now rather than in after(), so the seed test below finds no member it didn't make.
  for (const profileMember of profileMembers.splice(0)) await profileMember.dispose();
  for (const placeId of createdPlaces.splice(0)) runQuery(`DELETE FROM app.places WHERE id = '${placeId}'`);
});

// DB-09: the development seed loads into a fresh database through `pnpm db:seed`'s command, and a
// second run does nothing. Last, because it leaves its rows in this throwaway CI database.
test('the development seed loads, with posts in every status, and a second run changes nothing', async () => {
  const seedFile = path.join('supabase', 'seeds', 'dev.sql');
  const loadSeed = () =>
    execFileSync(supabaseCommand, [...supabasePrefix, 'db', 'query', '--local', '--file', seedFile], { encoding: 'utf8' });
  const counts = () =>
    runQuery(`
      SELECT
        (SELECT count(*) FROM app.members WHERE id::text LIKE '00000000-5eed-%')::int AS members,
        (SELECT jsonb_object_agg(status, n) FROM (
           SELECT status, count(*)::int AS n FROM app.posts WHERE id::text LIKE '00000000-5eed-%' GROUP BY status
         ) AS by_status) AS posts,
        (SELECT count(*) FROM app.feed_items WHERE post_id = '00000000-5eed-4000-8000-0000000000b1')::int AS b1_inboxes
    `)[0];

  // The earlier tests' signed-in login goes first: the seed refuses any login it didn't make.
  if (member) {
    await member.dispose();
    member = undefined;
  }

  // A database with a member the seed didn't make (like staging or production) is refused.
  const stranger = await factories.profileMember();
  try {
    assert.throws(loadSeed, /refusing to seed/);
  } finally {
    await stranger.dispose();
  }

  loadSeed();
  const first = counts();
  assert.equal(first.members, 7);
  assert.deepEqual(first.posts, { live: 11, hidden: 1, removed: 1, held: 1, deleted: 1, scheduled: 1 });
  assert.equal(first.b1_inboxes, 2, "Ada's public post reached her two followers through the publish step");

  loadSeed();
  assert.deepEqual(counts(), first);
});
});