// Named scenarios: following-and-friends §9, plus the fixes from review passes 1 to 3, run through the
// API functions the app would call (not just raw tables).
import crypto from 'node:crypto';
import { openDb, q, asMember, asGuest } from './lib.mjs';

const db = await openDb();
const hex = (b) => `'\\x${b.toString('hex')}'::bytea`;
await db.exec(`insert into private.secrets (name, key_id, secret) values
  ('photo_link', 'k1', ${hex(crypto.randomBytes(32))}), ('cursor', 'c1', ${hex(crypto.randomBytes(32))});
  insert into app.risky_terms values ('scam'), ('poison'), ('fraud');`);

const ids = {};
const mk = async (name, priv = false) => {
  const id = crypto.randomUUID(); ids[name] = id;
  await db.exec(`insert into app.members (id, username, is_private, created_at) values (${q(id)}, ${q(name)}, ${priv}, now() - interval '60 days');`);
};
for (const n of ['ada', 'bola', 'chidi', 'dayo', 'emeka', 'funke', 'gbenga', 'hauwa', 'ifeanyi']) await mk(n);
await mk('priv', true);
const follow = (a, b) => db.exec(`insert into app.follows values (${q(ids[a])}, ${q(ids[b])});`);
const unfollow = (a, b) => db.exec(`delete from app.follows where follower_id = ${q(ids[a])} and followed_id = ${q(ids[b])};`);
for (const [a, b] of [['ada','bola'],['bola','ada'],['chidi','ada'],['ada','dayo'],['dayo','ada'],['ada','emeka'],['emeka','ada'],
                      ['funke','ada'],['ada','funke'],['gbenga','priv'],['hauwa','ada'],['ifeanyi','ada']]) await follow(a, b);

const placeIds = {};
const mkPlace = async (key, name, status = 'live', addedBy = null, lon = 3.47, lat = 6.44) => {
  const id = crypto.randomUUID(); placeIds[key] = id;
  await db.exec(`insert into app.places (id, public_id, name, category, area, geom, status, added_by) values
    (${q(id)}, ${q(key)}, ${q(name)}, 'drinks', 'Lekki Phase 1', ST_SetSRID(ST_MakePoint(${lon}, ${lat}), 4326)::geography, ${q(status)}, ${q(addedBy)});`);
};
await mkPlace('pl1', 'Rooftop Test');
await mkPlace('pl2', 'Quiet Cafe', 'live', null, 3.471, 6.441);
await mkPlace('pl3', 'Hidden Spot', 'live', null, 3.43, 6.45);
const list = crypto.randomUUID();
await db.exec(`insert into app.audience_lists values (${q(list)}, ${q(ids.ada)}, 'Side people');
  insert into app.audience_list_members values (${q(list)}, ${q(ids.bola)}), (${q(list)}, ${q(ids.dayo)});`);

// Posts go through the real publish job (Lagos date, random day rank, inbox fan-out). A normal post was
// written an hour before it publishes (the default delay), so it counts in totals at once (RV3-06);
// `fresh` makes a "Post now" post written seconds ago.
const schedule = async (author, audience, opts = {}) => {
  const id = crypto.randomUUID();
  await db.exec(`insert into app.posts (id, client_id, author_id, place_id, audience, list_id, verdict, price_bucket, status, publish_at, body, created_at)
    values (${q(id)}, gen_random_uuid(), ${q(ids[author])}, ${q(placeIds[opts.place || 'pl1'])}, ${q(audience)}, ${q(opts.list || null)},
    ${q(opts.verdict || 'worth_it')}, ${opts.price ?? 'null'}, 'scheduled', now() - interval '1 minute', ${q(opts.body || null)},
    now() - interval ${opts.fresh ? "'5 seconds'" : "'61 minutes'"});
    ${opts.noPhoto ? '' : `insert into app.post_photos values (${q(id)}, gen_random_uuid(), 1);`}`);
  for (const [m, src] of opts.snap || []) await db.exec(`insert into app.post_audience values (${q(id)}, ${q(ids[m])}, ${q(src)});`);
  return id;
};
const post = async (author, audience, opts = {}) => {
  const id = await schedule(author, audience, opts);
  await db.query('select private.publish_due_posts()');
  return id;
};
const stOf = async (id) => (await db.query(`select status, hold_reason, published_on::text d, audience, body, pending_body, pending_audience from app.posts where id = ${q(id)}`)).rows[0];
const sha = (t) => crypto.createHash('sha256').update(t, 'utf8').digest('hex');
const pPublic = await post('ada', 'public');
const pFriends = await post('ada', 'friends');
const pList = await post('ada', 'list', { list, snap: [['bola', list], ['dayo', list]] });
const pPicked = await post('ada', 'picked', { snap: [['emeka', null]] });
const pOnly = await post('ada', 'only_me');
const pPriv = await post('priv', 'public', { place: 'pl2' });

const visible = async (who, pid) => {
  const run = async () => (await db.query(`select 1 from app.posts where id = ${q(pid)}`)).rows.length === 1;
  return who ? asMember(db, ids[who], run) : asGuest(db, run);
};
const placePosts = async (who, pl = 'pl1') => {
  const run = async () => (await db.query(`select post_id from api.get_place_posts(${q(placeIds[pl])})`)).rows.map((r) => r.post_id);
  return who ? asMember(db, ids[who], run) : asGuest(db, run);
};
const feed = async (who, cursor = null, lim = 20) => asMember(db, ids[who], async () =>
  (await db.query(`select * from api.get_following_feed(${cursor ? q(cursor) : 'null'}, ${lim})`)).rows);
const preview = async (who, pl) => {
  const run = async () => (await db.query(`select best_post_id from api.get_place_preview(${q(placeIds[pl])})`)).rows[0]?.best_post_id ?? null;
  return who ? asMember(db, ids[who], run) : asGuest(db, run);
};
const errOf = async (fn) => { try { await fn(); return 'ok'; } catch (e) { return e.message; } };
const results = [];
const check = (name, cond) => results.push({ name, pass: !!cond });

