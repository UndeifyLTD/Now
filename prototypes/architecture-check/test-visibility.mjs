// Property test: the database's permission rules (RLS) must agree with an independent model of
// following-and-friends §3 plus the architecture's rules, for every post and many viewers, after a long
// random history of social events. The model is written from the product documents, not from the schema.
// v3 (review pass 2) adds: posts published through the one publish step (list snapshots taken at
// publish, so lists edited or deleted during the wait), unblocking, re-friending after a block, closed
// places, list deletion, holds and clears; it also checks the place read rule against the model
// (RV2-19) and the signer's visibility function against RLS.
// v4 (review pass 3) adds: staff hide and keep of live posts, which must never re-publish (RV3-02); attempts
// to clear or publish removed and deleted posts (RV3-01); audience changes on live posts, applied now or
// after the delay (RV3-13); authors banned while a post waits (RV3-17). The model follows the rules in the
// architecture document (F-07, F-15), not the SQL.
import { openDb, rng, uuid, q, loadPlaces, asMember, asGuest } from './lib.mjs';

const N_MEMBERS = Number(process.env.N_MEMBERS || 800);
const N_EVENTS = Number(process.env.N_EVENTS || 30000);
const N_VIEWERS = Number(process.env.N_VIEWERS || 120);
const N_SIGNER_VIEWERS = Number(process.env.N_SIGNER_VIEWERS || 25);
const r = rng(Number(process.env.SEED || 7));

const db = await openDb();
const t0 = Date.now();

// ---------- independent model ----------
const M = new Map();            // id -> {is_private, status}
const follows = new Set();      // "a>b"
const blocks = new Set();       // "a|b" both orders
const blockers = new Map();     // "a|b" (sorted) -> blocker
const lists = new Map();        // listId -> {owner, members:Set}
const posts = new Map();        // id -> {author, audience, status, place, list, snap: Map(member -> sourceList|null), pending}
const places = new Map();       // id -> {status, addedBy}
const ids = [];
const fk = (a, b) => `${a}>${b}`;
const isFriend = (a, b) => follows.has(fk(a, b)) && follows.has(fk(b, a));
const blocked = (a, b) => blocks.has(`${a}|${b}`);
// following-and-friends §3, decision 0006 row 14, architecture §7.1:
const placeVisible = (pl, viewer) => {
  const p = places.get(pl);
  if (p.status === 'live' || p.status === 'closed') return true;
  return p.status === 'pending' && !!viewer && (p.addedBy === viewer || isFriend(p.addedBy, viewer));
};

// Any ended follow means not friends any more: off each other's lists, out of each other's snapshots.
function followEnded(a, b) {
  for (const L of lists.values()) {
    if (L.owner === a) L.members.delete(b);
    if (L.owner === b) L.members.delete(a);
  }
  for (const p of posts.values()) {
    if (p.author === a) { p.snap.delete(b); p.pending?.picks.delete(b); }
    if (p.author === b) { p.snap.delete(a); p.pending?.picks.delete(a); }
  }
}

