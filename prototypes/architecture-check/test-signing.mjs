// Signed photo links, upload tickets and Worker receipts (architecture AD-04, AD-05, section 4.5).
// Postgres signs; this file plays the Cloudflare Worker (same checks the Worker would run).
import crypto from 'node:crypto';
import { openDb, b64url, hmac, q } from './lib.mjs';

const db = await openDb();
const K = {
  link1: crypto.randomBytes(32), link2: crypto.randomBytes(32),
  ticket1: crypto.randomBytes(32), receipt1: crypto.randomBytes(32),
};
const hex = (b) => `'\\x${b.toString('hex')}'::bytea`;
await db.exec(`insert into private.secrets (name, key_id, secret, active) values
  ('photo_link', 'k1', ${hex(K.link1)}, true),
  ('upload_ticket', 't1', ${hex(K.ticket1)}, true),
  ('upload_receipt', 'r1', ${hex(K.receipt1)}, true);`);

// ---- Worker side ----
const workerKeys = { link: { k1: K.link1, k2: K.link2 }, ticket: { t1: K.ticket1 }, receipt: { r1: K.receipt1 } };
const safeEq = (a, b) => a.length === b.length && crypto.timingSafeEqual(Buffer.from(a), Buffer.from(b));

function verifyPhotoUrl(url, now = Math.floor(Date.now() / 1000)) {
  const u = new URL(url);
  const parts = u.pathname.split('/'); // ['', 'v1', photo, size]
  const [photo, size] = [parts[2], parts[3]];
  const e = Number(u.searchParams.get('e')), k = u.searchParams.get('k'), s = u.searchParams.get('s') || '';
  if (!/^[0-9a-f-]{36}$/.test(photo) || !['s', 'l'].includes(size)) return 'bad path';
  const key = workerKeys.link[k];
  if (!key) return 'unknown key';
  if (!(e > now)) return 'expired';
  if (!safeEq(b64url(hmac(key, `${photo}/${size}/${e}/${k}`)), s)) return 'bad signature';
  return 'ok';
}