// ---------- following-and-friends §9 ----------
check('9.1 follower (chidi) cannot read the Friends post directly', !(await visible('chidi', pFriends)));
check('9.1 ...nor on the place page', !(await placePosts('chidi')).includes(pFriends));
check('9.1 ...nor in the Following feed', !(await feed('chidi')).map((r) => r.post_id).includes(pFriends));
check('9.1 chidi does see ada\'s public post in the feed (positive control)', (await feed('chidi')).map((r) => r.post_id).includes(pPublic));
check('9.1 friend (bola) can read the Friends post', await visible('bola', pFriends));
check('9.2 list member (dayo) sees the list post', await visible('dayo', pList));
await db.exec(`delete from app.audience_list_members where list_id = ${q(list)} and member_id = ${q(ids.dayo)};`);
check('9.2 dayo removed from the list loses the old list post', !(await visible('dayo', pList)));
check('9.2 picked friend (emeka) sees the picked post', await visible('emeka', pPicked));
await unfollow('ada', 'emeka');
check('9.2 emeka, no longer a friend, loses the picked post', !(await visible('emeka', pPicked)));
await follow('ada', 'emeka');
check('9.2 re-friending does not bring the old picked post back (EC-04)', !(await visible('emeka', pPicked)));
const bolaSees = await asMember(db, ids.bola, async () => ({
  audienceRows: (await db.query(`select member_id from app.post_audience where post_id = ${q(pList)}`)).rows.map((r) => r.member_id),
  listRows: (await db.query(`select * from app.audience_list_members`)).rows.length,
  listNames: (await db.query(`select name from app.audience_lists`)).rows.length,
}));
check('9.3 a list member sees only their own audience row', bolaSees.audienceRows.length === 1 && bolaSees.audienceRows[0] === ids.bola);
check('9.3 a list member cannot read the list or its name', bolaSees.listRows === 0 && bolaSees.listNames === 0);
check('9.4 Only-me post hidden from a friend', !(await visible('bola', pOnly)));
check('9.4 Only-me post visible to its author', await visible('ada', pOnly));

await db.query('select private.refresh_place_stats()');
const tileOf = (lon, lat, z = 14) => [z, Math.floor(((lon + 180) / 360) * 2 ** z), Math.floor(((1 - Math.log(Math.tan(lat * Math.PI / 180) + 1 / Math.cos(lat * Math.PI / 180)) / Math.PI) / 2) * 2 ** z)];
const pins = async (who, lon = 3.4705, lat = 6.4405) => {
  const run = async () => (await db.query(`select * from api.get_pins_tile(${tileOf(lon, lat).join(',')})`)).rows;
  return who ? asMember(db, ids[who], run) : asGuest(db, run);
};
const guestPins = (await pins(null)).map((r) => r.public_id);
check('9.5 a place with only a private account\'s post is not a public pin', !guestPins.includes('pl2'));
check('9.5 a place with a public post is a public pin', guestPins.includes('pl1'));
check('9.5 guest place page excludes the private account\'s post', !(await placePosts(null, 'pl2')).includes(pPriv));
check('9.5 approved follower (gbenga) of the private account sees it', await visible('gbenga', pPriv));
check('9.5 non-follower (hauwa) does not see it', !(await visible('hauwa', pPriv)));
const search = await asMember(db, ids.hauwa, async () => (await db.query(`select public_id from api.search_with_filters(null, null, null, 'quiet cafe')`)).rows.map((r) => r.public_id));
check('9.5 search does not surface a place whose only post is private', !search.includes('pl2'));
const went = await asMember(db, ids.chidi, async () => (await db.query(`select author_id from api.people_you_follow_went(${q(placeIds.pl1)})`)).rows.map((r) => r.author_id));
check('9.6 chidi (follows ada) is told ada went: she has a public post there', went.includes(ids.ada));
await post('ada', 'friends', { place: 'pl3' });
const went3 = await asMember(db, ids.chidi, async () => (await db.query(`select author_id from api.people_you_follow_went(${q(placeIds.pl3)})`)).rows.length);
check('9.6 chidi is NOT told ada went where she posted for friends only', went3 === 0);
const pin = (await pins(null)).find((r) => r.public_id === 'pl1');
check('9.7 pin hides worth-it % and people count under 3 raters', pin && pin.worth_pct === null && pin.people === null);
for (const n of ['bola', 'dayo']) await post(n, 'public');
await db.query('select private.refresh_place_stats()');
const pin2 = (await pins(null)).find((r) => r.public_id === 'pl1');
check('9.7 pin shows totals once 3 people rated', pin2 && pin2.people === 3 && pin2.worth_pct !== null);
check('RV1-09 pins carry no photo, post or username field', pin2 && Object.keys(pin2).every((k) => !/photo|post|user|author/.test(k)));

await db.query(`select private.block(${q(ids.ada)}, ${q(ids.funke)})`);
check('9.8 blocked funke cannot see ada\'s public post', !(await visible('funke', pPublic)));
check('9.8 blocked funke gets nothing from ada on the place page', !(await placePosts('funke')).includes(pPublic));
check('9.8 block removed the follows both ways (so the friendship)', (await db.query(`select count(*)::int c from app.follows where (follower_id = ${q(ids.ada)} and followed_id = ${q(ids.funke)}) or (follower_id = ${q(ids.funke)} and followed_id = ${q(ids.ada)})`)).rows[0].c === 0);
const followAs = async (who, target) => asMember(db, ids[who], async () => (await db.query(`select api.follow(${q(target)}) r`)).rows[0].r);
check('9.8 blocked funke cannot follow ada again, and gets "not_found"', (await followAs('funke', ids.ada)) === 'not_found');
check('RV2-06 ...exactly what following an unknown member gives (the block is not revealed)', (await followAs('funke', crypto.randomUUID())) === 'not_found');
const funkeBlocks = await asMember(db, ids.funke, async () => (await db.query('select * from app.block_pairs')).rows.length);
check('9.8 the blocked member cannot see that a block exists', funkeBlocks === 0);