// Audience changes on live or hidden posts (architecture F-07, RV3-13): whoever loses access loses it at once;
// whoever gains it gains it only when the change applies, from the list or picks as they are then; until then
// only people in both audiences see the post. Lists and picks hold friends only.
function modelChange(p, T, L, picks) {
  p.pending = null;
  if (T === 'only_me') { p.audience = 'only_me'; p.list = null; p.snap.clear(); return; }
  if (T === 'list' || T === 'picked') {
    const src = T === 'list' ? L : null;
    const target = [...new Set(T === 'list' ? lists.get(L).members : picks)].filter((m) => isFriend(p.author, m));
    if (p.audience === 'public' || p.audience === 'friends') {   // all friends could see it: a pure narrowing
      p.snap = new Map(target.map((m) => [m, src])); p.audience = T; p.list = src; return;
    }
    if (p.audience === 'list' || p.audience === 'picked') {
      for (const m of [...p.snap.keys()]) if (!target.includes(m)) p.snap.delete(m); else p.snap.set(m, src);
    }
    p.audience = T; p.list = src;
    const adds = target.filter((m) => !p.snap.has(m));
    if (adds.length) p.pending = { aud: T, list: src, picks: new Set(T === 'picked' ? adds : []) };
    return;
  }
  if (T === 'friends' && p.audience === 'friends') return;
  if (T === 'friends' && p.audience === 'public') { p.audience = 'friends'; return; }
  if (T === 'public' && p.audience === 'public') return;
  p.pending = { aud: T, list: null, picks: new Set() };   // a widening: current viewers keep it meanwhile
}
function modelApply(p) {
  const w = p.pending; p.pending = null;
  if (!w || !['live', 'hidden'].includes(p.status)) return;   // removed or deleted meanwhile: dropped
  if (w.aud === 'public' || w.aud === 'friends') { p.audience = w.aud; p.list = null; p.snap.clear(); }
  else if (w.aud === 'list') { if (lists.has(w.list)) for (const m of lists.get(w.list).members) if (isFriend(p.author, m)) p.snap.set(m, w.list); }
  else for (const m of w.picks) if (isFriend(p.author, m)) p.snap.set(m, null);
}

function expectedVisible(viewer, p) {
  const a = M.get(p.author);
  if (viewer && viewer === p.author) return p.status !== 'deleted';
  if (p.status !== 'live') return false;
  if (!viewer) return p.audience === 'public' && !a.is_private && a.status === 'active' && ['live', 'closed'].includes(places.get(p.place).status);
  if (a.status !== 'active') return false;
  if (blocked(viewer, p.author)) return false;
  if (!placeVisible(p.place, viewer)) return false;
  switch (p.audience) {
    case 'public': return !a.is_private || follows.has(fk(viewer, p.author));
    case 'friends': return isFriend(viewer, p.author);
    case 'list': case 'picked': return p.snap.has(viewer) && isFriend(viewer, p.author);
    default: return false;
  }
}

// ---------- seed ----------
const sql = [];
for (let i = 0; i < N_MEMBERS; i++) {
  const id = uuid(r);
  ids.push(id);
  const is_private = r.chance(0.12);
  M.set(id, { is_private, status: 'active' });
  sql.push(`(${q(id)}, ${q('user' + i)}, ${is_private})`);
}
await db.exec(`insert into app.members (id, username, is_private) values ${sql.join(',')};`);

const real = loadPlaces(1500);
const livePlaceIds = [];
for (let i = 0; i < real.length; i += 300) {
  const chunk = real.slice(i, i + 300).map((p, j) => {
    const id = uuid(r);
    livePlaceIds.push(id);
    places.set(id, { status: 'live', addedBy: null });
    return `(${q(id)}, ${q('p' + (i + j))}, ${q(p.name)}, ${q(p.category)}, ${q(p.area)}, ST_SetSRID(ST_MakePoint(${p.lon}, ${p.lat}), 4326)::geography)`;
  });
  await db.exec(`insert into app.places (id, public_id, name, category, area, geom) values ${chunk.join(',')};`);
}
const pendingPlaceIds = [];
const popular = () => ids[Math.floor(Math.pow(r.next(), 2.2) * ids.length)];

const stats = { follow: 0, unfollow: 0, block: 0, unblock: 0, list: 0, listAdd: 0, listRemove: 0, listDelete: 0,
  post: 0, postAtPending: 0, publish: 0, publishHeld: 0, addPlace: 0, approve: 0, reject: 0, closePlace: 0,
  privacy: 0, status: 0, hide: 0, unhide: 0, clearHeld: 0, clearDead: 0, audienceChange: 0, audienceApply: 0,
  remove: 0, del: 0, refriend: 0 };
const ended = [];

