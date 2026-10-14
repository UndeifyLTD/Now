// Reproduces review finding RV1-01 on the first prototype schema (v1): a public post at a PENDING
// (member-added, not yet approved) place was visible to guests. The current schema fixes it; see
// test-rules.mjs ("RV1-01 ..." checks).
import fs from 'node:fs';
import path from 'node:path';
import { PGlite } from '@electric-sql/pglite';
import { pg_trgm } from '@electric-sql/pglite/contrib/pg_trgm';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { postgis } from '@electric-sql/pglite-postgis';

const here = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));
const db = await PGlite.create({ extensions: { pg_trgm, pgcrypto, postgis } });
await db.exec(fs.readFileSync(path.join(here, 'schema-v1.sql'), 'utf8'));
await db.exec(`insert into app.members (id, username) values ('11111111-1111-4111-8111-111111111111', 'ada');
  insert into app.places (id, public_id, name, category, area, geom, status) values
   ('22222222-2222-4222-8222-222222222222', 'home', 'Ada home', 'eat', 'Lekki', ST_SetSRID(ST_MakePoint(3.48, 6.45), 4326)::geography, 'pending');
  insert into app.posts (client_id, author_id, place_id, audience, verdict, status)
   values (gen_random_uuid(), '11111111-1111-4111-8111-111111111111', '22222222-2222-4222-8222-222222222222', 'public', 'worth_it', 'live');
  set role anon;`);
const r = await db.query('select count(*)::int c from app.posts');
console.log(r.rows[0].c === 1 ? 'REPRODUCED on v1: a guest can see the public post at a PENDING place' : 'not reproduced');
