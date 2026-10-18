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
const fixtureTables = {
  follow: `db02_test_follow_${runId}`,
  place: `db02_test_place_${runId}`,
  post: `db02_test_post_${runId}`,
};
const createdFixtureTables = new Set();

let apiUrl;
let anonKey;
let serviceRoleKey;
let admin;
let guest;
let member;
let factories;
let identityProbeCreated = false;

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
    [...supabasePrefix, 'db', 'query', '--local', '--output-format', 'stream-json', sql],
    { encoding: 'utf8' },
  );

  const candidates = [];
  for (let index = 0; index < output.length; index += 1) {
    if (output[index] !== '{') continue;

    let depth = 0;
    let endIndex = -1;
    for (let cursor = index; cursor < output.length; cursor += 1) {
      const char = output[cursor];
      if (char === '{') depth += 1;
      if (char === '}') {
        depth -= 1;
        if (depth === 0) {
          endIndex = cursor;
          break;
        }
      }
    }

    if (endIndex < 0) continue;

    const candidate = output.slice(index, endIndex + 1);
    try {
      candidates.push(JSON.parse(candidate));
    } catch {
      // Ignore non-JSON fragments and continue scanning the stream for the real result object.
    }
    index = endIndex;
  }

  for (const parsed of candidates) {
    if (parsed?.type === 'result' && parsed?.data && typeof parsed.data === 'object') {
      return parsed.data.rows ?? [];
    }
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

  factories = createDomainFactories({
    createMember: createMemberFactory({ admin, apiUrl, anonKey, createClient }),
    runQuery,
    schema: 'private',
    tables: fixtureTables,
  });
  member = await factories.member();
});

after(async () => {
  if (!apiUrl) return;
  const failures = [];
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
  if (failures.length > 0) throw new AggregateError(failures, 'Failed to clean up local DB-02 fixtures.');
});

test('signed-in member sees their identity while a guest does not', async () => {
  await assertVisibilityPair({
    canSee: () => member.client.schema('api').rpc(identityFunction),
    cannotSee: () => guest.schema('api').rpc(identityFunction),
    expected: member.id,
  });
});

test('follow, place and post fixture factories seed isolated database rows', async () => {
  const fixtures = [
    ['follow', { id: randomUUID(), payload: { follower_id: member.id, followee_id: randomUUID() } }],
    ['place', { id: randomUUID(), payload: { name: 'DB-02 fixture place' } }],
    ['post', { id: randomUUID(), payload: { author_id: member.id, text: 'DB-02 fixture post' } }],
  ];

  for (const [kind, values] of fixtures) {
    const inserted = await factories[kind](values);
    assert.deepEqual(inserted, values);
  }
});
});