async function doFollow(a, b) {
  if (a === b || blocked(a, b) || follows.has(fk(a, b))) return;
  follows.add(fk(a, b));
  await db.exec(`insert into app.follows (follower_id, followed_id) values (${q(a)}, ${q(b)});`);
  stats.follow++;
}
async function doUnfollow(a, b) {
  if (!follows.has(fk(a, b))) return;
  if (isFriend(a, b)) ended.push([a, b]);
  follows.delete(fk(a, b));
  followEnded(a, b);
  await db.exec(`delete from app.follows where follower_id = ${q(a)} and followed_id = ${q(b)};`);
  stats.unfollow++;
}
// The one publish step: list snapshot from the list as it is now (friends only); picks keep friends only.
// A post whose author is no longer active, or whose list was deleted, is held instead (RV3-17, RV2-02).
async function doPublish(pid) {
  const p = posts.get(pid);
  const res = (await db.query(`select private.publish_or_hold(${q(pid)}) r`)).rows[0].r;
  let expectHeld = false;
  if (M.get(p.author).status !== 'active') expectHeld = true;
  if (p.audience === 'list' && !lists.has(p.list)) expectHeld = true;
  if (expectHeld) { p.status = 'held'; stats.publishHeld++; }
  else {
    if (p.audience === 'list') for (const m of lists.get(p.list).members) if (isFriend(p.author, m)) p.snap.set(m, p.list);
    if (p.audience === 'picked') for (const m of [...p.snap.keys()]) if (!isFriend(p.author, m)) p.snap.delete(m);
    p.status = 'live'; stats.publish++;
  }
  if ((res === 'live') !== !expectHeld) throw new Error(`publish outcome differs for ${pid}: db=${res}, model held=${expectHeld}`);
}

for (let i = 0; i < N_MEMBERS * 25; i++) {
  const a = r.pick(ids), b = popular();
  await doFollow(a, b);
  if (r.chance(0.45)) await doFollow(b, a);
}