// ---------- RV1-01: posts at a pending (member-added) place ----------
await mkPlace('home', 'Ada spot', 'pending', ids.ada, 3.48, 6.45);
const pHome = await post('ada', 'public', { place: 'home' });
check('RV1-01 guest cannot see a public post at a pending place', !(await visible(null, pHome)));
check('RV1-01 a follower who is not a friend (chidi) cannot see it', !(await visible('chidi', pHome)));
check('RV1-01 a friend of the adder (bola) can see it', await visible('bola', pHome));
await db.query('select private.refresh_place_stats()');
check('RV1-01 the pending place is not a pin', !(await pins(null, 3.48, 6.45)).map((r) => r.public_id).includes('home'));
await db.exec(`update app.places set status = 'live' where id = ${q(placeIds.home)};`);
check('RV1-01 after staff approve the place, the guest sees the public post', await visible(null, pHome));

// ---------- RV1-09 / RV1-07: preview photo chosen per viewer, privacy applied at once ----------
await mkPlace('pv', 'Preview Bar', 'live', null, 3.44, 6.43);
const pPv = await post('ada', 'public', { place: 'pv' });
check('RV1-09 guest preview shows ada\'s public photo', (await preview(null, 'pv')) === pPv);
check('RV1-09 blocked funke\'s preview shows no ada photo', (await preview('funke', 'pv')) === null);
await db.exec(`update app.members set is_private = true where id = ${q(ids.ada)};`);
check('RV1-07 ada goes private: guest preview drops her photo at once (no refresh needed)', (await preview(null, 'pv')) === null);
check('RV1-07 ...while her approved follower (chidi) still sees it', (await preview('chidi', 'pv')) === pPv);
await db.exec(`update app.members set is_private = false where id = ${q(ids.ada)};`);

// ---------- RV1-19: the photo signer re-checks visibility; job functions are not callable ----------
const photoOf = async (pid) => (await db.query(`select photo_id from app.post_photos where post_id = ${q(pid)}`)).rows[0].photo_id;
const hFr = await photoOf(pFriends);
check('RV1-19 signer refuses a friends-only photo to a non-friend (chidi)', (await asMember(db, ids.chidi, () => errOf(() => db.query(`select private.photo_url(${q(pFriends)}, ${q(hFr)}, 's')`)))) === 'not visible');
check('RV1-19 signer refuses a photo that is not in the named post', (await asMember(db, ids.bola, () => errOf(() => db.query(`select private.photo_url(${q(pPublic)}, ${q(hFr)}, 's')`)))) === 'photo not in post');
check('RV1-19 signer signs for a friend (bola)', (await asMember(db, ids.bola, () => errOf(() => db.query(`select private.photo_url(${q(pFriends)}, ${q(hFr)}, 's')`)))) === 'ok');
check('RV1-19 members cannot run job functions (publish)', (await asMember(db, ids.bola, () => errOf(() => db.query('select private.publish_due_posts()')))).includes('permission denied'));
check('RV2-07 a member cannot ask whether two OTHER people are friends', (await asMember(db, ids.bola, () => errOf(() => db.query(`select private.is_friend(${q(ids.ada)}, ${q(ids.chidi)})`)))).includes('permission denied'));
check('RV2-07 a member cannot probe for a block', (await asMember(db, ids.bola, () => errOf(() => db.query(`select private.blocked_between(${q(ids.ada)}, ${q(ids.funke)})`)))).includes('permission denied'));
check('RV2-07 a member cannot probe list membership', (await asMember(db, ids.bola, () => errOf(() => db.query(`select private.in_audience(${q(pList)}, ${q(ids.dayo)})`)))).includes('permission denied'));
check('RV1-19 guests cannot run moderation functions (block)', (await asGuest(db, () => errOf(() => db.query(`select private.block(${q(ids.ada)}, ${q(ids.bola)})`)))).includes('permission denied'));

