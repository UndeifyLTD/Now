// Named scenarios: following-and-friends §9, plus the fixes from review pass 1, run through the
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

// Posts go through the real publish job (Lagos date, random day rank, inbox fan-out).
const post = async (author, audience, opts = {}) => {
  const id = crypto.randomUUID();
  await db.exec(`insert into app.posts (id, client_id, author_id, place_id, audience, list_id, verdict, status, publish_at, body)
    values (${q(id)}, gen_random_uuid(), ${q(ids[author])}, ${q(placeIds[opts.place || 'pl1'])}, ${q(audience)}, ${q(opts.list || null)},
    'worth_it', 'scheduled', now() - interval '1 minute', ${q(opts.body || null)});
    insert into app.post_photos values (${q(id)}, gen_random_uuid(), 1);`);
  for (const [m, src] of opts.snap || []) await db.exec(`insert into app.post_audience values (${q(id)}, ${q(ids[m])}, ${q(src)});`);
  await db.query('select private.publish_due_posts()');
  return id;
};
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
await db.query(`select private.approve_edit(${q(pClean)})`);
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

const types = await asMember(db, ids.bola, async () => (await db.query('select published_on from api.get_following_feed() limit 1')).fields.map((f) => f.dataTypeID));
check('dates only: the feed returns a DATE (type 1082), not a timestamp', types[0] === 1082);

const failed = results.filter((r) => !r.pass);
console.log(results.map((r) => `${r.pass ? 'PASS' : 'FAIL'}  ${r.name}`).join('\n'));
console.log(`\n${results.length - failed.length}/${results.length} passed`);
if (failed.length) process.exitCode = 1;
