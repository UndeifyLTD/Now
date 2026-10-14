// Property test: the database's permission rules (RLS) must agree with an independent model of
// following-and-friends §3 plus the architecture's rules (snapshots, revocation, blocks, pending
// places) for every post and many viewers, after a long random history of social events.
// v2 also checks that private.can_view_post (used by the photo signer) agrees with RLS.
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
const lists = new Map();        // listId -> {owner, members:Set}
const posts = new Map();        // id -> {author, audience, status, place, snap: Map(member -> sourceList|null)}
const places = new Map();       // id -> {status, addedBy}
const ids = [];
const fk = (a, b) => `${a}>${b}`;
const isFriend = (a, b) => follows.has(fk(a, b)) && follows.has(fk(b, a));
const blocked = (a, b) => blocks.has(`${a}|${b}`);
const placeVisible = (pl, viewer) => {
  const p = places.get(pl);
  if (p.status === 'live') return true;
  return p.status === 'pending' && !!viewer && (p.addedBy === viewer || isFriend(p.addedBy, viewer));
};

function endFriendship(a, b) {
  for (const L of lists.values()) {
    if (L.owner === a) L.members.delete(b);
    if (L.owner === b) L.members.delete(a);
  }
  for (const p of posts.values()) {
    if (p.author === a) p.snap.delete(b);
    if (p.author === b) p.snap.delete(a);
  }
}

function expectedVisible(viewer, p) {
  const a = M.get(p.author);
  if (viewer && viewer === p.author) return p.status !== 'deleted';
  if (p.status !== 'live') return false;
  if (!viewer) return p.audience === 'public' && !a.is_private && a.status === 'active' && places.get(p.place).status === 'live';
  if (a.status !== 'active') return false;
  if (blocked(viewer, p.author)) return false;
  if (!placeVisible(p.place, viewer)) return false;
  switch (p.audience) {
    case 'public': return !a.is_private || follows.has(fk(viewer, p.author));
    case 'friends': return isFriend(viewer, p.author);
    case 'list': case 'picked': return p.snap.has(viewer) && isFriend(viewer, p.author);
    default: return false; // only_me
  }
}

// ---------- seed members and places ----------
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

// ---------- random history, applied to the model and the database ----------
let stats = { follow: 0, unfollow: 0, block: 0, list: 0, listAdd: 0, listRemove: 0, post: 0, postAtPending: 0,
  addPlace: 0, approve: 0, reject: 0, privacy: 0, status: 0, postStatus: 0, refriend: 0 };
const ended = [];

async function doFollow(a, b) {
  if (a === b || blocked(a, b) || follows.has(fk(a, b))) return;
  follows.add(fk(a, b));
  await db.exec(`insert into app.follows (follower_id, followed_id) values (${q(a)}, ${q(b)});`);
  stats.follow++;
}
async function doUnfollow(a, b) {
  if (!follows.has(fk(a, b))) return;
  const wasFriends = isFriend(a, b);
  follows.delete(fk(a, b));
  if (wasFriends) { endFriendship(a, b); ended.push([a, b]); }
  await db.exec(`delete from app.follows where follower_id = ${q(a)} and followed_id = ${q(b)};`);
  stats.unfollow++;
}

for (let i = 0; i < N_MEMBERS * 25; i++) {
  const a = r.pick(ids), b = popular();
  await doFollow(a, b);
  if (r.chance(0.45)) await doFollow(b, a);
}