for (let e = 0; e < N_EVENTS; e++) {
  const x = r.next();
  const a = r.pick(ids);
  if (x < 0.18) {
    await doFollow(a, popular());
  } else if (x < 0.24) {
    await doUnfollow(a, popular());
  } else if (x < 0.25) {
    const b = r.pick(ids);
    if (a !== b && !blocked(a, b)) {
      blocks.add(`${a}|${b}`); blocks.add(`${b}|${a}`); blockers.set([a, b].sort().join('|'), a);
      if (follows.has(fk(a, b))) { if (isFriend(a, b)) ended.push([a, b]); follows.delete(fk(a, b)); followEnded(a, b); }
      if (follows.has(fk(b, a))) { follows.delete(fk(b, a)); followEnded(b, a); }
      await db.exec(`select private.block(${q(a)}, ${q(b)});`);
      stats.block++;
    }
  } else if (x < 0.26) {
    // unblock a random block, then sometimes both follow again (the RV2-01 path)
    const keys = [...blockers.keys()];
    if (keys.length) {
      const k = r.pick(keys); const [m1, m2] = k.split('|'); const blocker = blockers.get(k); const target = blocker === m1 ? m2 : m1;
      blocks.delete(`${m1}|${m2}`); blocks.delete(`${m2}|${m1}`); blockers.delete(k);
      await db.exec(`select private.unblock(${q(blocker)}, ${q(target)});`);
      stats.unblock++;
      if (r.chance(0.6)) { await doFollow(m1, m2); await doFollow(m2, m1); stats.refriend++; }
    }
  } else if (x < 0.28) {
    const friends = ids.filter((m) => isFriend(a, m));
    if (friends.length) {
      const L = uuid(r);
      const mem = new Set(friends.filter(() => r.chance(0.5)));
      lists.set(L, { owner: a, members: mem });
      await db.exec(`insert into app.audience_lists (id, owner_id, name) values (${q(L)}, ${q(a)}, 'My people');`);
      if (mem.size) await db.exec(`insert into app.audience_list_members values ${[...mem].map((m) => `(${q(L)}, ${q(m)})`).join(',')};`);
      stats.list++;
    }
  } else if (x < 0.30) {
    const mine = [...lists.entries()].filter(([, L]) => L.owner === a);
    if (mine.length) {
      const [L, obj] = r.pick(mine);
      const y = r.next();
      if (y < 0.45) {
        const cand = ids.filter((m) => isFriend(a, m) && !obj.members.has(m));
        if (cand.length) {
          const m = r.pick(cand);
          obj.members.add(m);
          await db.exec(`insert into app.audience_list_members values (${q(L)}, ${q(m)});`);
          stats.listAdd++;
        }
      } else if (y < 0.9 && obj.members.size) {
        const m = r.pick([...obj.members]);
        obj.members.delete(m);
        for (const p of posts.values()) if (p.snap.get(m) === L) p.snap.delete(m);
        await db.exec(`delete from app.audience_list_members where list_id = ${q(L)} and member_id = ${q(m)};`);
        stats.listRemove++;
      } else {
        // delete the whole list: everyone on it loses posts shared with it (architecture F-07)
        for (const p of posts.values()) for (const [m, src] of [...p.snap]) if (src === L) p.snap.delete(m);
        lists.delete(L);
        await db.exec(`delete from app.audience_lists where id = ${q(L)};`);
        stats.listDelete++;
      }
    }
  } else if (x < 0.305) {
    const id = uuid(r);
    places.set(id, { status: 'pending', addedBy: a });
    pendingPlaceIds.push(id);
    await db.exec(`insert into app.places (id, public_id, name, category, area, geom, status, added_by)
      values (${q(id)}, ${q('m' + id.slice(0, 8))}, 'Member spot', 'eat', 'Lekki Phase 1', ST_SetSRID(ST_MakePoint(3.47, 6.44), 4326)::geography, 'pending', ${q(a)});`);
    stats.addPlace++;
  } else if (x < 0.31) {
    const pend = pendingPlaceIds.filter((id) => places.get(id).status === 'pending');
    if (pend.length) {
      const id = r.pick(pend);
      const s = r.chance(0.7) ? 'live' : 'rejected';
      places.get(id).status = s;
      await db.exec(`update app.places set status = ${q(s)} where id = ${q(id)};`);
      stats[s === 'live' ? 'approve' : 'reject']++;
    }
  } else if (x < 0.312) {
    const id = r.pick(livePlaceIds);
    if (places.get(id).status === 'live') {
      places.get(id).status = 'closed';
      await db.exec(`update app.places set status = 'closed' where id = ${q(id)};`);
      stats.closePlace++;
    }
  } else if (x < 0.76) {
    const aud = r.pick(['public','public','public','public','friends','friends','list','picked','only_me']);
    let place = r.pick(livePlaceIds);
    if (places.get(place).status !== 'live') continue;
    const visiblePending = pendingPlaceIds.filter((id) => places.get(id).status === 'pending' && placeVisible(id, a));
    if (visiblePending.length && r.chance(0.06)) { place = r.pick(visiblePending); stats.postAtPending++; }
    const pid = uuid(r);
    const snap = new Map();
    let listId = null;
    if (aud === 'list') {
      const mine = [...lists.entries()].filter(([, L]) => L.owner === a);
      if (!mine.length) continue;
      listId = r.pick(mine)[0];
    } else if (aud === 'picked') {
      const friends = ids.filter((m) => isFriend(a, m));
      if (!friends.length) continue;
      for (const m of friends) if (r.chance(0.3)) snap.set(m, null);
    }
    posts.set(pid, { author: a, audience: aud, status: 'scheduled', place, list: listId, snap, pending: null });
    await db.exec(`insert into app.posts (id, client_id, author_id, place_id, audience, list_id, verdict, price_bucket, status)
      values (${q(pid)}, ${q(uuid(r))}, ${q(a)}, ${q(place)}, ${q(aud)}, ${q(listId)}, ${q(r.pick(['worth_it','worth_it','mid','no']))},
      ${r.chance(0.6) ? 1 + r.int(4) : 'null'}, 'scheduled');`);
    if (snap.size) await db.exec(`insert into app.post_audience values ${[...snap].map(([m]) => `(${q(pid)}, ${q(m)}, null)`).join(',')};`);
    stats.post++;
    if (r.chance(0.85)) await doPublish(pid);   // most posts publish soon; the rest wait while things change
  } else if (x < 0.80) {
    // the publish job reaches a waiting post
    const waiting = [...posts.entries()].filter(([, p]) => p.status === 'scheduled');
    if (waiting.length) await doPublish(r.pick(waiting)[0]);
  } else if (x < 0.82) {
    const v = !M.get(a).is_private;
    M.get(a).is_private = v;
    await db.exec(`update app.members set is_private = ${v} where id = ${q(a)};`);
    stats.privacy++;
  } else if (x < 0.83) {
    const s = r.pick(['active', 'banned', 'pending_deletion', 'active']);
    M.get(a).status = s;
    await db.exec(`update app.members set status = ${q(s)} where id = ${q(a)};`);
    stats.status++;
  } else if (x < 0.86) {
    const all = [...posts.entries()];
    if (all.length) {
      const [pid, p] = r.pick(all);
      const y = r.next();
      if (p.status === 'live' && y < 0.4) { p.status = 'hidden'; await db.query(`select private.hide_post(${q(pid)}, 'staff')`); stats.hide++; }
      // "keep": back exactly as it was, never re-published (RV3-02)
      else if (p.status === 'hidden' && y < 0.7) { p.status = 'live'; await db.query(`select private.unhide_post(${q(pid)})`); stats.unhide++; }
      else if (p.status === 'held' && y < 0.7) { await doPublish(pid); stats.clearHeld++; }
      // clearing or publishing a removed or deleted post changes nothing (RV3-01)
      else if ((p.status === 'removed' || p.status === 'deleted') && y < 0.7) {
        await db.query(`select private.clear_hold(${q(pid)}), private.publish_or_hold(${q(pid)})`); stats.clearDead++;
      }
      else if (['live', 'hidden', 'held', 'scheduled'].includes(p.status) && y < 0.85) { p.status = 'removed'; await db.exec(`update app.posts set status = 'removed' where id = ${q(pid)};`); stats.remove++; }
      else if (p.status !== 'deleted') { p.status = 'deleted'; await db.exec(`update app.posts set status = 'deleted' where id = ${q(pid)};`); stats.del++; }
    }
  } else if (x < 0.875) {
    // the author changes who sees a live or hidden post, sometimes with "Post now"
    const mine = [...posts.entries()].filter(([, p]) => p.author === a && (p.status === 'live' || p.status === 'hidden'));
    if (mine.length) {
      const [pid, p] = r.pick(mine);
      const T = r.pick(['public', 'friends', 'list', 'picked', 'only_me']);
      let L = null, picks = [];
      if (T === 'list') {
        const myLists = [...lists.entries()].filter(([, l]) => l.owner === a);
        if (!myLists.length) continue;
        L = r.pick(myLists)[0];
      } else if (T === 'picked') {
        picks = ids.filter((m) => isFriend(a, m) && r.chance(0.3));
        if (r.chance(0.3)) picks.push(r.pick(ids));                // a non-friend pick must be ignored
        if (picks.length && r.chance(0.2)) picks.push(picks[0]);    // and a duplicate
      }
      const now = r.chance(0.3);
      modelChange(p, T, L, picks);
      if (now) modelApply(p);
      await db.query(`select private.change_audience(${q(pid)}, ${q(T)}, ${q(L)}, ${picks.length ? `array[${picks.map(q).join(',')}]::uuid[]` : `'{}'::uuid[]`}, ${now})`);
      stats.audienceChange++;
    }
  } else if (x < 0.88) {
    // the job applies a waiting widening
    const due = [...posts.entries()].filter(([, p]) => p.pending);
    if (due.length) {
      const [pid, p] = r.pick(due);
      modelApply(p);
      await db.query(`select private.apply_audience_change(${q(pid)})`);
      stats.audienceApply++;
    }
  } else if (x < 0.90 && ended.length) {
    const [p1, p2] = ended[r.int(ended.length)];
    if (!blocked(p1, p2)) { await doFollow(p1, p2); await doFollow(p2, p1); stats.refriend++; }
  } else {
    await doUnfollow(a, r.pick(ids));
  }
}
const tBuild = Date.now() - t0;

