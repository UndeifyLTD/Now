// Reproduces review pass 3's three High findings on the v3 schema (repro/schema-v3.sql, commit b77f5fd) and
// shows them fixed on the current schema. Run: node run.mjs ./repro/rv3-highs.mjs
// Each line reads REPRODUCED (the bug is there) or fixed. Expected: REPRODUCED on v3, fixed on current.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { PGlite } from '@electric-sql/pglite';
import { pg_trgm } from '@electric-sql/pglite/contrib/pg_trgm';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { postgis } from '@electric-sql/pglite-postgis';
import { q, asMember, asGuest } from '../lib.mjs';

const here = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));

async function run(label, schemaFile) {
  const db = await PGlite.create({ extensions: { pg_trgm, pgcrypto, postgis } });
  await db.exec(fs.readFileSync(schemaFile, 'utf8'));
  const has = async (fn) => (await db.query(`select count(*)::int c from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'private' and p.proname = ${q(fn)}`)).rows[0].c > 0;
  const hex = (b) => `'\\x${b.toString('hex')}'::bytea`;
  await db.exec(`insert into private.secrets (name, key_id, secret) values ('photo_link','k1',${hex(crypto.randomBytes(32))}), ('cursor','c1',${hex(crypto.randomBytes(32))});
    insert into app.risky_terms values ('scam');`);
  const id = {};
  for (const n of ['ada', 'bola', 'chidi', 'dayo']) {
    id[n] = crypto.randomUUID();
    await db.exec(`insert into app.members (id, username, created_at) values (${q(id[n])}, ${q(n)}, now() - interval '60 days');`);
  }
  for (const [a, b] of [['ada', 'bola'], ['bola', 'ada'], ['ada', 'chidi'], ['chidi', 'ada'], ['dayo', 'ada']]) await db.exec(`insert into app.follows values (${q(id[a])}, ${q(id[b])});`);
  const pl = crypto.randomUUID(), px = crypto.randomUUID();
  await db.exec(`insert into app.places (id, public_id, name, category, area, geom) values
    (${q(pl)}, 'y', 'Other Bar', 'drinks', 'Lekki Phase 1', ST_SetSRID(ST_MakePoint(3.48, 6.44), 4326)::geography),
    (${q(px)}, 'x', 'Quiet Lounge', 'drinks', 'Lekki Phase 1', ST_SetSRID(ST_MakePoint(3.47, 6.44), 4326)::geography);`);
  const mkPost = async (author, aud, o = {}) => {
    const p = crypto.randomUUID();
    await db.exec(`insert into app.posts (id, client_id, author_id, place_id, audience, list_id, verdict, price_bucket, status, publish_at, body, created_at)
      values (${q(p)}, gen_random_uuid(), ${q(id[author])}, ${q(o.place || pl)}, ${q(aud)}, ${q(o.list || null)}, ${q(o.verdict || 'worth_it')},
      ${o.price ?? 'null'}, 'scheduled', now() - interval '1 minute', ${q(o.body || null)}, now() - interval '61 minutes');
      insert into app.post_photos values (${q(p)}, gen_random_uuid(), 1);`);
    return p;
  };
  const sees = (who, p) => asMember(db, id[who], async () => (await db.query(`select 1 from app.posts where id = ${q(p)}`)).rows.length === 1);
  const out = [];

  // RV3-01: a post deleted while held comes back live after two clears.
  {
    const p = await mkPost('ada', 'friends', { body: 'total scam' });
    await db.exec(`update app.posts set status = 'deleted' where id = ${q(p)};`);
    await db.query(`select private.clear_hold(${q(p)})`); await db.query(`select private.clear_hold(${q(p)})`);
    out.push(`RV3-01 deleted post readable by a friend after two clears: ${(await sees('bola', p)) ? 'REPRODUCED' : 'fixed'}`);
  }
  // RV3-02: hide then keep a live list post; someone added to the list since then gains the old post.
  {
    const L = crypto.randomUUID();
    await db.exec(`insert into app.audience_lists values (${q(L)}, ${q(id.ada)}, 'Close'); insert into app.audience_list_members values (${q(L)}, ${q(id.bola)});`);
    const p = await mkPost('ada', 'list', { list: L });
    await db.query('select private.publish_due_posts()');
    await db.exec(`insert into app.audience_list_members values (${q(L)}, ${q(id.chidi)});`);
    if (await has('hide_post')) { await db.query(`select private.hide_post(${q(p)}, 'safety')`); await db.query(`select private.unhide_post(${q(p)})`); }
    else { await db.exec(`update app.posts set status = 'held', hold_reason = 'safety_hide' where id = ${q(p)};`); await db.query(`select private.clear_hold(${q(p)})`); }
    const dup = (await db.query(`select count(*)::int c from app.feed_items where post_id = ${q(p)} and member_id = ${q(id.dayo)}`)).rows[0].c;
    out.push(`RV3-02 hide + keep gives a later list member the old post: ${(await sees('chidi', p)) ? 'REPRODUCED' : 'fixed'}; duplicate inbox rows: ${dup > 1 ? 'REPRODUCED' : 'fixed'}`);
  }
  // RV3-03: a hidden Only-me post below the 3-person threshold changes what a guest's search shows.
  {
    await mkPost('ada', 'public', { place: px });
    await db.query('select private.publish_due_posts()'); await db.query('select private.refresh_place_stats()');
    const g = async (price) => JSON.stringify(await asGuest(db, async () => (await db.query(`select * from api.search_with_filters(array['Lekki Phase 1'], null, ${price}, null)`)).rows));
    const before = await g('null'), cheapBefore = await g('1::smallint');
    await mkPost('bola', 'only_me', { place: px, verdict: 'no', price: 1 });
    await db.query('select private.publish_due_posts()'); await db.query('select private.refresh_place_stats()');
    out.push(`RV3-03 guest search changes after a hidden Only-me post: ${(await g('null')) !== before || (await g('1::smallint')) !== cheapBefore ? 'REPRODUCED' : 'fixed'}`);
  }
  console.log(`${label}\n  ${out.join('\n  ')}`);
}

await run('schema v3 (b77f5fd):', path.join(here, 'schema-v3.sql'));
await run('current schema:', path.join(here, '..', 'schema.sql'));