// ---------- RV1-04: opaque cursors, no clock in the order ----------
for (let i = 0; i < 7; i++) await post('ada', 'public');
const p1 = await feed('hauwa', null, 3);
const c1 = p1[p1.length - 1].next_cursor;
const p2 = await feed('hauwa', c1, 3);
const p3 = await feed('hauwa', p2[p2.length - 1].next_cursor, 3);
const seen = [...p1, ...p2, ...p3].map((r) => r.post_id);
check('RV1-04 three cursor pages are disjoint and full', new Set(seen).size === seen.length && seen.length === 9);
check('RV1-04 responses carry a date and an opaque cursor, nothing time-like', Object.keys(p1[0]).sort().join(',') === 'author_id,next_cursor,place_id,post_id,published_on,verdict');
const today = new Date().toISOString().slice(0, 10);
check('RV1-04 the cursor does not contain the date in clear', !Buffer.from(c1.replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString('latin1').includes(today));
const again = await feed('hauwa', null, 3);
check('RV1-04 the same position gives a different cursor each time (random pad)', again[again.length - 1].next_cursor !== c1);
const flipped = c1.slice(0, 20) + (c1[20] === 'A' ? 'B' : 'A') + c1.slice(21);
check('RV2-16 a cursor changed by one character is rejected (integrity check)', (await asMember(db, ids.hauwa, () => errOf(() => db.query(`select * from api.get_following_feed(${q(flipped)}, 3)`)))) !== 'ok');
check('RV1-04 a forged cursor is rejected', (await asMember(db, ids.hauwa, () => errOf(() => db.query(`select * from api.get_following_feed('AAAAAAAAAAAAAAAAAAAAAA', 3)`)))) !== 'ok');

// ---------- inbox maintenance ----------
await unfollow('hauwa', 'ada');
check('inbox: after unfollowing, ada\'s posts leave hauwa\'s feed', (await feed('hauwa')).length === 0);
await follow('hauwa', 'ada');
check('inbox: following again backfills ada\'s recent posts', (await feed('hauwa')).length > 0);
await db.exec(`update app.posts set audience = 'only_me' where id = ${q(pPublic)};`);
check('inbox: a post narrowed to Only me leaves the feed although its inbox row remains', !(await feed('hauwa')).map((r) => r.post_id).includes(pPublic));

// ---------- RV1-10: risky words on create and on edit ----------
const pRisk = await post('ada', 'public', { body: 'they are a total scam' });
check('RV1-10 a new post with a risky word is held, not live', (await db.query(`select status from app.posts where id = ${q(pRisk)}`)).rows[0].status === 'held');
check('RV1-10 ...and friends cannot see it', !(await visible('bola', pRisk)));
const pClean = await post('ada', 'public', { body: 'mid for the price' });
await db.exec(`update app.posts set body = 'Chief X tried to poison me' where id = ${q(pClean)};`);
const after = (await db.query(`select body, pending_body, status from app.posts where id = ${q(pClean)}`)).rows[0];
check('RV1-10 an edit to a live post with a risky word keeps the old text live', after.body === 'mid for the price' && after.status === 'live');
check('RV1-10 ...and parks the edit for review', after.pending_body === 'Chief X tried to poison me' && (await db.query(`select count(*)::int c from app.moderation_items where post_id = ${q(pClean)}`)).rows[0].c === 1);

// ---------- RV2-09: a moderator can release a held edit ----------
await db.query(`select private.approve_edit(${q(pClean)}, ${q(sha('Chief X tried to poison me'))})`);
const approved = (await db.query(`select body, pending_body from app.posts where id = ${q(pClean)}`)).rows[0];
check('RV2-09 an approved edit goes live and the pending copy is cleared', approved.body === 'Chief X tried to poison me' && approved.pending_body === null);

// ---------- RV2-08: one publish path ----------
check('RV2-08 a bare status change to live is refused', (await errOf(() => db.query(`update app.posts set status = 'live' where id = ${q(pRisk)}`))).includes('publish step'));
const cleared = (await db.query(`select private.clear_hold(${q(pRisk)}) r`)).rows[0].r;
const riskInbox = (await db.query(`select count(*)::int c from app.feed_items where post_id = ${q(pRisk)}`)).rows[0].c;
check('RV2-08 clearing a hold goes through the publish step (live, with inbox rows)', cleared === 'live' && riskInbox > 0);

// ---------- RV2-01: block, unblock, friends again ----------
await mk('jide'); await mk('kemi');
await follow('jide', 'kemi'); await follow('kemi', 'jide');
const listK = crypto.randomUUID();
await db.exec(`insert into app.audience_lists values (${q(listK)}, ${q(ids.jide)}, 'Close');
  insert into app.audience_list_members values (${q(listK)}, ${q(ids.kemi)});`);
const pJ = await post('jide', 'list', { list: listK });
check('RV2-01 setup: kemi sees the list post (snapshot taken at publish)', await visible('kemi', pJ));
await db.query(`select private.block(${q(ids.jide)}, ${q(ids.kemi)})`);
const leftover = (await db.query(`select (select count(*) from app.audience_list_members where member_id = ${q(ids.kemi)})::int l, (select count(*) from app.post_audience where member_id = ${q(ids.kemi)})::int s`)).rows[0];
check('RV2-01 a block leaves no list row and no snapshot row behind', leftover.l === 0 && leftover.s === 0);
await db.query(`select private.unblock(${q(ids.jide)}, ${q(ids.kemi)})`);
await follow('jide', 'kemi'); await follow('kemi', 'jide');
check('RV2-01 after unblock and becoming friends again, the old list post stays hidden', !(await visible('kemi', pJ)));
check('RV2-01 ...and kemi is not on the list any more', (await db.query(`select count(*)::int c from app.audience_list_members where list_id = ${q(listK)}`)).rows[0].c === 0);

// ---------- RV2-02: one bad post can't stop publishing ----------
const listGone = crypto.randomUUID();
await db.exec(`insert into app.audience_lists values (${q(listGone)}, ${q(ids.ada)}, 'Temp');`);
const pBad = crypto.randomUUID(), pGood = crypto.randomUUID();
await db.exec(`insert into app.posts (id, client_id, author_id, place_id, audience, list_id, verdict, status, publish_at) values
  (${q(pBad)}, gen_random_uuid(), ${q(ids.ada)}, ${q(placeIds.pl1)}, 'list', ${q(listGone)}, 'worth_it', 'scheduled', now() - interval '2 minutes'),
  (${q(pGood)}, gen_random_uuid(), ${q(ids.bola)}, ${q(placeIds.pl1)}, 'public', null, 'worth_it', 'scheduled', now() - interval '1 minute');
  delete from app.audience_lists where id = ${q(listGone)};`);
await db.query('select private.publish_due_posts()');
const st = Object.fromEntries((await db.query(`select id, status, hold_reason from app.posts where id in (${q(pBad)}, ${q(pGood)})`)).rows.map((r) => [r.id, r]));
check('RV2-02 a list post whose list was deleted during the wait is held with a reason', st[pBad].status === 'held' && /list_deleted/.test(st[pBad].hold_reason));
check('RV2-02 ...and the other due post still publishes', st[pGood].status === 'live');
// A stale list member (only possible through a bug or a bulk job) is skipped, not fatal.
await mk('lola');
await follow('ada', 'lola'); await follow('lola', 'ada');
const listS = crypto.randomUUID();
await db.exec(`insert into app.audience_lists values (${q(listS)}, ${q(ids.ada)}, 'Stale');
  insert into app.audience_list_members values (${q(listS)}, ${q(ids.lola)});
  select set_config('now.bulk', 'on', false);
  delete from app.follows where follower_id = ${q(ids.lola)} and followed_id = ${q(ids.ada)};
  select set_config('now.bulk', '', false);`);
check('RV2-02 setup: a bulk session left a stale list member (not a friend any more)', (await db.query(`select count(*)::int c from app.audience_list_members where list_id = ${q(listS)}`)).rows[0].c === 1);
const pStale = await post('ada', 'list', { list: listS });
check('RV2-02 a list post with a stale (non-friend) member still publishes', (await db.query(`select status from app.posts where id = ${q(pStale)}`)).rows[0].status === 'live');
check('RV2-02 ...and the non-friend is left out of the snapshot', !(await visible('lola', pStale)));

// ---------- RV2-05: closed places keep their posts ----------
await mkPlace('cl', 'Closing Soon', 'live', null, 3.45, 6.43);
const pCl = await post('ada', 'public', { place: 'cl' });
await db.query('select private.refresh_place_stats()');
await db.exec(`update app.places set status = 'closed' where id = ${q(placeIds.cl)};`);
check('RV2-05 a guest still sees a public post after its place closes', await visible(null, pCl));
check('RV2-05 ...but the closed place is no longer a pin', !(await pins(null, 3.45, 6.43)).map((r) => r.public_id).includes('cl'));

// ---------- RV2-18: pins drop at once when the only public poster goes private ----------
await mkPlace('pp', 'Private Later', 'live', null, 3.455, 6.435);
await mk('nneka');
await post('nneka', 'public', { place: 'pp' });
await db.query('select private.refresh_place_stats()');
check('RV2-18 setup: the place is a pin', (await pins(null, 3.455, 6.435)).map((r) => r.public_id).includes('pp'));
await db.exec(`update app.members set is_private = true where id = ${q(ids.nneka)};`);
check('RV2-18 the pin disappears at once when its only public poster goes private (no refresh)', !(await pins(null, 3.455, 6.435)).map((r) => r.public_id).includes('pp'));
check('RV3-03 ...and so does the guest search result (no refresh)', !(await asGuest(db, async () => (await db.query(`select public_id from api.search_with_filters(null, null, null, 'private later')`)).rows.map((r) => r.public_id))).includes('pp'));

// ---------- RV2-13: the bulk flag is ignored in a member's session ----------
await mk('olu'); await mk('pelu');
await follow('olu', 'pelu'); await follow('pelu', 'olu');
const listB = crypto.randomUUID();
await db.exec(`insert into app.audience_lists values (${q(listB)}, ${q(ids.olu)}, 'B'); insert into app.audience_list_members values (${q(listB)}, ${q(ids.pelu)});`);
await asMember(db, ids.olu, async () => {
  await db.query(`select set_config('now.bulk', 'on', false)`);
  await db.query(`delete from app.follows where follower_id = ${q(ids.olu)} and followed_id = ${q(ids.pelu)}`);
  await db.query(`select set_config('now.bulk', '', false)`);
});
check('RV2-13 a member who sets the bulk flag still triggers the clean-up', (await db.query(`select count(*)::int c from app.audience_list_members where list_id = ${q(listB)}`)).rows[0].c === 0);

// ---------- RV3-01: deleted or removed posts never come back ----------
const modCount = async (pid, kind) => (await db.query(`select count(*)::int c from app.moderation_items where post_id = ${q(pid)} and kind = ${q(kind)}`)).rows[0].c;
const pDel = await post('ada', 'friends', { body: 'total scam here' });
check('RV3-01 setup: a new post with a risky word is held', (await stOf(pDel)).status === 'held');
await db.exec(`update app.posts set status = 'deleted' where id = ${q(pDel)};`);   // the author deletes it while it waits
const clr = [];
for (const fn of ['clear_hold', 'clear_hold', 'publish_or_hold']) clr.push((await db.query(`select private.${fn}(${q(pDel)}) r`)).rows[0].r);
check('RV3-01 clearing a deleted post is refused (twice) and the job skips it', clr[0].startsWith('not held') && clr[1].startsWith('not held') && clr[2].startsWith('skipped') && (await stOf(pDel)).status === 'deleted');
check('RV3-01 ...no "publish failed" item is created for it', (await modCount(pDel, 'publish_failed')) === 0);
check('RV3-01 ...and friend bola cannot read the deleted post', !(await visible('bola', pDel)));
const pRem = await post('ada', 'public');
await db.exec(`update app.posts set status = 'removed' where id = ${q(pRem)};`);  // staff removed it
for (const fn of ['clear_hold', 'clear_hold', 'publish_or_hold']) await db.query(`select private.${fn}(${q(pRem)})`);
check('RV3-01 a staff-removed post stays removed after clears and publish attempts', (await stOf(pRem)).status === 'removed');
await db.exec(`update app.posts set body = 'what a scam' where id = ${q(pRem)};`);
check('RV3-01 a risky edit to a removed post does not make it "held" (and so clearable)', (await stOf(pRem)).status === 'removed');
check('RV3-01 a live post is never turned into "held" by a failed publish', (await db.query(`select private.publish_or_hold(${q(pPublic)}) r`)).rows[0].r.startsWith('skipped') && (await stOf(pPublic)).status === 'live');

// ---------- RV3-02: hiding and keeping a live post never re-publishes it ----------
await mk('chuka');
await follow('ada', 'chuka'); await follow('chuka', 'ada');
const L2 = crypto.randomUUID();
await db.exec(`insert into app.audience_lists values (${q(L2)}, ${q(ids.ada)}, 'Close 2'); insert into app.audience_list_members values (${q(L2)}, ${q(ids.bola)});`);
const pL2 = await post('ada', 'list', { list: L2 });
await db.exec(`select set_config('now.bulk', 'on', false);
  update app.posts set published_on = published_on - 10 where id = ${q(pL2)};
  update app.feed_items set published_on = published_on - 10 where post_id = ${q(pL2)};
  select set_config('now.bulk', '', false);`);
const dayBefore = (await stOf(pL2)).d;
await db.exec(`insert into app.audience_list_members values (${q(L2)}, ${q(ids.chuka)});`);
check('RV3-02 setup: chuka, added to the list after publish, does not see the old list post', !(await visible('chuka', pL2)));
check('RV3-02 hiding a live post', (await db.query(`select private.hide_post(${q(pL2)}, 'safety') r`)).rows[0].r === 'hidden' && !(await visible('bola', pL2)) && (await visible('ada', pL2)));
check('RV3-02 a hidden post can\'t be "cleared" or re-published', (await db.query(`select private.clear_hold(${q(pL2)}) a, private.publish_or_hold(${q(pL2)}) b`)).rows.every((r) => r.a.startsWith('not held') && r.b.startsWith('skipped')));
check('RV3-02 keeping it returns it to live', (await db.query(`select private.unhide_post(${q(pL2)}) r`)).rows[0].r === 'live' && (await visible('bola', pL2)));
check('RV3-02 ...chuka still does not get the old post', !(await visible('chuka', pL2)));
check('RV3-02 ...its date did not move', (await stOf(pL2)).d === dayBefore);
check('RV3-02 ...and no follower got a second inbox row', (await db.query(`select count(*)::int c from app.feed_items where post_id = ${q(pL2)} and member_id = ${q(ids.dayo)}`)).rows[0].c === 1);
check('RV3-02 a bare status change from hidden to live is refused', (await errOf(async () => { await db.query(`select private.hide_post(${q(pL2)}, 'x')`); await db.query(`update app.posts set status = 'live' where id = ${q(pL2)}`); })).includes('publish step'));
await db.query(`select private.unhide_post(${q(pL2)})`);

// ---------- RV3-03: search and pins reveal nothing below the threshold ----------
const guestSearch = async (maxPrice = 'null') => asGuest(db, async () => (await db.query(`select * from api.search_with_filters(array['Lekki Phase 1'], null, ${maxPrice}, null, 50)`)).rows);
await mkPlace('sx', 'Search Lounge', 'live', null, 3.462, 6.437);
await post('ada', 'public', { place: 'sx' });
await db.query('select private.refresh_place_stats()');
const g0 = await guestSearch();
check('RV3-03 search returns no score or rank', g0.length > 0 && Object.keys(g0[0]).sort().join(',') === 'area,category,name,public_id');
await post('bola', 'only_me', { place: 'sx', verdict: 'no', price: 1 });
await db.query('select private.refresh_place_stats()');
check('RV3-03 a hidden Only-me post below the threshold does not change guest search results or their order', (await guestSearch()).map((r) => r.public_id).join() === g0.map((r) => r.public_id).join());
check('RV3-03 ...nor make the place match a price filter', !(await guestSearch('1::smallint')).map((r) => r.public_id).includes('sx'));
await mkPlace('pz', 'Price Spot', 'live', null, 3.466, 6.436);
await post('ada', 'public', { place: 'pz' }); await post('bola', 'public', { place: 'pz' }); await post('dayo', 'friends', { place: 'pz', price: 4 });
await db.query('select private.refresh_place_stats()');
const pzPin = (await pins(null, 3.466, 6.436)).find((r) => r.public_id === 'pz');
check('RV3-03 a pin shows no price until 3 people gave one (3 raters, 1 price)', pzPin && pzPin.people === 3 && pzPin.price === null);
check('RV3-03 members can\'t read the raw totals table', (await asGuest(db, async () => (await db.query('select * from app.place_stats')).rows.length)) === 0
  && (await asMember(db, ids.hauwa, async () => (await db.query('select * from app.place_stats')).rows.length)) === 0);
await mkPlace('np', 'No Photo Bar', 'live', null, 3.467, 6.4365);
await post('ada', 'public', { place: 'np', noPhoto: true });
await db.query('select private.refresh_place_stats()');
check('FR-MAP-03 a place whose only public post has no photo is not a pin', !(await pins(null, 3.467, 6.4365)).map((r) => r.public_id).includes('np'));
check('RV3-20 a tile outside the allowed zoom levels returns nothing, without an error', (await asGuest(db, async () => (await db.query('select * from api.get_pins_tile(5, 15, 15)')).rows.length)) === 0);

// ---------- RV3-06: a post counts in totals only once it is an hour old ----------
await mkPlace('tz', 'Tiny Spot', 'live', null, 3.468, 6.434);
await post('ada', 'public', { place: 'tz' }); await post('bola', 'public', { place: 'tz' });
await db.query('select private.refresh_place_stats()');
const tzCount = async () => (await db.query(`select people_count from app.place_stats where place_id = ${q(placeIds.tz)}`)).rows[0].people_count;
const tzBefore = await tzCount();
const pNow = await post('dayo', 'friends', { place: 'tz', fresh: true });   // "Post now", seconds old
await db.query('select private.refresh_place_stats()');
const tzRightAfter = await tzCount();
await db.exec(`update app.posts set created_at = now() - interval '61 minutes' where id = ${q(pNow)};`);   // an hour later
await db.query('select private.refresh_place_stats()');
check('RV3-06 a "Post now" post does not move the count until it is an hour old', tzBefore === 2 && tzRightAfter === 2 && (await tzCount()) === 3);

// ---------- RV3-05: releasing a held edit is tied to the text reviewed ----------
const pE = await post('ada', 'public', { body: 'nice view' });
await db.exec(`update app.posts set body = 'the manager is a scam' where id = ${q(pE)};`);
await db.exec(`update app.posts set body = 'great jollof, slow service' where id = ${q(pE)};`);
const e0 = await stOf(pE);
check('RV3-05 a later clean edit replaces the edit waiting for review', e0.body === 'great jollof, slow service' && e0.pending_body === null);
const eStale = (await db.query(`select private.approve_edit(${q(pE)}, ${q(sha('the manager is a scam'))}) r`)).rows[0].r;
check('RV3-05 approving the old queued edit changes nothing', eStale.startsWith('stale') && (await stOf(pE)).body === 'great jollof, slow service');
await db.exec(`update app.posts set body = 'scam one' where id = ${q(pE)};`);
await db.exec(`update app.posts set body = 'scam two, call this number' where id = ${q(pE)};`);
const eSwap = (await db.query(`select private.approve_edit(${q(pE)}, ${q(sha('scam one'))}) r`)).rows[0].r;
check('RV3-05 an approval for text the author has since changed is refused', eSwap.startsWith('stale') && (await stOf(pE)).body === 'great jollof, slow service');
const eOk = (await db.query(`select private.approve_edit(${q(pE)}, ${q(sha('scam two, call this number'))}) r`)).rows[0].r;
check('RV3-05 ...and the text actually reviewed can be approved', eOk === 'approved' && (await stOf(pE)).body === 'scam two, call this number');

// ---------- RV3-16: the risky-word check survives punctuation, line breaks and look-alikes ----------
const riskyHeld = [];
for (const body of ['they are a scam,really', 'pure scam\nno lie', 'they poison.people', 'ＳＣＡＭ alert', 'total scàm']) riskyHeld.push((await stOf(await post('ada', 'public', { body }))).status);
check('RV3-16 punctuation, a line break, full-width letters and accents don\'t hide a risky word', riskyHeld.every((s) => s === 'held'));
check('RV3-16 ...while a word that merely contains one ("scampi") is not held', (await stOf(await post('ada', 'public', { body: 'the scampi was great' }))).status === 'live');

// ---------- RV3-17: a post whose author was banned during the wait does not publish ----------
await mk('zed');
await follow('ada', 'zed');
const pZed = await schedule('zed', 'public');
await db.exec(`update app.members set status = 'banned' where id = ${q(ids.zed)};`);
await db.query('select private.publish_due_posts()');
const zedSt = await stOf(pZed);
check('RV3-17 a banned author\'s waiting post is held, not published, and fans out to nobody', zedSt.status === 'held' && /author_inactive/.test(zedSt.hold_reason)
  && (await db.query(`select count(*)::int c from app.feed_items where post_id = ${q(pZed)}`)).rows[0].c === 0);

// ---------- RV3-13: changing the audience of a live post ----------
for (const n of ['xaa', 'xbb', 'xcc', 'xdd', 'xee']) await mk(n);
for (const m of ['xbb', 'xcc', 'xdd']) { await follow('xaa', m); await follow(m, 'xaa'); }
await follow('xee', 'xaa');
const LA = crypto.randomUUID(), LB = crypto.randomUUID();
await db.exec(`insert into app.audience_lists values (${q(LA)}, ${q(ids.xaa)}, 'A'), (${q(LB)}, ${q(ids.xaa)}, 'B');
  insert into app.audience_list_members values (${q(LA)}, ${q(ids.xbb)}), (${q(LA)}, ${q(ids.xcc)}), (${q(LB)}, ${q(ids.xcc)}), (${q(LB)}, ${q(ids.xdd)});`);
const change = async (pid, aud, list = null, picks = [], now = false) => (await db.query(
  `select private.change_audience(${q(pid)}, ${q(aud)}, ${q(list)}, ${picks.length ? `array[${picks.map((m) => q(ids[m])).join(',')}]::uuid[]` : `'{}'::uuid[]`}, ${now}) r`)).rows[0].r;
const applyNow = (pid) => db.query(`select private.apply_audience_change(${q(pid)})`);
const who = async (pid) => { const out = []; for (const m of [null, 'xbb', 'xcc', 'xdd', 'xee']) if (await visible(m, pid)) out.push(m ?? 'guest'); return out.join(','); };
const pA = await post('xaa', 'public');
check('RV3-13 setup: a public post is seen by everyone', (await who(pA)) === 'guest,xbb,xcc,xdd,xee');
check('RV3-13 public -> friends narrows at once', (await change(pA, 'friends')) === 'narrowed' && (await who(pA)) === 'xbb,xcc,xdd');
check('RV3-13 friends -> public waits for the delay', (await change(pA, 'public')) === 'widening_scheduled' && (await who(pA)) === 'xbb,xcc,xdd');
check('RV3-13 ...the job does nothing before it is due', (await db.query('select private.apply_due_audience_changes() n')).rows[0].n === 0);
await db.exec(`update app.posts set pending_at = now() - interval '1 second' where id = ${q(pA)};`);
check('RV3-13 ...and widens it when due', (await db.query('select private.apply_due_audience_changes() n')).rows[0].n === 1 && (await who(pA)) === 'guest,xbb,xcc,xdd,xee');
check('RV3-13 public -> list A narrows at once to the friends on it', (await change(pA, 'list', LA)) === 'narrowed' && (await who(pA)) === 'xbb,xcc');
check('RV3-13 list A -> list B: xbb loses it at once, xdd gains it only later, xcc keeps it', (await change(pA, 'list', LB)) === 'widening_scheduled' && (await who(pA)) === 'xcc');
await applyNow(pA);
check('RV3-13 ...after the delay xdd has it and xbb still does not', (await who(pA)) === 'xcc,xdd');
check('RV3-13 list -> picks with "Post now": a non-friend pick is ignored', (await change(pA, 'picked', null, ['xbb', 'xee'], true)) === 'widened' && (await who(pA)) === 'xbb');
check('RV3-13 -> only me hides it from everyone at once', (await change(pA, 'only_me')) === 'narrowed' && (await who(pA)) === '');
check('RV3-13 only me -> friends waits', (await change(pA, 'friends')) === 'widening_scheduled' && (await who(pA)) === '');
await db.exec(`update app.posts set status = 'deleted' where id = ${q(pA)};`);
await applyNow(pA);
const pAst = await stOf(pA);
check('RV3-13 a widening waiting on a post deleted meanwhile is dropped', pAst.status === 'deleted' && pAst.audience === 'only_me' && pAst.pending_audience === null);
const pB = await post('xaa', 'only_me');
check('RV3-13 only me -> picks waits', (await change(pB, 'picked', null, ['xbb'])) === 'widening_scheduled' && (await who(pB)) === '');
await unfollow('xbb', 'xaa'); await follow('xbb', 'xaa');
await applyNow(pB);
check('RV3-13 a pick who stops being a friend before the change applies is not added, even after re-friending (EC-04)', (await who(pB)) === '');
const LC = crypto.randomUUID();
await db.exec(`insert into app.audience_lists values (${q(LC)}, ${q(ids.xaa)}, 'C'); insert into app.audience_list_members values (${q(LC)}, ${q(ids.xdd)});`);
const pC = await post('xaa', 'only_me');
await change(pC, 'list', LC);
await db.exec(`delete from app.audience_lists where id = ${q(LC)};`);
await applyNow(pC);
check('RV3-13 a widening to a list deleted meanwhile adds nobody', (await who(pC)) === '');

// ---------- FR-SOC-03, RV3-19, EC-46: follow requests ----------
await mk('pria', true); await mk('req1'); await mk('req2'); await mk('req3');
const pPria = await post('pria', 'public');
const respondAs = async (who, requester, ok) => asMember(db, ids[who], async () => (await db.query(`select api.respond_request(${q(ids[requester])}, ${ok}) r`)).rows[0].r);
check('FR-SOC-03 following a private account sends a request', (await followAs('req1', ids.pria)) === 'requested' && !(await visible('req1', pPria)));
check('FR-SOC-03 ...approving it lets the requester see the posts', (await respondAs('pria', 'req1', true)) === 'approved' && (await visible('req1', pPria)));
await followAs('req2', ids.pria);
await db.query(`select private.block(${q(ids.pria)}, ${q(ids.req2)})`);
check('RV3-19 a block deletes the waiting request', (await db.query(`select count(*)::int c from app.follow_requests where requester_id = ${q(ids.req2)}`)).rows[0].c === 0);
check('RV3-19 ...and answering it afterwards gives "not_found"', (await respondAs('pria', 'req2', true)) === 'not_found');
await followAs('req3', ids.pria);
await db.exec(`insert into app.follow_requests (requester_id, target_id) values (${q(ids.req2)}, ${q(ids.pria)});`);   // a stale row, as a bug might leave
await db.exec(`update app.members set is_private = false where id = ${q(ids.pria)};`);
const priaFollowers = (await db.query(`select follower_id from app.follows where followed_id = ${q(ids.pria)}`)).rows.map((r) => r.follower_id);
check('EC-46 going public approves waiting requests', priaFollowers.includes(ids.req3));
check('RV3-19 ...but never one from a blocked member', !priaFollowers.includes(ids.req2));

// ---------- section 4.3: profiles and follower lists ----------
const profile = async (who, uname) => { const run = async () => (await db.query(`select * from api.get_profile(${q(uname)})`)).rows.length; return who ? asMember(db, ids[who], run) : asGuest(db, run); };
check('4.3 a blocked member asking for the blocker\'s profile gets what an unknown username gives', (await profile('funke', 'ada')) === 0 && (await profile('funke', 'nobody_here')) === 0 && (await profile('hauwa', 'ada')) === 1);
const followersOf = async (who, uname) => { const run = async () => (await db.query(`select username from api.get_followers(${q(uname)})`)).rows.map((r) => r.username); return who ? asMember(db, ids[who], run) : asGuest(db, run); };
check('FR-SOC-11 a private account\'s followers are hidden from a member who is not approved', (await followersOf('hauwa', 'priv')).length === 0);
check('FR-SOC-11 ...and shown to an approved follower and the owner', (await followersOf('gbenga', 'priv')).includes('gbenga') && (await followersOf('priv', 'priv')).includes('gbenga'));
check('FR-SOC-11 a public account\'s followers are shown to members, not to guests or blocked members', (await followersOf('hauwa', 'ada')).length > 0 && (await followersOf(null, 'ada')).length === 0 && (await followersOf('funke', 'ada')).length === 0);

// ---------- RV3-14: no oracle in the RLS wrapper; every function has an empty search path ----------
const askRls = async (who) => asMember(db, ids[who], async () => (await db.query(
  `select private.rls_can_view(gen_random_uuid(), ${q(ids.ada)}, 'public', 'live', ${q(placeIds.pl1)}) v`)).rows[0].v);
check('RV3-14 made-up values give the same answer to a blocked and an unrelated member (no block oracle)', (await askRls('funke')) === false && (await askRls('hauwa')) === false);
const loose = (await db.query(`select n.nspname || '.' || p.proname f from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('api', 'private') and not ('search_path=""' = any(coalesce(p.proconfig, '{}'))) order by 1`)).rows.map((r) => r.f);
check(`RV3-14 every api and private function sets an empty search path${loose.length ? ' (not: ' + loose.join(', ') + ')' : ''}`, loose.length === 0);

// ---------- RV3-15: retired keys refused; cursors survive a key rotation ----------
const RK = crypto.randomBytes(32);
await db.exec(`insert into private.secrets (name, key_id, secret) values ('upload_receipt', 'r1', ${hex(RK)});`);
const b64u = (b) => Buffer.from(b).toString('base64').replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_');
const photoR = crypto.randomUUID();
const payloadR = `${photoR}|${ids.ada}|1080|1350|${Math.floor(Date.now() / 1000) + 3600}|r1`;
const receipt = `${b64u(payloadR)}.${b64u(crypto.createHmac('sha256', RK).update(payloadR).digest())}`;
check('RV3-15 setup: a receipt signed with an active key verifies', (await errOf(() => db.query(`select private.verify_receipt(${q(receipt)}, ${q(ids.ada)}::uuid)`))) === 'ok');
await db.exec(`update private.secrets set active = false where name = 'upload_receipt' and key_id = 'r1';`);
check('RV3-15 ...and is refused once its key is retired', (await errOf(() => db.query(`select private.verify_receipt(${q(receipt)}, ${q(ids.ada)}::uuid)`))) === 'unknown key');
const fp1 = await feed('hauwa', null, 2);
const oldCursor = fp1[fp1.length - 1].next_cursor;
await db.exec(`insert into private.secrets (name, key_id, secret) values ('cursor', 'c2', ${hex(crypto.randomBytes(32))});`);
check('RV3-15 a cursor issued before a key rotation still works while the old key is active', (await asMember(db, ids.hauwa, () => errOf(() => db.query(`select * from api.get_following_feed(${q(oldCursor)}, 2)`)))) === 'ok');
await db.exec(`update private.secrets set active = false where name = 'cursor' and key_id = 'c1';`);
check('RV3-15 ...and is refused once the old key is retired', (await asMember(db, ids.hauwa, () => errOf(() => db.query(`select * from api.get_following_feed(${q(oldCursor)}, 2)`)))) === 'bad cursor');

const types = await asMember(db, ids.bola, async () => (await db.query('select published_on from api.get_following_feed() limit 1')).fields.map((f) => f.dataTypeID));
check('dates only: the feed returns a DATE (type 1082), not a timestamp', types[0] === 1082);

const failed = results.filter((r) => !r.pass);
console.log(results.map((r) => `${r.pass ? 'PASS' : 'FAIL'}  ${r.name}`).join('\n'));
console.log(`\n${results.length - failed.length}/${results.length} passed`);
if (failed.length) process.exitCode = 1;