// ---------- compare ----------
const allPosts = [...posts.keys()];
const allPlaces = [...places.keys()];
let checked = 0, mismatches = [], signerChecked = 0, signerMismatches = 0, placeChecked = 0, placeMismatches = 0;
async function compare(viewer, alsoSigner) {
  const run = async (sqlText) => (viewer ? asMember(db, viewer, () => db.query(sqlText)) : asGuest(db, () => db.query(sqlText)));
  const got = new Set((await run('select id from app.posts')).rows.map((x) => x.id));
  for (const pid of allPosts) {
    const exp = expectedVisible(viewer, posts.get(pid));
    const act = got.has(pid);
    checked++;
    if (exp !== act && mismatches.length < 20) {
      const p = posts.get(pid);
      mismatches.push({ viewer, pid, exp, act, audience: p.audience, status: p.status, place: places.get(p.place),
        authorPrivate: M.get(p.author).is_private, authorStatus: M.get(p.author).status,
        friend: viewer ? isFriend(viewer, p.author) : null, inSnap: viewer ? p.snap.has(viewer) : null });
    }
  }
  // RV2-19: the inline place rule must match the model (and so place_visible, used inside can_view)
  const gotPlaces = new Set((await run('select id from app.places')).rows.map((x) => x.id));
  for (const pl of allPlaces) { placeChecked++; if (gotPlaces.has(pl) !== placeVisible(pl, viewer)) placeMismatches++; }
  if (alsoSigner) {
    const s = await db.query(`select id from app.posts where private.can_view_post(id, ${viewer ? q(viewer) + '::uuid' : 'null'})`);
    const viaSigner = new Set(s.rows.map((x) => x.id));
    for (const pid of allPosts) { signerChecked++; if (viaSigner.has(pid) !== got.has(pid)) signerMismatches++; }
  }
}

