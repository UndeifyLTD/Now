// Regression check for review pass 2's blockers. On the v2 schema (commit 1bdaffd) RV2-01 reproduced:
// a block left list and snapshot rows behind, and after unblock + re-friend the old list post came back.
// On the current schema both lines should read 'fixed'.
import crypto from 'node:crypto';
import { openDb, q, asMember } from '../lib.mjs';
const db = await openDb();
const hex = (b) => `'\\x${b.toString('hex')}'::bytea`;
await db.exec(`insert into private.secrets (name, key_id, secret) values ('photo_link','k1',${hex(crypto.randomBytes(32))}),('cursor','c1',${hex(crypto.randomBytes(32))});`);
const id = {}; for (const n of ['ada','bola','chidi']) { id[n] = crypto.randomUUID(); await db.exec(`insert into app.members (id, username) values (${q(id[n])}, ${q(n)});`); }
const pl = crypto.randomUUID();
await db.exec(`insert into app.places (id, public_id, name, category, geom) values (${q(pl)}, 'x1', 'Spot', 'eat', ST_SetSRID(ST_MakePoint(3.47,6.44),4326)::geography);
  insert into app.follows values (${q(id.ada)}, ${q(id.bola)}), (${q(id.bola)}, ${q(id.ada)});`);
const L = crypto.randomUUID(), P = crypto.randomUUID();
await db.exec(`insert into app.audience_lists values (${q(L)}, ${q(id.ada)}, 'My people'); insert into app.audience_list_members values (${q(L)}, ${q(id.bola)});
  insert into app.posts (id, client_id, author_id, place_id, audience, list_id, verdict, status) values (${q(P)}, gen_random_uuid(), ${q(id.ada)}, ${q(pl)}, 'list', ${q(L)}, 'worth_it', 'scheduled');
  select private.publish_or_hold(${q(P)});`);
await db.query(`select private.block(${q(id.ada)}, ${q(id.bola)})`);
const left = (await db.query(`select (select count(*) from app.audience_list_members where member_id = ${q(id.bola)})::int lists, (select count(*) from app.post_audience where member_id = ${q(id.bola)})::int snaps`)).rows[0];
console.log('RV2-01 after block: list rows', left.lists, 'snapshot rows', left.snaps, left.lists + left.snaps > 0 ? '-> REPRODUCED' : '-> fixed');
await db.exec(`delete from app.block_pairs; insert into app.follows values (${q(id.ada)}, ${q(id.bola)}), (${q(id.bola)}, ${q(id.ada)});`);
const sees = await asMember(db, id.bola, async () => (await db.query(`select 1 from app.posts where id = ${q(P)}`)).rows.length);
console.log('RV2-01 after unblock + re-friend: bola sees the old list post?', sees === 1 ? 'YES -> REPRODUCED' : 'no -> fixed');
// RV2-02 (one bad post stopped the publish job) is covered by test-rules.mjs.