for (let e = 0; e < N_EVENTS; e++) {
  const x = r.next();
  const a = r.pick(ids);
  if (x < 0.20) {
    await doFollow(a, popular());
  } else if (x < 0.27) {
    await doUnfollow(a, popular());
  } else if (x < 0.28) {
    const b = r.pick(ids);
    if (a !== b && !blocked(a, b)) {
      blocks.add(`${a}|${b}`); blocks.add(`${b}|${a}`);
      if (follows.has(fk(a, b))) { const wf = isFriend(a, b); follows.delete(fk(a, b)); if (wf) endFriendship(a, b); }
      if (follows.has(fk(b, a))) { const wf = isFriend(a, b); follows.delete(fk(b, a)); if (wf) endFriendship(a, b); }
      await db.exec(`select private.block(${q(a)}, ${q(b)});`);
      stats.block++;
    }
  } else if (x < 0.30) {
    const friends = ids.filter((m) => isFriend(a, m));
    if (friends.length) {
      const L = uuid(r);
      const mem = new Set(friends.filter(() => r.chance(0.5)));
      lists.set(L, { owner: a, members: mem });
      await db.exec(`insert into app.audience_lists (id, owner_id, name) values (${q(L)}, ${q(a)}, 'My people');`);
      if (mem.size) await db.exec(`insert into app.audience_list_members values ${[...mem].map((m) => `(${q(L)}, ${q(m)})`).join(',')};`);
      stats.list++;
    }
  } else if (x < 0.32) {
    const mine = [...lists.entries()].filter(([, L]) => L.owner === a);
    if (mine.length) {
      const [L, obj] = r.pick(mine);
      if (r.chance(0.5)) {
        const cand = ids.filter((m) => isFriend(a, m) && !obj.members.has(m));
        if (cand.length) {
          const m = r.pick(cand);
          obj.members.add(m);
          await db.exec(`insert into app.audience_list_members values (${q(L)}, ${q(m)});`);
          stats.listAdd++;
        }
      } else if (obj.members.size) {
        const m = r.pick([...obj.members]);
        obj.members.delete(m);
        for (const p of posts.values()) if (p.snap.get(m) === L) p.snap.delete(m);
        await db.exec(`delete from app.audience_list_members where list_id = ${q(L)} and member_id = ${q(m)};`);
        stats.listRemove++;
      }
    }
  } else if (x < 0.335) {
    // a member adds a place (pending until staff approve it)
    const id = uuid(r);
    places.set(id, { status: 'pending', addedBy: a });
    pendingPlaceIds.push(id);
    await db.exec(`insert into app.places (id, public_id, name, category, area, geom, status, added_by)
      values (${q(id)}, ${q('m' + id.slice(0, 8))}, 'Member spot', 'eat', 'Lekki Phase 1', ST_SetSRID(ST_MakePoint(3.47, 6.44), 4326)::geography, 'pending', ${q(a)});`);
    stats.addPlace++;
  } else if (x < 0.34) {
    // staff approve or reject a pending place
    const pend = pendingPlaceIds.filter((id) => places.get(id).status === 'pending');
    if (pend.length) {
      const id = r.pick(pend);
      const s = r.chance(0.7) ? 'live' : 'rejected';
      places.get(id).status = s;
      await db.exec(`update app.places set status = ${q(s)} where id = ${q(id)};`);
      stats[s === 'live' ? 'approve' : 'reject']++;
    }
  } else if (x < 0.80) {
    const aud = r.pick(['public','public','public','public','friends','friends','list','picked','only_me']);
    // 6% of posts go to a pending place the author can see (adder or adder's friend)
    let place = r.pick(livePlaceIds);
    const visiblePending = pendingPlaceIds.filter((id) => places.get(id).status === 'pending' && placeVisible(id, a));
    if (visiblePending.length && r.chance(0.06)) { place = r.pick(visiblePending); stats.postAtPending++; }
    const pid = uuid(r);
    const snap = new Map();
    let listId = null;
    if (aud === 'list') {
      const mine = [...lists.entries()].filter(([, L]) => L.owner === a);
      if (!mine.length) continue;
      const [L, obj] = r.pick(mine);
      listId = L;
      for (const m of obj.members) snap.set(m, L);
    } else if (aud === 'picked') {
      const friends = ids.filter((m) => isFriend(a, m));
      if (!friends.length) continue;
      for (const m of friends) if (r.chance(0.3)) snap.set(m, null);
    }
    const status = r.chance(0.9) ? 'live' : r.pick(['scheduled', 'held', 'removed']);
    posts.set(pid, { author: a, audience: aud, status, place, snap });
    await db.exec(`insert into app.posts (id, client_id, author_id, place_id, audience, list_id, verdict, price_bucket, status)
      values (${q(pid)}, ${q(uuid(r))}, ${q(a)}, ${q(place)}, ${q(aud)}, ${q(listId)}, ${q(r.pick(['worth_it','worth_it','mid','no']))},
      ${r.chance(0.6) ? 1 + r.int(4) : 'null'}, ${q(status)});`);
    if (snap.size) await db.exec(`insert into app.post_audience values ${[...snap].map(([m, src]) => `(${q(pid)}, ${q(m)}, ${q(src)})`).join(',')};`);
    stats.post++;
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
      const s = r.pick(['live', 'held', 'removed', 'deleted']);
      p.status = s;
      await db.exec(`update app.posts set status = ${q(s)} where id = ${q(pid)};`);
      stats.postStatus++;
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
let checked = 0, mismatches = [], signerChecked = 0, signerMismatches = 0;
async function compare(viewer, alsoSigner) {
  const rows = viewer
    ? await asMember(db, viewer, () => db.query('select id from app.posts'))
    : await asGuest(db, () => db.query('select id from app.posts'));
  const got = new Set(rows.rows.map((x) => x.id));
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
  listPosts: [...posts.values()].filter((p) => p.audience === 'list').length,
  pickedPosts: [...posts.values()].filter((p) => p.audience === 'picked').length,
  friendshipsEnded: ended.length, events: stats, viewersChecked: viewers.size + 1,
  viewerPostPairsChecked: checked, mismatches: mismatches.length,
  signerPairsChecked: signerChecked, signerMismatches,
  buildSeconds: (tBuild / 1000).toFixed(1), compareSeconds: (tCompare / 1000).toFixed(1),
}, null, 1));
if (mismatches.length || signerMismatches) { console.log('FIRST MISMATCHES', JSON.stringify(mismatches, null, 1)); process.exitCode = 1; }