function verifyTicket(ticket, pathPhoto, now = Math.floor(Date.now() / 1000)) {
  const [p64, sig] = ticket.split('.');
  const payload = Buffer.from(p64.replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString('utf8');
  const [photo, owner, exp, maxBytes, kid] = payload.split('|');
  const key = workerKeys.ticket[kid];
  if (!key) return { err: 'unknown key' };
  if (!safeEq(b64url(hmac(key, payload)), sig || '')) return { err: 'bad signature' };
  if (photo !== pathPhoto) return { err: 'ticket is for another photo' };
  if (!(Number(exp) > now)) return { err: 'expired' };
  return { owner, maxBytes: Number(maxBytes) };
}

function makeReceipt(photo, owner, w, h, ttl = 3600) {
  const payload = `${photo}|${owner}|${w}|${h}|${Math.floor(Date.now() / 1000) + ttl}|r1`;
  return `${b64url(Buffer.from(payload))}.${b64url(hmac(workerKeys.receipt.r1, payload))}`;
}

// ---- tests ----
const results = [];
const check = (name, cond, detail = '') => results.push({ name, pass: !!cond, detail });
const photo = '3f6f2a3e-7d1b-4c55-9a0e-1b2c3d4e5f60';
const owner = '11111111-2222-4333-8444-555555555555';
const other = '99999999-2222-4333-8444-555555555555';

// A public post with one photo, signed as a guest (v2 signer checks visibility first).
await db.exec(`insert into app.members (id, username) values (${q(owner)}, 'owner1');
  insert into app.places (id, public_id, name, category, geom) values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'sg1', 'Sign Spot', 'eat', ST_SetSRID(ST_MakePoint(3.47, 6.44), 4326)::geography);
  insert into app.posts (id, client_id, author_id, place_id, audience, verdict, status)
    values ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', gen_random_uuid(), ${q(owner)}, 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', 'public', 'worth_it', 'scheduled');
  insert into app.post_photos values ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', ${q(photo)}, 1);
  select private.publish_or_hold('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');`);
const sign = async (size) => { await db.exec('set role anon;'); return (await db.query(`select private.photo_url('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', ${q(photo)}::uuid, ${q(size)}) as u`)).rows[0].u; };
const url1 = await sign('s'); await db.exec('reset role;');
const url2 = await sign('s'); await db.exec('reset role;');
const urlPub = await sign('l'); await db.exec('reset role;');
check('valid link verifies', verifyPhotoUrl(url1) === 'ok', url1);
check('same window gives the identical link (cache-friendly)', url1 === url2);
const e1 = Number(new URL(url1).searchParams.get('e')), now = Math.floor(Date.now() / 1000);
check('non-public link lifetime is between 30 and 60 minutes', e1 - now > 1800 - 5 && e1 - now <= 3600, `${e1 - now}s`);
const ePub = Number(new URL(urlPub).searchParams.get('e'));
check('public-post links use the same 30-60 minute window (RV1-08)', ePub - now > 1800 - 5 && ePub - now <= 3600, `${ePub - now}s`);
check('tampered size rejected', verifyPhotoUrl(url1.replace('/s?', '/l?')) === 'bad signature');
check('tampered photo rejected', verifyPhotoUrl(url1.replace(photo, photo.replace('3f6f', '3f6e'))) === 'bad signature');
check('extended expiry rejected', verifyPhotoUrl(url1.replace(`e=${e1}`, `e=${e1 + 86400}`)) === 'bad signature');
check('unknown key rejected', verifyPhotoUrl(url1.replace('k=k1', 'k=k9')) === 'unknown key');
check('expired link rejected', verifyPhotoUrl(url1, e1 + 1) === 'expired');
check('path traversal rejected', verifyPhotoUrl(url1.replace(`/v1/${photo}/s`, `/v1/../../secret/s`)) === 'bad path');

// Key rotation: add k2 as the active key; old k1 links keep working while the Worker holds both.
await db.exec(`insert into private.secrets values ('photo_link', 'k2', ${hex(K.link2)}, true); update private.secrets set active = false where name = 'photo_link' and key_id = 'k1';`);
const url3 = await sign('s'); await db.exec('reset role;');
check('rotation: new links use k2', new URL(url3).searchParams.get('k') === 'k2' && verifyPhotoUrl(url3) === 'ok');
check('rotation: old k1 links still verify during overlap', verifyPhotoUrl(url1) === 'ok');

// Upload ticket round trip.
const ticket = (await db.query(`select private.upload_ticket(${q(photo)}::uuid, ${q(owner)}::uuid) as t`)).rows[0].t;
const vt = verifyTicket(ticket, photo);
check('ticket verifies for its photo', vt.owner === owner && vt.maxBytes === 3145728, JSON.stringify(vt));
check('ticket refused for another photo path', verifyTicket(ticket, '00000000-0000-4000-8000-000000000000').err === 'ticket is for another photo');
const [tp, ts] = ticket.split('.');
const forgedPayload = Buffer.from(tp.replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString('utf8').replace(owner, other);
check('ticket with swapped owner refused', verifyTicket(`${b64url(Buffer.from(forgedPayload))}.${ts}`, photo).err === 'bad signature');
check('expired ticket refused', verifyTicket(ticket, photo, now + 601).err === 'expired');

// Receipt verified by Postgres in create_post.
const receipt = makeReceipt(photo, owner, 1080, 1350);
const ok = await db.query(`select private.verify_receipt(${q(receipt)}, ${q(owner)}::uuid) as p`);
check('receipt accepted for its owner', ok.rows[0].p === photo);
const tryReceipt = async (rcpt, caller) => {
  try { await db.query(`select private.verify_receipt(${q(rcpt)}, ${q(caller)}::uuid)`); return 'accepted'; }
  catch (e) { return e.message; }
};
check('receipt refused for another member', (await tryReceipt(receipt, other)) === 'not your photo');
const [rp, rs] = receipt.split('.');
const forged = Buffer.from(rp.replace(/-/g, '+').replace(/_/g, '/'), 'base64').toString('utf8').replace('1080', '9999');
check('tampered receipt refused', (await tryReceipt(`${b64url(Buffer.from(forged))}.${rs}`, owner)) === 'bad signature');
check('expired receipt refused', (await tryReceipt(makeReceipt(photo, owner, 1, 1, -10), owner)) === 'receipt expired');
check('receipt with unknown key refused', (await tryReceipt(`${b64url(Buffer.from(`${photo}|${owner}|1|1|${now + 99}|r9`))}.x`, owner)) === 'unknown key');

const failed = results.filter((r) => !r.pass);
console.log(results.map((r) => `${r.pass ? 'PASS' : 'FAIL'}  ${r.name}${r.detail && !r.pass ? '  -> ' + r.detail : ''}`).join('\n'));
console.log(`\n${results.length - failed.length}/${results.length} passed`);
if (failed.length) process.exitCode = 1;
