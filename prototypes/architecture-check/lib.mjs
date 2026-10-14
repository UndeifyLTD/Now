// Shared helpers for the NOW architecture prototype tests.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { PGlite } from '@electric-sql/pglite';
import { pg_trgm } from '@electric-sql/pglite/contrib/pg_trgm';
import { pgcrypto } from '@electric-sql/pglite/contrib/pgcrypto';
import { postgis } from '@electric-sql/pglite-postgis';

export const here = path.dirname(new URL(import.meta.url).pathname.replace(/^\/([A-Za-z]:)/, '$1'));

// Deterministic random numbers so every run is reproducible.
export function rng(seed = 42) {
  let a = seed >>> 0;
  const next = () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  return {
    next,
    int: (n) => Math.floor(next() * n),
    pick: (arr) => arr[Math.floor(next() * arr.length)],
    chance: (p) => next() < p,
  };
}

export function uuid(r) {
  const b = Buffer.alloc(16);
  for (let i = 0; i < 16; i++) b[i] = r.int(256);
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  const h = b.toString('hex');
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
}

export const q = (s) => (s === null || s === undefined ? 'null' : `'${String(s).replace(/'/g, "''")}'`);

export async function openDb() {
  const db = await PGlite.create({ extensions: { pg_trgm, pgcrypto, postgis } });
  await db.exec(fs.readFileSync(path.join(here, 'schema.sql'), 'utf8'));
  return db;
}

// Minimal CSV parser (handles quoted fields with commas).
export function parseCsv(text) {
  const rows = [];
  let row = [], field = '', inQ = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (inQ) {
      if (c === '"' && text[i + 1] === '"') { field += '"'; i++; }
      else if (c === '"') inQ = false;
      else field += c;
    } else if (c === '"') inQ = true;
    else if (c === ',') { row.push(field); field = ''; }
    else if (c === '\n') { row.push(field); rows.push(row); row = []; field = ''; }
    else if (c !== '\r') field += c;
  }
  if (field || row.length) { row.push(field); rows.push(row); }
  return rows;
}

const IN_SCOPE = /restaurant|bar|cafe|coffee|lounge|club|food|beach|park|gallery|art|pizza|bakery|grill|eatery|bistro|pub|cocktail|ice_cream|dessert/;

export function loadPlaces(limit = 3000) {
  const repo = process.env.NOW_REPO || path.join(here, '..', '..');
  const csv = fs.readFileSync(path.join(repo, 'data', 'overture-lekki-vi-places-2026-09-23.1.csv'), 'utf8');
  const rows = parseCsv(csv);
  const head = rows.shift();
  const ix = Object.fromEntries(head.map((h, i) => [h, i]));
  const seen = new Set();
  const out = [];
  for (const r of rows) {
    const cat = r[ix.cat] || '';
    if (!IN_SCOPE.test(cat)) continue;
    const key = `${r[ix.name]}|${(+r[ix.lon]).toFixed(4)}|${(+r[ix.lat]).toFixed(4)}`;
    if (seen.has(key)) continue; // crude duplicate drop (the real pipeline merges, C-14)
    seen.add(key);
    const lon = +r[ix.lon], lat = +r[ix.lat];
    const area = lon < 3.44 ? 'Victoria Island' : lon < 3.465 ? 'Oniru' : 'Lekki Phase 1';
    const category = /bar|lounge|club|pub|cocktail/.test(cat) ? 'drinks'
      : /cafe|coffee|bakery|dessert|ice_cream/.test(cat) ? 'cafes'
      : /beach|park/.test(cat) ? 'outdoors'
      : /gallery|art/.test(cat) ? 'go_out' : 'eat';
    out.push({ name: r[ix.name], lon, lat, area, category });
    if (out.length >= limit) break;
  }
  return out;
}

export function b64url(buf) {
  return Buffer.from(buf).toString('base64').replace(/=+$/, '').replace(/\+/g, '-').replace(/\//g, '_');
}

export function hmac(key, msg) {
  return crypto.createHmac('sha256', key).update(msg).digest();
}

export async function asMember(db, id, fn) {
  await db.exec(`set role authenticated; select set_config('request.jwt.claims', '{"sub":"${id}"}', false);`);
  try { return await fn(); } finally { await db.exec(`reset role; select set_config('request.jwt.claims', '', false);`); }
}

export async function asGuest(db, fn) {
  await db.exec(`set role anon; select set_config('request.jwt.claims', '', false);`);
  try { return await fn(); } finally { await db.exec('reset role;'); }
}