const t1 = Date.now();
const viewers = new Set();
for (const p of posts.values()) for (const m of p.snap.keys()) if (viewers.size < N_VIEWERS / 4) viewers.add(m);
for (const id of pendingPlaceIds) { const ad = places.get(id).addedBy; if (viewers.size < N_VIEWERS / 2) viewers.add(ad); }
for (const [a, b] of ended) if (viewers.size < (3 * N_VIEWERS) / 4) { viewers.add(a); viewers.add(b); }
while (viewers.size < N_VIEWERS) viewers.add(r.pick(ids));
await compare(null, true);
let k = 0;
for (const v of viewers) await compare(v, k++ < N_SIGNER_VIEWERS);
const tCompare = Date.now() - t1;

console.log(JSON.stringify({
  members: N_MEMBERS, livePlaces: livePlaceIds.length, memberAddedPlaces: pendingPlaceIds.length, posts: allPosts.length,
  postsLive: [...posts.values()].filter((p) => p.status === 'live').length,
  listPosts: [...posts.values()].filter((p) => p.audience === 'list').length,
  pickedPosts: [...posts.values()].filter((p) => p.audience === 'picked').length,
  friendshipsEnded: ended.length, events: stats, viewersChecked: viewers.size + 1,
  viewerPostPairsChecked: checked, mismatches: mismatches.length,
  placeRuleChecked: placeChecked, placeRuleMismatches: placeMismatches,
  signerPairsChecked: signerChecked, signerMismatches,
  buildSeconds: (tBuild / 1000).toFixed(1), compareSeconds: (tCompare / 1000).toFixed(1),
}, null, 1));
if (mismatches.length || signerMismatches || placeMismatches) { console.log('FIRST MISMATCHES', JSON.stringify(mismatches, null, 1)); process.exitCode = 1; }
