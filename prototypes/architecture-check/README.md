# Architecture check (prototype)

**Throwaway evidence, not production code.** Written by Junior on 2026-10-14 to test the draft [system architecture](../../docs/engineering/system-architecture.md) before the founders lock it. The real build starts from fresh migrations in `supabase/` once decision 0008 and the architecture are accepted.

It runs the core of the design on PGlite, which is PostgreSQL 18 with PostGIS compiled to WebAssembly, so no Docker or cloud project is needed. Supabase's `anon` and `authenticated` roles and `auth.uid()` are emulated.

## What it checks
| Test | What it proves | Command |
|---|---|---|
| `test-visibility.mjs` | The database's permission rules agree with an independent model of [following and friends](../../docs/product/following-and-friends.md) §3, after a long random history of follows, unfollows, blocks, list edits, picks, re-friending, privacy switches, bans and post status changes. Every post is checked for every sampled viewer and for a guest. | `node run.mjs ./test-visibility.mjs` |
| `test-signing.mjs` | Signed photo links, upload tickets and Worker receipts: valid ones pass; tampered, expired, re-targeted or unknown-key ones fail; key rotation works; links are identical within a time window so caches work. | `node run.mjs ./test-signing.mjs` |
| `test-ai-filters.mjs` | Whatever the AI returns, only values on our menu survive. | `node test-ai-filters.mjs` |
| `test-performance.mjs` | Query times at about Lagos-launch scale (5,000 members, 60,000 posts, about 16,000 places). PGlite is single-threaded WebAssembly; native Postgres is faster. | `node run.mjs ./test-performance.mjs` |
| `test-rules.mjs` | Named scenarios through the API functions: following-and-friends §9 and every fix from review passes 1–3 (141 checks on schema v4). | `npm test` |
| `repro/rv1-01-pending-place.mjs` | Reproduces review finding RV1-01 (a public post at a pending place leaked to guests) on the first schema, kept in `repro/schema-v1.sql`. | `node run.mjs ./repro/rv1-01-pending-place.mjs` |
| `repro/rv2-blockers.mjs` | Review pass 2's block clean-up bug (RV2-01); reads "fixed" on the current schema. | `node run.mjs ./repro/rv2-blockers.mjs` |
| `repro/rv3-highs.mjs` | Review pass 3's three High findings, run on the v3 schema (`repro/schema-v3.sql`, commit b77f5fd) and on the current one: REPRODUCED on v3, fixed now. | `node run.mjs ./repro/rv3-highs.mjs` |

Sizes are set with environment variables (`N_MEMBERS`, `N_EVENTS`, `N_VIEWERS`, `SEED`, `MEMBERS`, `POSTS`).

## Setup
```
npm install
npm test                    # scenarios, signing, AI output check (about 1 minute)
npm run test:visibility     # property test (about 30 minutes at the default size)
npm run test:performance    # speed at launch scale (about 20 minutes)
```
Needs Node 20 or later. Versions are pinned. PGlite is Apache-2.0 licensed; its PostGIS build is GPL, which is fine for a test tool that is never shipped. Place data comes from `data/overture-lekki-vi-places-2026-09-23.1.csv`.

## Results
See the "Prototype evidence" section of the architecture document.
