# NOW system architecture

**Owner:** Tolu. **Status:** Draft v3 by Junior for Isaac and Tolu, 2026-10-14, after review passes 1 (40 findings) and 2 (24 findings) and prototype testing. **Not decided.** Nothing here is in force until the founders lock it. It builds on decision 0008 (the tech stack, proposed by Tolu, still waiting for Isaac) and changes parts of it (section 15). This is the "technical design" listed as planned in the [document register](../document-register.md), written early at Isaac's request. **Change control:** Isaac, Tolu or Junior only, via an approved pull request.

**How to read this.** Section 1 is the whole system on one page. Sections 2–4 are the building blocks. Section 5 walks through every main journey step by step. Sections 6–12 cover security, privacy, speed, reliability, cost, scaling and how two people keep it running. Section 13 is what we learned from other apps. Section 14 maps every requirement to a component. Section 15 lists the decisions the founders need to make. Section 16 is the edge-case register. Section 17 is the evidence from the working prototype. Words in *italics* the first time are explained in the glossary (appendix A). Appendix C logs each review pass.

---

## 1. The system on one page

```mermaid
flowchart LR
  subgraph Phone["Phone app (Expo, Android + iOS)"]
    UI[Screens] --> Q[Per-member cache + offline queue]
  end
  subgraph Supa["Supabase, London"]
    API[api functions] --> PG[(Postgres + PostGIS + RLS)]
    AUTH[Auth] --> PG
    EF[Edge Functions: ai-search, share-in, jobs, account, send-email] --> PG
    CRON[Scheduled jobs + queues] --> PG
  end
  subgraph CF["Cloudflare (production account)"]
    EDGE[edge Worker: guest and shared reads, cached, rate-limited] --> API
    IMG[img Worker] --> R2[(R2 photo bucket, EU)]
    WEB[Public pages: share, invite, delete-account, legal]
    ADM[Admin console behind Cloudflare Access]
  end
  BK[(Backup account: separate Cloudflare login, locked bucket)]
  Q -->|members: HTTPS| API
  Q -->|guests and pins| EDGE
  Q -->|sign-in| AUTH
  Q -->|AI search, share-in| EF
  Q -->|upload + view photos| IMG
  Q -->|map tiles, direct| OFM[OpenFreeMap]
  EF -->|question only| ANT[Anthropic Haiku 5.5]
  EF -->|caption lookup| TT[TikTok oEmbed]
  EF -->|push| EXPO[Expo Push to FCM/APNs]
  EF -->|sign-in codes| RES[Resend email]
  WEB -->|public data only| EDGE
  ADM -->|staff functions, MFA, logged| API
  PG -.->|weekly encrypted dump| BK
  R2 -.->|weekly copy| BK
```

In plain words:

1. **One phone app** for Android and iOS, built with Expo. It talks to a small set of named server functions, never to database tables directly.
2. **Supabase in London is the core.** Postgres holds all data and is also the *permission engine*: one database rule decides who sees each post (section 7.1), so a bug in the app can't leak a friends-only post.
3. **Derived data never grants access.** Totals, map pins, feed inboxes and caches only list candidates; every post is checked against the rule again when it is read.
4. **Photos live on Cloudflare R2**, behind a small Cloudflare program (a *Worker*) that checks every upload, re-encodes it with all location and time data removed, and serves it from Cloudflare's servers. Photo links are signed only after the permission check, and expire within an hour.
5. **Guests and shared map data go through an `edge` Worker** that caches and rate-limits, so scrapers can't run up the database or the bills.
6. **AI search only turns a question into filters** from our fixed menu. The AI never sees a post or a member.
7. **Nothing reveals the time of a visit:** dates only, posts appear 60–105 minutes later, feeds are ordered by day, and totals change once an hour.
8. **Background jobs run inside Postgres** (scheduled jobs and queues), and a health check alerts the founders if any of them stalls.
9. **Backups sit in a separate account** that a stolen production login can't reach.
10. **No servers of our own.** Everything is a managed service, configured from files in the repo.

---

## 2. Principles

| # | Principle | What it means in practice |
|---|---|---|
| P1 | **Postgres is the source of truth and the permission engine** | Every read of member content passes one visibility rule in the database (NFR-SEC-01). |
| P2 | **Derived data never grants access** | Totals, pins, inboxes, caches and signed links are produced only from data the rule allows, and are re-checked when read. A stale copy can hide something; it can never show something it shouldn't. |
| P3 | **One language, plus SQL** | TypeScript for the app, Edge Functions, Workers and scripts; SQL for the database. |
| P4 | **Managed services, no servers** | No machines to patch, no Kubernetes, no Redis, no separate search engine until a measured trigger says so (section 11). |
| P5 | **A small, versioned API** | The app calls named functions (`api.get_place`, `api.create_post`), never tables. |
| P6 | **Private by construction** | Public surfaces read only the *public projection*: public posts by public, active accounts at live places. |
| P7 | **No clock leaks** | Dates only; random IDs; no time-ordered numbers in responses; batched totals; delayed, jittered publishing. |
| P8 | **Every outside service has an off switch and a fallback** | Map tiles fail → list view. AI fails → keyword search. Share-in fails → pick the place by hand. Push fails → in-app inbox. |
| P9 | **Data-light by default** | Small photos, compact responses, caching on the phone, no autoplay (NFR-PERF-03 to 06). |
| P10 | **Scale by triggers, not guesses** | Each part names the number that tells us to upgrade it (section 11). |
| P11 | **Everything as code; vendor logins are production** | Schema, rules, functions, Workers and settings deploy from the repo. Every vendor console is protected like production: multi-factor sign-in, no shared logins. |
| P12 | **Every "can't see" test has a "can see" twin** | A rule that hides too much passes every negative test; the prototype caught exactly this (section 17). |

---

## 3. Architecture decisions (proposed)

"Changes 0008" means it differs from Tolu's proposal in decision 0008. "Pass 1" marks a decision changed after review pass 1.

| ID | Decision | Rejected | Why |
|---|---|---|---|
| AD-01 | Supabase (Postgres, PostGIS, RLS, Auth) in London as the core | Firebase; our own API server | As in 0008. Complex audience rules become database rules the app can't bypass. |
| AD-02 | **The app calls only functions in an `api` schema; tables live in a schema the API doesn't expose** | Letting the app query tables directly | Old app versions keep working when tables change; validation and limits sit in one place; RLS stays on every table as a second wall. |
| AD-03 | **Write-path model** (pass 1, tightened in pass 2): reads run with the caller's rights (*security invoker*), so RLS applies. Writes that touch only the caller's own rows do too; writes with wider effects (follow, block, publish) are owner-mode functions that take the caller's identity only from `auth.uid()`. Side effects on other people's rows happen in owner-mode triggers and helpers in the unexposed `private` schema, each with `search_path = ''`. **API roles can run only wrapper functions that decide for `auth.uid()`; helpers that accept any member ID are owner-only** (so even a mistaken exposure can't turn them into "are these two friends?" or "is X blocked?" oracles). Nobody gets execute rights by default; CI checks every callable function against an allowlist. | Owner-mode API functions that check permissions by hand | One permission rule set, tested once; no member-callable function writes another member's rows or answers questions about other members. |
| AD-04 | **Photos on Cloudflare R2 behind an `img` Worker, re-encoded with Cloudflare Images; links signed by Postgres after the visibility check, valid 30–60 minutes** (changes 0008; pass 1) | Supabase Storage with its image transformations | About 10x cheaper per processed photo ($0.50 vs $5 per 1,000), no download fees, cache-friendly signed links. Supabase's signed links can't share a cache between viewers. |
| AD-05 | **Uploads use tickets**: Postgres issues a short-lived signed ticket per photo; the Worker checks it; no database key in the Worker | Worker with a database service key | If the Worker leaks, nobody gets database access. |
| AD-06 | Background work runs on Supabase Cron and Supabase Queues inside Postgres | A separate job server or Redis | Nothing extra to run. |
| AD-07 | Edge Functions pinned to London (`x-region: eu-west-2`) | Default routing (nearest the member) | They talk to the database several times per request. |
| AD-08 | **AI search = the AI picks filters from our menu; Postgres finds results** (changes 0008) | The AI reads candidate posts and picks IDs | No post text leaves our database: no prompt injection from posts, no member data to a US vendor, cheaper, cacheable. |
| AD-09 | **AI provider: Claude Haiku 5.5, thinking switched off, structured output** | Jev; GPT-5 nano; Gemini Flash-Lite; small open models | Section 4.7. |
| AD-10 | Keyword search with Postgres full-text and trigram matching; meaning-based search only on a trigger | A search service | Our data is small; one database is simpler. |
| AD-11 | **Map pins per map tile, shared by everyone, carrying nothing attributable** (pass 1): place, category and anonymous totals only. The preview photo is chosen per viewer when a pin is tapped. When read, a pin is shown only if the place still has a live public post by an active public account, so a member going private drops their pin at once (pass 2). | Pins with a "best photo"; trusting the hourly copy for pin eligibility | Shared data can't respect blocks or a member going private; per-viewer reads can. |
| AD-12 | **Place totals precomputed hourly** (pass 1) for every place with activity, at a fixed minute; taps, saves and "Did you go?" ratings count only once they are an hour old; a post's rating counts only once the post is live; no refresh time is ever exposed | Live counts; refreshing only changed places | Fast reads, and counts can't be watched to time a visit. |
| AD-13 | A separate **`ratings` table**: one active verdict per member per place, counted only while its source exists | Verdict only on the post | Lets FR-POST-11 live with FR-POST-02 and lets "Did you go?" rate without a post. |
| AD-14 | **List and pick audiences are snapshots taken when the post is published** (pass 1: at publish, not at creation); removals take effect at once | Live lists (adding someone later reveals old posts) | Safer default. Needs a founder's OK (EC-01). |
| AD-15 | Analytics events in our own database: facts from the server, interface events from the phone (pass 1). Events carry `analytics_id = HMAC(member, analytics key)`, never the member ID; the key is deleted on the beta data-deletion date, which unlinks every event (NFR-PRIV-07). Share-page opens are counted by the `edge` Worker with no identity (pass 2) | PostHog, Firebase Analytics | No new vendor for 60 testers; server facts can't be lost or faked. |
| AD-16 | Crash and error reports: Sentry (EU region), personal data scrubbed (pass 1 settings) | No crash reporting | NFR-REL-04. Plan choice in section 15. |
| AD-17 | Push: Expo Push Service with enhanced security on; generic lock-screen text; details fetched after a permission check | Direct FCM/APNs | Free, one API (FR-NOT-03, NFR-SEC-18). |
| AD-18 | **Staff functions require multi-factor sign-in and a recent sign-in, from separate staff logins** (pass 1); the admin console is the app's admin screens built for web, behind Cloudflare Access | Staff power on personal accounts; Access as the only lock | A stolen phone session can't reach staff functions; Access only hides the console, it doesn't guard the database. |
| AD-19 | Public pages on Cloudflare Pages, built from the public projection, cached 5 minutes | Vercel free plan | As in 0008. |
| AD-20 | **Backups: Supabase daily (7 days) plus a weekly encrypted copy of the database and a mirror of the photos in a separate Cloudflare account with a 30-day bucket lock** (pass 1). The photo mirror applies deletions from the revocation log once each object's lock ends, so deleted members' photos don't live on; the copy runs from the production side, not from GitHub; Tolu gets sealed emergency access (pass 2) | Supabase backups only; copies in the same account | Deleting a project deletes its backups; one stolen Cloudflare login must not wipe photos and backups together. |
| AD-21 | Sessions: Supabase Auth; every API call checks the session still exists; sessions end after 30 days unused or 180 days at most (pass 1) | Token expiry alone; sessions that never end | "Log out of all devices", bans and lost phones take effect. |
| AD-22 | Feature switches and the minimum app version in `app_config`, checked by the app and the server | A paid flag service | NFR-MAINT-01, enforced on the server. |
| AD-23 | **No over-the-air updates to production builds** (pass 1). Store and TestFlight/Play-testing releases only; EAS Update only for internal development builds. Enforced: the production build profile turns updates off, and CI fails a production build that has them on (pass 2) | Unsigned EAS Update in production | A phished Expo login could push code into every member's app; code signing needs EAS's $199 plan. |
| AD-24 | One repository for app, database, functions, Workers and docs | Separate repos | One pull request changes database and app together. |
| AD-25 | **Following feed from a per-member inbox** (`feed_items`), written when a post publishes (pass 1, from the prototype) | Building the feed on every read | 22 ms instead of 1.6 s for a member following 762 people (section 17). The inbox lists candidates only. |
| AD-26 | **Friendship and public-ness are computed when read, never stored** (pass 1, from the prototype) | A `friendships` table and an `is_public_effective` column kept in step by triggers | Removes race conditions and missed update paths; the trigger version also failed bulk operations by exhausting the lock table. |
| AD-27 | **Guest reads and shared reads go through the `edge` Worker** (pass 1): cached, rate-limited, and the only caller allowed to run guest functions | Guests calling Supabase directly with the public key | A scraper can't exhaust quotas (with the spend cap on, that would switch the API off until the next month); members' IP addresses don't reach Supabase's logs. |
| AD-28 | **No clock in the order** (pass 1): posts are ordered by Lagos date, then by a random rank within the day; cursors are encrypted with OpenPGP symmetric encryption, which adds a random key and an integrity check, so a cursor reveals nothing and a changed one is refused (pass 2); all IDs are random (UUID v4) | A global sequence number in cursors | A sequence number works as a clock and recovers posting times (RV1-04). |
| AD-29 | **One visibility function** (`private.can_view`) used by the RLS policy and by the photo signer (pass 1) | Separate checks | They can't drift apart; the prototype checks they agree on every post. |

---

## 4. Components

### 4.1 Phone app (C-01)
- **Expo (React Native), TypeScript,** Expo Router. SDK version set at project setup; Expo SDK 55 and later run only on React Native's "New Architecture" (NFR-COMP-03 open).
- **Server data:** TanStack Query, persisted to the phone so the map and recent places show instantly (NFR-PERF-06, NFR-REL-05).
- **Shared phones** (pass 1, EC-61): every local store is keyed by member: the persisted cache (`now-cache-<member>`), the photo cache keys, the offline posting queue and the encrypted session. **At sign-out** the member's cache and the image cache are wiped (pass 2); only their unsent queue stays, and the next person sees only "1 unsent post from another account". `create_post` takes the member the phone thinks is posting and rejects a mismatch. The guest cache is separate and holds public data only.
- **Map:** MapLibre React Native with OpenFreeMap tiles; pins as one GeoJSON source with a symbol layer and built-in clustering. Base-map shop labels hidden; OpenStreetMap, OpenMapTiles and Overture attribution visible (NFR-LEG-01).
- **Photos:** `expo-image`, disk cache keyed by photo ID and size (prefixed by member); FlashList for long lists.
- **Posting queue:** post and photos saved on the phone first, uploaded with retries; a client-made ID stops duplicates (NFR-REL-01).
- **Sign-in:** native Google and Apple buttons, email codes. Session encrypted with a key in the phone's secure storage (secure storage holds only 2 KB) (NFR-SEC-13).
- **Location:** asked only after an explanation (FR-MAP-02); rounded to about 100 m on the phone; sent only in request bodies, never in addresses (EC-66).
- **Share-in:** `expo-share-intent`.
- **Push:** `expo-notifications`; token registered on sign-in, deleted locally at sign-out even when offline, and re-assigned on the server when another member registers the same token.
- **Crashes:** Sentry with `sendDefaultPii: false`, no session replay, breadcrumbs stripped of query strings and route parameters, IP storage off, a random install ID only (pass 1, RV1-17).
- **Updates:** no over-the-air updates in production builds (AD-23).

### 4.2 Core backend: Supabase project in London (C-02)

**Schemas:**

| Schema | Holds | Reachable from the API? |
|---|---|---|
| `api` | The functions the app calls (section 4.3) | Yes |
| `admin_api` | Staff functions: each requires a staff role, multi-factor sign-in (`aal2`) and a multi-factor check within 12 hours (read from the time of the TOTP step in the token's `amr` claim, not the token's issue time, which renews hourly), and writes the audit log | Yes, but only staff logins pass the checks |
| `app` | All tables | No |
| `private` | Owner-mode helpers, triggers, jobs, signing | No |
| `analytics` | Events and weekly aggregates | No |

**Settings that matter:**
- Exposed schemas: `api` and `admin_api` only. GraphQL and Realtime off. Supabase Storage not used. Maximum 100 rows per response (NFR-SEC-19).
- Default execute rights revoked from `PUBLIC` in every schema; grants listed explicitly (AD-03).
- Extensions (PostGIS, pg_trgm, pgcrypto) live in Supabase's `extensions` schema; functions that use their operators put it on their `search_path` (found in the prototype).
- Session token lifetime 1 hour; refresh-token rotation on; sessions end after 30 days without use or 180 days at most (AD-21).
- Email sign-in codes: 8 digits (Supabase allows 6–10), valid 10 minutes; Cloudflare Turnstile (a free bot check) on code requests; during the beta, the `send-email` hook silently sends nothing to addresses not on the tester list but answers exactly as for a tester, so nobody can test whether an address uses NOW (pass 2; NFR-SEC-12); the invite code is checked in `create_profile` (EC-25, EC-80).
- Auth audit log: either switched off in the database (Supabase keeps its own logs) or added to the data map with a 90-day clean-up (RV1-16).
- Spend cap on in the beta, with usage alerts at 50% and 80% (section 15).
- The `pgaudit` extension logs writes by the founders' direct-access roles; logs exported weekly (EC-59).

**Main tables** (extends the [data model](data-model.md); new tables marked ★):

| Table | Key columns | Notes |
|---|---|---|
| `members` | id, username, display_name, photo_id, bio, home_city, is_private, status (active, pending_deletion, banned), is_team, cohort, created_at, username_changed_at | Email stays in `auth.users` |
| `member_private` ★ | member_id, is_18_plus, rules_version, home_area_id, time_zone, interests, strikes, posting_paused_until, rating_restricted_until, legal_hold | Owner and staff only |
| `follows` | follower_id, followed_id, created_at | Friends = both directions exist (AD-26) |
| `follow_requests` | requester_id, target_id, state | |
| `block_pairs` ★ | a_id, b_id, blocker_id | Both orders; only the blocker can read a row |
| `mutes` | member_id, muted_id | |
| `audience_lists`, `audience_list_members` | | Owner only |
| `places` | id, public_id, name, category_id, geom, area_id, source, overture_id, status (live, pending, closed, merged, rejected), merged_into, added_by | `added_by` is never returned by the API |
| `areas` ★ | id, name, synonyms, polygon | |
| `posts` | id (UUID v4), client_id, author_id, place_id, text, pending_text, tags, audience, list_id, status (scheduled, live, held, removed, deleted), publish_at, published_on (Lagos date), day_rank (random), visited_month, comments_off | No sequence numbers; `pending_text` holds an edit waiting for review |
| `post_audience` ★ | post_id, member_id, source_list_id | Snapshot taken at publish (AD-14) |
| `post_photos`, `photos` ★ | | Files in R2 |
| `upload_tickets` ★ | photo_id, owner_id, expires_at, used | |
| `feed_items` ★ | member_id, post_id, author_id, published_on, day_rank | The inbox (AD-25); newest 300 per member kept |
| `ratings` ★ | id, member_id, place_id, verdict, price_bucket, source (post, did_you_go), source_id, status (pending, active, held, superseded, removed), active_from, created_at | One active rating per member per place (partial unique index) |
| `place_stats` ★ | place_id, people_count, post_count, raters, worth_weighted, rater_weight, price_median, top_tags, saves, score, public_pin | No refresh time stored or shown |
| `saves`, `been_here` | member_id, place_id, created_at, counted_from | Count in totals only after 1 hour |
| `likes`, `comments` | | Comments have `pending_text` too |
| `ranking_comparisons` | | Owner only (FR-POST-10) |
| `notifications`, `notification_prefs`, `push_tokens` | | |
| `reports`, `moderation_items`, `moderation_actions`, `legal_requests` | | Staff only |
| `revocation_log` ★ | kind, ids, at | Append-only, no content. Every event that takes access away: post deletion or audience narrowing, photo removal, account deletion, purge or ban, block, going private, unfollow or removed follower, list removal or deletion. Copied off-site hourly; replayed in time order after a restore (pass 2, EC-63) |
| `abuse_signals` ★ | member_id, kind, value_hmac, created_at | Keyed hashes; retention per NFR-PRIV-09 |
| `rate_buckets` ★ | member_id, action, window_start, count | |
| `invites` | code, inviter_id, expires_at, revoked, used_by | |
| `app_config` ★ | key, value | Switches, limits, minimum version, word-list version |
| `search_terms` ★ | term, maps_to | Shared by keyword search and the AI menu |
| `ai_query_cache` ★ | query_hash, menu_version, prompt_version, model, filters | No question text stored |
| `staff`, `audit_log` | | |

### 4.3 The API (C-03)
Every function first checks the session still exists (the token's `session_id`), the member is active and has accepted the community rules.

| Group | Functions (examples) |
|---|---|
| Map | `get_pins_tile(z, x, y, category)` (shared, via the edge Worker), `get_follow_pins(bbox)`, `get_weekend_strip(lat, lng)` |
| Places | `get_place(public_id)`, `get_place_preview(place)` (per viewer), `get_place_posts(place, order, cursor)`, `add_place(...)` |
| Posts | `request_photo_uploads(count)`, `create_post(acting_member, ...)`, `update_post`, `delete_post`, `get_post` |
| Social | `follow`, `unfollow`, `respond_request`, `remove_follower`, `block`, `unblock`, `mute` |
| Lists | `create_list`, `rename_list`, `set_list_members`, `delete_list` |
| Feed | `get_following_feed(cursor)`, `get_near_feed(lat, lng, cursor)` |
| Saves | `save_place`, `unsave_place`, `mark_been_here`, `answer_did_you_go` |
| Search | `search(text, lat, lng)`; AI search calls `search_with_filters(...)` |
| Profile | `create_profile(username, dob, invite_code, rules_version)`, `update_profile`, `get_profile`, `set_private` |
| Settings | `get_settings`, `set_notification_prefs`, `request_account_deletion`, `restore_account`, `add_backup_sign_in` |
| Reports | `report(target_type, target_id, reason, note)` |
| Config | `get_app_config()` |
| Analytics | `log_ui_events(batch)` (interface events only; capped) |

**Rules for every function:**
- Inputs validated; page sizes capped.
- Others' content carries dates, never times (FR-POST-08); no sequence numbers or time-ordered IDs (AD-28).
- Cursors are encrypted (AES with a key in Supabase Vault) and padded at random.
- Anything a block hides returns exactly what "not found" returns, including follow, request and profile calls: a block, an unknown member and an inactive member all give the same answer (pass 2, tested).
- Anything carrying a member's location is a POST, never a GET (location never in an address, so never in logs). The one exception is the shared pin tile (`z/x/y`), which names a map area, not a person; it goes through the `edge` Worker, whose logs are off for those paths.
- Breaking changes get a new name (`get_place_v2`); the old one stays until no supported app version uses it.

### 4.4 Edge Functions (C-04)
TypeScript, pinned to London, used only where SQL can't do the job. **Every function authenticates its caller** (pass 1, RV1-15): member functions read the member from the token and refuse anonymous callers; none accepts a member ID from the caller; `jobs` accepts only a secret header (kept in Vault for the database and in function secrets), compared in constant time; `send-email` is called by Supabase Auth and verifies its signed webhook (the "Standard Webhooks" signature with the hook secret) and refuses anything else, and it builds links only from our own configured site address, never from addresses in the payload, so it can't be used to send NOW-branded phishing (pass 2).

| Function | Job |
|---|---|
| `ai-search` | Parse a question into filters (section 4.7), run the search as the member |
| `share-in` | TikTok caption lookup and place suggestions (F-13) |
| `send-email` | Supabase Auth's "send email" hook: per-address limits, then Resend (EC-25) |
| `jobs` | Every 30 seconds from Supabase Cron: pushes, photo deletions, Apple token revocations, account purges, founder safety alerts |
| `account` | Data export (FR-SET-02); Apple sign-in token revocation at deletion (EC-28) |
| `health` | Returns an error when any job has stalled (section 4.12) |

### 4.5 Photo service: Cloudflare `img` Worker + R2 (C-05)

```mermaid
sequenceDiagram
  participant A as App
  participant P as Postgres (api)
  participant W as img Worker
  participant R as R2 bucket (EU)
  A->>P: request_photo_uploads(3)
  P-->>A: 3 photo IDs + signed tickets (10 min)
  A->>W: PUT /u/{photo_id} + ticket + JPEG
  W->>W: check ticket, size, file type, dimensions
  W->>R: store incoming/{photo_id} (only if absent)
  W->>W: Cloudflare Images: re-encode WebP 1080 px and 400 px, metadata none
  W->>R: store p/{photo_id}/l and s, delete incoming
  W-->>A: receipt (signed)
  A->>P: create_post(..., photos with receipts)
  P->>P: verify receipts, owner, 1-5 photos
```

- **Phone first:** shrink to 1,440 px, JPEG quality about 0.7 (about 150–250 KB, NFR-PERF-03).
- **Worker checks:** ticket valid, for this photo and member, unused (the Worker writes only if the object doesn't exist yet); under 3 MB; JPEG, PNG or WebP by content; dimensions read first (a free call) and refused above 6,000 px; animation refused (NFR-SEC-11).
- **Re-encode:** WebP at 1,080 px and 400 px; WebP never carries EXIF; `metadata: none` set anyway; rotation applied first; original deleted (NFR-PRIV-08).
- **Serving:** `https://img.<domain>/v1/{photo_id}/{s|l}?e=…&k=…&s=…`. Postgres signs only after `private.can_view` passes for the post that holds the photo (AD-29). The Worker checks signature and expiry, then serves from the Cloudflare cache (keyed by photo, not signature, 10 minutes) or R2.
- **One expiry rule for every photo** (pass 1, RV1-08): valid until the end of the next 30-minute window, 30–60 minutes. Every viewer in a window gets the same link, so caches still work. The phone's cache is keyed by photo, so renewed links don't download again.
- **Takedown:** delete from R2, then purge the edge cache entry through Cloudflare's purge API (whether a Worker's cache entries can be purged by address is checked in the spike, EC-65); an optional list of revoked photo IDs checked by the Worker (founders, EC-21).
- **Buckets:** created with the EU jurisdiction (data stays in the EU; can't be changed later): photos, plus a separate **quarantine** bucket for illegal images whose key is held offline by Isaac, locked for the period the lawyer sets (EC-48).

### 4.6 Public web (C-06)
**The `edge` Worker's rules** (pass 2, RV2-12), written down and tested because everything else relies on them:
- It strips `Authorization` headers and cookies, and calls Supabase only as a guest with its secret header; it never forwards a member's identity.
- It caches only an allowlist of guest functions; it never caches a request that arrived with a token, or a response marked private.
- Rate limits apply to cache misses only, sized for carrier NAT (many phones share one address).
- Its logs are off, or have addresses redacted, for the tile and search paths.
- Two secrets are accepted during a rotation.

Cloudflare Pages, reading through the `edge` Worker (public projection only):
- `/p/{public_id}`: shared place page (FR-SHR-01). Public posts from public, active accounts at live places; totals from 3 people. Open Graph preview for WhatsApp. Nothing about the sharer. Cached 5 minutes.
- `/i/{code}`: invite page: how to join the beta. iPhone: the public TestFlight link. Android: the page collects the tester's Google Play email, which a founder adds to the Google Group linked to the closed test (Play testing tracks admit listed emails only; RV1-33). The invite code to enter in the app.
- `account.<domain>/delete` (pass 1, RV1-12; own subdomain in pass 2): **the visitor must sign in** with Google, Apple or an email code (Supabase Auth on the web) and then confirm; the page calls `request_account_deletion` as that member and signs out straight away. Rate-limited, strict content security policy, and on a different subdomain from the share pages, so a script hidden in member text on a share page can't reach the session. Nobody can delete someone else's account by typing their email.
- `/.well-known/apple-app-site-association` and `/.well-known/assetlinks.json`: shared links open the app.
- Privacy notice, terms and community rules.

### 4.7 AI search (C-07)

```mermaid
sequenceDiagram
  participant A as App
  participant E as ai-search (London)
  participant P as Postgres
  participant H as Haiku 5.5
  A->>E: "cheap rooftop in Lekki this Saturday" (member token)
  E->>P: check switch, member's daily cap, cache(hash)
  alt cache hit
    P-->>E: filters
  else cache miss
    E->>H: question + menu (no posts, no member)
    H-->>E: JSON filters (enums only)
    E->>E: drop anything not on the menu
    E->>P: save hash -> filters
  end
  E->>P: search_with_filters(filters) as the member
  P-->>E: places (RLS applied)
  E-->>A: places + chips + "we don't know opening hours"
```

- **What the AI receives:** the question and the menu (areas, categories, tags, price buckets, verdict). The question can contain names; Anthropic keeps API inputs up to 30 days (in the data map).
- **What it returns** (structured output, enums only): `areas[]`, `categories[]`, `max_price_bucket`, `tags[]`, `worth_it_only`, `keywords[]` (at most 5, 30 characters each), `unsupported[]` (opening hours, date, group size and so on, so the app can say what NOW doesn't know). The server keeps only values on the menu (tested, section 17).
- **Request settings** (pass 1, RV1-32): `claude-haiku-5-5`; `thinking: {type: "disabled"}` sent explicitly (Haiku 5.5 thinks by default); effort low; no `temperature`, `top_p` or `top_k` (any non-default value is refused); a 3-second timeout; a refusal handled like an error.
- **Cache key:** hash of the normalised question + menu version + prompt version + model.
- **Fallbacks:** keyword search runs at the same moment and stays on screen if the AI times out, errors or refuses.
- **Limits:** per member per day (NFR-AI-02; start at 30); a global daily budget (start at $5); Anthropic's own spend limit.
- **The switch:** `app_config.ai_search_enabled`, checked by the server (NFR-MAINT-01, NFR-AI-05). A CI check sends one real request in the production shape, so a broken request can't silently leave AI search off.
- **Beta scope:** public projection only (NFR-AI-03); after the beta, the member's full permissions (FR-SRCH-02).
- **Cost:** about $0.00015 per new question; under $1 a month for 60 testers.
- **Provider choice (AD-09):**

| Option | Price per 1M tokens (in/out) | Fit | Verdict |
|---|---|---|---|
| Claude Haiku 5.5 | $0.10 / $0.50 | Structured output with enums; strong on Nigerian English; existing Anthropic account; no training on API data | **Chosen** |
| Jev (TypeSafe AI) | $0.042 / free | One typed choice per call (we need 4–6 fields); early access; changing rate limits; no published service promise; retention unclear | Not now; revisit when generally available with a data processing agreement |
| GPT-5 nano | $0.05 / $0.40 | Comparable | Adds a vendor for no real saving |
| Gemini 2.5 Flash-Lite | $0.10 / $0.40 | Comparable; EU processing on Google Cloud | Adds a vendor |
| Small open models | Low or free | Weaker on Nigerian English and Pidgin | Later, for embeddings only |

### 4.8 Background jobs (C-08)

| Job | Schedule | What it does |
|---|---|---|
| `publish_due_posts` | every minute | Each due post goes through **the one publish step** (`publish_post`): Lagos date, random day rank, list snapshot from the list's current members who are still friends (AD-14), picks trimmed to current friends, rating activated, inbox rows for every follower (inbox rows are only candidates; via a queue for accounts with over 1,000 followers), "posted near you" queued for allowed people (FR-POST-07, FR-NOT-04). **Each post is published on its own** (pass 2): one that fails, for example because its list was deleted during the wait, is held with the reason and its author is told, and the rest still publish. A database trigger refuses any other way of making a post live (EC-76) |
| `refresh_place_stats` | hourly at :05, every place with activity in 90 days; nightly for all | Totals, pin eligibility, scores (AD-12) |
| `burst_check` | every 10 minutes | Burst rules on ratings, saves, likes and "Been here" (F-17); flag mode in the private beta, hold mode before public launch (FR-POST-17) |
| `jobs` Edge Function | every 30 seconds | Drains queues: pushes, safety alerts, photo deletions, Apple revocations |
| `push_receipts` | every 15 minutes | Removes dead push tokens |
| `did_you_go` | daily 18:00 Lagos time, spread over an hour | Prompts for saves 3–5 days old (FR-SAVE-03) |
| `purge_deleted_accounts` | daily | Deletes accounts 30 days after the request unless restored or on legal hold (FR-SET-03) |
| `cleanup` | daily | Unused upload tickets and files, expired invites, old rate buckets, abuse signals past retention (NFR-PRIV-09), analytics past 13 months, inboxes beyond 300 items, logins with no profile after 7 days |
| `consistency_check` | nightly | Lists contain only friends; no snapshot row between non-friends; inbox rows only for followers. It deletes any stale row it finds, logs it and alerts (it should find none) |
| `revocation_log_export` | hourly | Copies new revocation-log rows to the backup account |
| `beta_end_cleanup` | once, on the date in the beta plan | Deletes tester data that isn't moving to the public app (NFR-PRIV-07) |
| `weekly_report` | Mondays | The six beta measures (FR-TEAM-02) |

Bulk operations (imports, restores) run in a **bulk mode** that per-row triggers honour only in that bulk session and never in a member's or guest's session (tested: a member who sets the flag still triggers the clean-up), then rebuild derived data in one set-based step and run `consistency_check`. Switching triggers off for the table would switch them off for every member at the same time (pass 2, RV2-13). For larger jobs, the app's read-only switch is turned on first.

### 4.9 Notifications (C-09)
- A notification is a row first (the in-app inbox is the source of truth), then a push through Expo with **enhanced push security on**, so a leaked push token can't be used to send fake NOW notifications (RV1-35).
- Push text is generic: no place names, post text or list names (FR-NOT-03). The push carries only the notification ID; the app fetches details through a permission check (NFR-SEC-18).
- Each type can be switched off (FR-NOT-02). Quiet hours 22:00–08:00 in the member's own time zone (default Lagos) except security messages. At most one "posted near you" a day.
- "Near you" uses the member's optional home area, never live location (EC-14).
- **Safety alerts to the founders** (pass 1, RV1-26): a report in a safety category (threat, home address, child safety, illegal image, stalking) pushes and emails both founders at once.
- Tecno and Infinix battery savers can delay pushes; high priority is used for visible notifications (EC-17).

### 4.10 Email (C-10)
- Sign-in codes go through the `send-email` hook to Resend, from a domain we control (SPF, DKIM), also registered with Apple's Private Email Relay so "Hide My Email" members get our emails.
- Free plan: 3,000 a month, 100 a day. Turnstile, the tester-list hook, 8-digit codes and per-address limits protect it in the beta; **Resend Pro ($20) before any public sign-ups** (RV1-11).
- Bounce rate watched; a spike is an incident.

### 4.11 Admin console (C-11)
- The app's admin screens built for the web, at `admin.<domain>`, behind Cloudflare Access (free up to 50 users).
- **Access hides the console; it does not guard the database.** The guard is in the database: every `admin_api` function requires a staff role, multi-factor sign-in (`aal2`) and a sign-in within 12 hours, and writes `audit_log` (NFR-SEC-07, NFR-SEC-09, NFR-SEC-17).
- **Separate staff logins** (founders decide, RV1-05): staff accounts that can't post or follow, so no phone carries staff power.
- Strict content security policy; member text shown as plain text only (a script hidden in a post can't run in the console).
- Moderators see only held or reported items. Looking up a member's email is founders-only, logged with a reason.
- Queues: safety, photo complaints, held posts and comments (including held edits), reports, under-18 reports, new places, bursts with the testers' invite groups (flagged within a day in the beta; FR-MOD-03, FR-TEAM-04; [moderation playbook](../operations/moderation-playbook.md)).
- Clearing a held post sends it through the same publish step as the scheduler (date, rank, snapshot, inbox, notifications), never a bare status change (EC-76).

### 4.12 Monitoring (C-12)
- **`health` fails** (so the uptime monitor alerts both founders) when (pass 1, RV1-13):
  - the oldest due, unheld post is more than 5 minutes late, or any post failed to publish in the last hour (a held-on-failure post is a moderation item, but a pattern of failures is a bug, so it also alerts);
  - any queue's oldest message is over 10 minutes old or has been read over 5 times;
  - the scheduler's run log shows failures in the last hour, or any job's last success is older than twice its interval (a job that silently stopped running, pass 2);
  - an account is past day 30 and not purged;
  - database disk passes 80%.
- **Quota alerts** at 50% and 80% of Supabase egress, Edge Function calls and disk; Cloudflare billing alerts; Anthropic and Resend limits (NFR-COST-02).
- **Sentry** (EU region) for the app, Edge Functions and Workers, with the scrubbing settings in section 4.1.
- **Supabase logs** (kept 7 days on Pro); slow-query report; Supabase's security advisor fails CI on findings such as an owner-mode function without a fixed `search_path`.

### 4.13 Delivery and environments (C-13)

| Environment | Database | Photos and pages | App |
|---|---|---|---|
| Development | Local Supabase (Docker) or a free dev project | `wrangler dev` | Expo development build (EAS Update allowed here) |
| Staging | Free Supabase project in a separate organisation | Staging Workers and buckets | Internal preview builds |
| Production | Supabase Pro, London | Production Workers and EU buckets | Store, TestFlight and Play-testing builds only |

- **CI on every pull request:** type checks, lint, unit tests, database tests including the access-control suite and its positive twins, the callable-function allowlist, Supabase advisors, dependency scan (Dependabot and `npm audit`, critical findings block, NFR-SEC-08), secret scan.
- **GitHub hardening** (pass 1, RV1-06): actions pinned by commit hash; no `pull_request_target`; production deploys only from `main` through a protected environment that needs the other founder's approval; the backup secret only in a scheduled workflow on `main`.
- **Database changes** follow "expand, then contract".
- **Secrets:** GitHub environment secrets, Supabase function secrets and Vault, Cloudflare Worker secrets, EAS secrets, a password manager; none in the repo (NFR-SEC-03).

### 4.14 Place data pipeline (C-14)
1. DuckDB SQL extracts Overture places for the area.
2. In-scope categories and a minimum confidence only; Overture categories mapped to NOW's chips.
3. Load into staging; match by Overture ID, then by name similarity and distance (under 50 m). **Pending member-added places are never touched by an import** (pass 1).
4. Duplicates merge into one place through a merge procedure: posts move to the surviving place; per member, duplicate ratings, saves and "Been here" taps are merged, keeping the newest; the old ID points to the new one, resolved by an owner-mode lookup so old links still work (EC-37).
5. **A place that closes keeps its posts:** closed places stay visible with a "Closed" label and their totals, but are never pins (pass 2; tested: in the first version, members' posts vanished when a venue closed).
6. Licence re-checked each release; attribution in the app (FR-PLC-01, NFR-LEG-01).

---

## 5. Key journeys, step by step

"DB" means the database enforces it, so the app can't skip it.

### F-01 First open as a guest (FR-AUTH-01, FR-AUTH-12, FR-MAP-01 to 09)
1. The very first open shows one welcome screen (FR-AUTH-12, decided by Tolu); Explore goes straight to the map as a guest. After that, the cached map from last time shows at once, then refreshes (NFR-PERF-01).
2. Location: explanation first, then the phone's prompt; "no" opens the area picker (FR-MAP-02).
3. Pins come from the `edge` Worker per tile, cached 60 seconds (FR-MAP-03, FR-MAP-10). Tapping a pin shows the card at once from the pin data; the photo arrives through `get_place_preview` (NFR-PERF-02).
4. If tiles fail, the list view opens with the same results (NFR-REL-06).

### F-02 Sign-up and sign-in (FR-AUTH-02 to 11, FR-PROF-01 to 04)
1. Google, Apple or an 8-digit email code (Turnstile on code requests; in the beta, codes go only to addresses on the tester list, with the same answer either way).
2. `create_profile` (DB): username rules and reserved words (FR-PROF-01, FR-PROF-10); date of birth checked and thrown away, only "18 or over" kept (FR-AUTH-07); a refusal is remembered on the login for 30 days so it can't simply be retried (founders, EC-62); rules version recorded (FR-AUTH-10); invite code in the beta.
3. A login without a profile can do nothing and is deleted after 7 days.
4. The guest's interrupted action completes (FR-AUTH-02). Same response whether an email exists or not (NFR-SEC-12).
5. **Recovery** (FR-AUTH-11): after the first week, the app suggests "Add a backup sign-in" (Supabase identity linking). **Support never hands over an account without proof** (pass 2): only through a linked sign-in method or the original provider; otherwise the person starts a new account, as on Instagram. Silence from the owner is never proof (EC-64; founders may add a 30-day cooling-off route for long-inactive accounts, with notice in the app and by email).

### F-03 Posting (FR-POST-01 to 09, 11, 15; FR-AUD-01 to 07)
1. Pick the place (nearby or search) or add one (F-18).
2. Photos uploaded with tickets (section 4.5). Verdict, price bucket, tags, text, audience, when it shows.
3. `create_post(acting_member, ...)` (DB): the acting member matches the token (EC-61); rate limit; receipts verified; 1–5 photos; text length; audience valid; past visit within 3 months (FR-POST-15).
4. **Rating:** a rating in the last 30 days, **pending ones included** (pass 2), is reused and its verdict is shown locked ("You rated this 12 days ago"); otherwise a new rating is created as **pending**, and becomes active only when the post goes live (AD-12, EC-08). Counting pending ratings stops two ratings for one place colliding at publish.
5. **Risky words** (DB trigger on every text write, pass 1): a new post is held; an edit to a live post keeps the old text live and holds the edit (FR-POST-06, EC-60).
6. Status `scheduled`. **Default:** shows at a random time 60–90 minutes after posting, at the next quarter-hour, so 60–105 minutes (founders, EC-18). **"Post now":** shows within a minute; the app warns that people may then know the member is there.
7. Until it is live, the post appears nowhere except to its author (FR-POST-07). Edits to the audience during the wait apply, because the snapshot is taken at publish.

### F-04 Publishing (FR-POST-07, FR-NOT-04)
Every minute, due posts that aren't held go live: Lagos date and random day rank; the audience snapshot for lists and picks; the rating activated; inbox rows for followers allowed to see the post; "posted near you" queued for allowed people. Nothing else changes until the next hourly totals refresh.

### F-05 Following and friends (FR-SOC-01 to 05, 10, 11)
- `follow`, `unfollow`, `remove_follower`, `respond_request` and `block` each take a lock on the pair for the transaction, so two simultaneous actions by the same two people can't miss each other (AD-26).
- Friends = both follow each other, worked out when read. "@ada followed you back: you're now friends" is sent by `follow` when it sees both directions.
- **Any follow ending** (unfollow, remove follower, block) means the two are no longer friends, so both are removed from each other's lists and every snapshot row between them is deleted, unconditionally; access to friends, list and picked posts ends at once (FR-AUD-04). Re-friending doesn't bring old access back (EC-04), including after a block and unblock (pass 2: the first version skipped the clean-up when a block removed both follows at once; reproduced and fixed). The unfollower's inbox drops that author.
- A new follow puts the author's newest 20 posts into the follower's inbox.
- Switching to private keeps followers (FR-SOC-05); the member's public posts leave every public surface at once, because public-ness is computed when read (AD-26). Pending requests on going public: founders (EC-46).

### F-06 Block and mute (FR-SOC-06, 07)
- **The rule, restated** (founders, pass 1, RV1-09): a block applies whenever either member is signed in. Public posts stay visible to people who are signed out, as on Instagram, because guests have no identity to block. Following-and-friends §9's block test is reworded to match.
- Block (DB, one transaction): follows both ways removed, `block_pairs` written, the blocked member's comments on the blocker's posts hidden. Every per-viewer read excludes blocked pairs: posts, profiles, search, suggestions, comments, likes, "people you follow went", previews. Shared data (pins) carries nothing attributable. Errors caused by a block look like "not found". Only the blocker can see the block exists.
- **Mute** hides the muted member's posts everywhere for the muter: feeds, the "People I follow" map and "people you follow went" (following-and-friends §6).

### F-07 Lists and picks (FR-AUD-01 to 08)
- Names and members are visible to the owner only. Viewers see "shared with a list", never the name.
- Comments and likes on list and picked posts are visible only to the author and to the person who made them (EC-02).
- **Snapshot at publish.** **Deleting a list ends access** to the posts shared with it for everyone on it (pass 2: the safer default; the app says so when deleting). "Save as list" from a pick saves the picked people who are still friends.
- **Widening a live post** (for example Friends to Public) is stored as a pending audience with its own time; the publish step applies it after the delay unless the member chooses "Post now", and FR-NOT-04 notifications go to the newly allowed people then. The current audience keeps seeing the post meanwhile (pass 2). Narrowing applies at once (EC-67).

### F-08 Place preview and page (FR-PLC-02 to 10, FR-MAP-12)
- **Anonymous totals** from `place_stats`: every post, rating and "Been here" whatever its audience, counted after the delays in AD-12, shown only from 3 different people (FR-PLC-04, FR-MAP-12). Held ratings, banned and deleted accounts left out (FR-POST-16).
- **Photos, posts and "people you follow went"** only from posts the viewer may see (FR-PLC-05, FR-PLC-10). Friends first. The preview photo is picked per viewer (AD-11).
- Team-seeded posts carry "NOW team · visited [date]" (FR-PLC-06).

### F-09 Feeds (FR-FEED-01 to 05, FR-MAP-08)
- **Following:** read from the member's inbox, newest day first, random order within a day; every candidate re-checked by the visibility rule; muted members removed. Older than the newest 300 inbox items: the slower direct query.
- **Near you and "This weekend / Tonight":** public projection, around the rounded location, ranked by weighted likes and recency (F-17); the phone's local day decides "Tonight" or "This weekend".

### F-10 Search (FR-SRCH-01, 02)
- **Keyword:** places (including unpinned Overture places, ranked lower), areas and usernames, with typo tolerance; blocked pairs excluded for members; `search_terms` maps slang ("the island", "chop", "turn up"). Guests search through the `edge` Worker.
- **AI** (members only): section 4.7.

### F-11 Save, Been here, "Did you go?" (FR-SAVE-01 to 03, FR-PLC-08)
Owner-only rows. They count in totals only once an hour old, at the next hourly refresh (AD-12). "Did you go?" asks once per save, 3–5 days later; "yes" records "Been here" and an optional rating (30-day rule applies), counted after an hour.

### F-12 Sharing a place out (FR-SHR-01)
`https://<domain>/p/{public_id}`: public data only; opens the app when installed.

### F-13 Sharing in from TikTok and Instagram (FR-SHR-02, NFR-SEC-05, NFR-LEG-02)
1. The app removes tracking parameters from the link (EC-47).
2. **Instagram:** nothing fetched; the member picks the place.
3. **TikTok:** `share-in` checks the host against an allowlist and calls only `https://www.tiktok.com/oembed?url=...`: no redirects, 3-second timeout, 64 KB cap. Short links TikTok can't resolve are refused.
4. Caption words matched against nearby place names; the member decides. Only the cleaned link is stored, privately, with the save.

### F-14 Notifications (FR-NOT-01 to 04)
Section 4.9.

### F-15 Reports and moderation (FR-MOD-01 to 08)
- `report` (DB) creates a moderation item; rate-limited (20 a day per member) and de-duplicated per target. Nothing is removed automatically (T-16), except the optional safety hide below.
- **Optional:** a post reported in a safety category by 2 established accounts (over 14 days old) is hidden pending review; this is temporary, so a person still decides (founders, RV1-26).
- Staff act through `admin_api`: keep, ask for a correction, hide, remove a photo, strike, pause posting 7 days (second strike), restrict rating, ask for an extra check, ban (FR-MOD-04, FR-MOD-08). **Extra check in the beta:** add a second sign-in method, or confirm a fresh email code; phone later.
- A held edit is released by a staff function that marks the text as reviewed, so the risky-word check lets it through, and logs the approval (pass 2; tested: before this fix an approved edit could never go live).
- "I'm in this photo" removes the photo (FR-MOD-02). Illegal images go to the quarantine bucket (EC-48).
- Legal and government requests are logged in `legal_requests` (FR-MOD-05).

### F-16 Account deletion, restore and data export (FR-SET-02, FR-SET-03, FR-AUTH-08)
1. Request in the app or on `/delete-account` after signing in: status `pending_deletion`; everything the member made disappears at once; sessions signed out; push tokens removed; Apple tokens revoked after the member confirms with Apple (EC-28).
2. Signing back in within 30 days offers "Restore".
3. After 30 days (unless on legal hold): the member's rows and photo files are deleted, each deletion written to `revocation_log`; totals recalculate at the next refresh.
4. Backups age out within their retention (EC-30); the photo mirror applies the deletions once each locked copy's lock ends. A restore replays `revocation_log` (EC-63).
5. **Export:** the `account` function builds one JSON file of the member's own data with photo links valid 7 days, at most once a day.

### F-17 Rating and ranking integrity (FR-POST-11 to 13, 16 to 18; FR-MOD-08; FR-MAP-04)
- **One weighting function for every signal** (pass 1, RV1-18): ratings, saves, likes and "Been here" from accounts under 14 days old (or with fewer than 3 places rated) count half; one count per account per place; held signals count nothing. It feeds totals, pin ranking, Near you and the "This weekend" strip (open question E12 decides the exact numbers).
- Weights are worked out at each refresh, so an account that turns 14 days old and has rated 3 places counts fully, earlier ratings included, at the next hourly refresh everywhere (FR-POST-12 as clarified by Tolu for T17; EC-10).
- **Bursts:** more than 5 ratings on one place in 24 hours from young accounts use the global mode: flagged for review in the private beta, held out of totals before public launch (FR-POST-13, EC-78). The multi-signal check (account ages, created close together, shared device or network hashes, shared invite group) acts only when at least two signals agree (FR-POST-17), and also covers saves, likes and "Been here".
- **Flag mode in the private beta** (decided by Tolu, T17 and EC-78): FR-POST-17 coordinated bursts and FR-POST-13 young-account bursts go to the moderation queue for review within a day but stay in totals; hold mode (FR-POST-16) is switched on before public launch. The mode is one global setting in `app_config`, changed only by a founder through a logged staff function, never per account.
- **A rating counts only while its source exists** (pass 1): deleting the post takes its rating out of totals, but the 30-day clock still runs (founders, EC-09). One active rating per member per place, enforced by a partial unique index.
- Moderators see a burst with each tester's beta invite group (FR-TEAM-04: visible to moderators only, never an exemption), so recruited friend groups are cleared quickly (EC-11). Carrier NAT makes the network signal weak (EC-12).

### F-18 Adding places (FR-PLC-01, FR-PLC-07, FR-MOD-06)
- A member-added place is `pending`: visible only to the adder and the adder's friends, never a pin (NFR-SAFE-02).
- **Posts at a pending place** (pass 1, RV1-01): whatever audience the poster chose, only people who can see the place can see the post, and nothing at a pending place is ever public, on profiles, search, Near you or anywhere else. The app tells the poster "Only your friends can see this until NOW checks the place."
- `added_by` is never returned by the API. Staff approve, reject or merge.

### F-19 Beta invites (FR-PROF-08, FR-TEAM-02, FR-TEAM-03)
Install links on the invite page (section 4.6); `create_profile` requires an invite code while `app_config.require_invite` is on; `invites.used_by` gives the referral measure; founding posters and team accounts carry a cohort that every measure leaves out.

---

## 6. Security

### 6.1 Trust boundaries
| Boundary | What protects it |
|---|---|
| Phone → API | HTTPS; the public key is not a secret by design; every function checks the session; one visibility rule; RLS on every table (NFR-SEC-01) |
| Guest → `edge` Worker → API | Rate limits and caching at Cloudflare; guest functions run only when the Worker's secret header is present |
| Phone → photo Worker | Upload tickets and links signed by Postgres after the visibility check; file checks; re-encoding (NFR-SEC-11) |
| Edge Functions → outside services | Caller authenticated first; allowlisted hosts only (NFR-SEC-05); keys in function secrets |
| Staff → database | Separate staff logins, multi-factor sign-in and a recent sign-in checked in every staff function, audit log; Cloudflare Access hides the console (NFR-SEC-07, NFR-SEC-17) |
| Founders → production data | Read-only role by default; write roles logged by `pgaudit`; direct SQL only in an incident, written in the incident log (EC-59) |
| **People → vendor consoles** (pass 1, RV1-06) | Supabase, Cloudflare (both accounts), GitHub, Expo, Apple, Google Play, Anthropic, Resend, Sentry, domain registrar: multi-factor sign-in with an app or hardware key on every one, no shared logins, a separate browser profile per founder, recovery codes kept offline |

### 6.2 Secrets inventory (names only)
| Secret | Stored in | Rotation |
|---|---|---|
| Supabase service key | Supabase function secrets only | On any suspicion |
| Database deploy role | GitHub production environment (approval needed) | Yearly and on staff change |
| Database backup role (read-only) | GitHub scheduled-only environment | Yearly |
| Photo ticket, photo link, receipt and cursor keys | Supabase Vault and the Worker's secrets; two keys active during rotation | Yearly |
| `jobs` caller secret, `edge` Worker secret, `send-email` hook secret | Vault and function or Worker secrets | Yearly |
| Anthropic, Resend, Expo push access keys | Supabase function secrets | Yearly |
| Apple sign-in key, Google client secrets | Supabase Auth settings, function secrets | When the provider requires |
| R2 access keys (bucket-scoped) | Function secrets; the photo mirror's write-only key in the production-side job | Yearly |
| Backup account login and the quarantine bucket key | Isaac, offline; Tolu holds sealed emergency access to the backup account (founders) | Never online |
| Backup encryption key (private half) | Offline with both founders | Never online |

### 6.3 Threat coverage
Every threat in the [threat model](../security/threat-model.md) maps to a control: T-01 to T-05 (section 7.1, AD-02, AD-03, AD-29), T-06 and T-07 (AD-08), T-08 (section 4.5), T-09 (F-03, AD-28), T-10 (F-18), T-11 to T-14 (F-02, AD-21, section 4.10), T-15 (F-17), T-16 (F-15), T-17 (FR-SOC-10 limits), T-18 (section 4.5), T-19 (F-13), T-20 (AD-27, row caps), T-21 (section 4.11), T-22 (section 6.2), T-23 (section 4.9), T-24 (section 9), T-25 (F-15), T-26 (section 4.7 limits), T-27 (F-02), T-28 (F-15), T-29 (CONTRIBUTING). **Two threats to add** to the threat model when this is locked: a vendor console taken over (section 6.1), and a malicious app update (AD-23).

---

## 7. Privacy

### 7.1 Who sees a post: the rule in the database
`private.can_view(viewer, post)`, used by the RLS policy and the photo signer (AD-29). A post is visible only if:
1. the viewer is its author (any status except deleted); or
2. all of these hold:
   - it is `live`;
   - its author is `active`;
   - neither has blocked the other (for a signed-in viewer);
   - its place is visible to the viewer: live or closed, or pending and the viewer is the adder or the adder's friend;
   - and one of:
     - public, by a public account (also guests, but only at a live or closed place);
     - public, by a private account, and the viewer is an approved follower;
     - for friends, and the two follow each other;
     - for a list or a pick, the viewer is in its snapshot and the two are still friends.

The prototype checks this function against an independent model of [following and friends](../product/following-and-friends.md) §3 on about 1.9 million viewer–post pairs per run, with zero disagreements (section 17). For speed, the place part of the rule is also written inline in the places policy; the property test checks the two copies against the model on every run, so they can't drift (pass 2).

### 7.2 Time
- Posts show a date, never a time (FR-POST-08); feeds order by day, then at random (AD-28); IDs are random; cursors encrypted.
- Posts appear 60–105 minutes after posting by default (founders, EC-18).
- Totals change once an hour at a fixed minute; taps, saves and "Did you go?" ratings count only after an hour (AD-12). A count can't be watched to time a visit to within the hour.
- **Residual risk the founders accept or reduce:** someone comparing a place's anonymous "been" count with the public posts they can see learns that hidden visits happened, though not when or by whom. Rounding counts above 10 to the nearest 5 would blunt this (EC-06).

### 7.3 Location and logs
- Phone location is rounded to about 100 m, sent only in request bodies and never stored (NFR-PRIV-02).
- Map tiles for guests and shared pins come through the `edge` Worker, so members' IP addresses and viewed areas don't land in Supabase's API logs (which keep the address and IP for 7 days).
- Edge Functions never log request bodies. Logs held by Supabase and Cloudflare are listed in the data map.
- Photo location data removed on the phone and again by re-encoding (NFR-PRIV-08). No heat maps, no "busy now" (the Strava lesson, section 13).

### 7.4 Who receives data (for the data map and legal item 24)
| Service | Receives | New in this design? |
|---|---|---|
| Supabase (London) | Everything in the database; API, auth and function logs for 7 days | No (logs: yes) |
| Cloudflare (production account) | Photos (R2 in the EU, Images, Workers), public page and guest API traffic, admin sign-ins; viewers' IP addresses | **Yes: photos, guest traffic, admin** |
| Cloudflare (backup account) | Encrypted database dumps and photo copies | **Yes** |
| OpenFreeMap | Phone's IP address and map area | No |
| Anthropic | Question text only; kept up to 30 days | **Changed: no posts** |
| Resend | Email address and sign-in code | No |
| Expo push service, then Google FCM and Apple APNs | Push token and generic text | **Yes** |
| Google and Apple sign-in | The sign-in exchange | **Yes** |
| TikTok | The TikTok link a member shared (from our server) | **Yes** |
| Sentry (EU) | Crash reports, scrubbed | **Yes** |
| GitHub | Encrypted dumps pass through scheduled Actions | **Yes** |

Data the members give that the map must list: `home_area_id` (optional), time zone, interests.

---

## 8. Speed and data use

| Target | Requirement | How the design meets it |
|---|---|---|
| Map usable in 3 s on a 3–4 GB phone on 4G | NFR-PERF-01 | Cached map and pins from last session first; pins per tile, compact, cached at Cloudflare; symbol layers |
| Preview in 1 s | NFR-PERF-02 | Card text travels with the pin; the photo is a small second request |
| Photo about 200 KB | NFR-PERF-03 | 1,440 px on the phone; 1,080 px and 400 px versions served |
| Session under 10 MB | NFR-PERF-05 | First session about 3–4 MB; later 1–2 MB |
| Feed | (new requirement, section 15) | Inbox: 22–30 ms per page in the prototype, against 1.6–3.5 s for the direct query |
| AI answer | (new requirement, section 15) | Keyword results at once; AI refinement about 1.2–2 s for a new question |

Round trips from Lagos to London take about 100–250 ms on mobile networks (about 50 ms is the physical minimum). Whether Cloudflare serves MTN, Airtel and Glo users from Lagos or from Europe depends on each carrier's routing; the spike checks it (EC-68).

---

## 9. Reliability, backups and incidents
- **Targets:** best effort in the beta; 99.5% a month after launch (NFR-REL-03).
- **Backups** (AD-20): Supabase daily, 7 days. Weekly: `pg_dump | age | upload` streamed (nothing unencrypted on disk) to the backup account, plus a copy of new photos; that bucket is locked for 30 days, so nobody can delete it early, not even us. Restore test before launch (NFR-REL-02; R-33).
- **Restore procedure** (pass 1, RV1-21; widened in pass 2): restore, then replay every `revocation_log` event since the backup time in time order (deletions, audience narrowing, photo removals, bans, blocks, going private, unfollows, removed followers, list removals), then run `consistency_check`, before members are let back in. The log is copied off-site hourly, so a lost database loses at most an hour of it.
- **What each failure does:**

| Fails | Members see | Recovery |
|---|---|---|
| OpenFreeMap tiles | List view, search still work | Wait or switch to Mapbox (paid fallback) |
| Anthropic | Keyword search only | Automatic |
| Resend | Google and Apple sign-in still work | Switch provider in the hook |
| Expo push | In-app notifications still appear | Automatic retries |
| Cloudflare Worker or R2 | Posts load without photos; posting waits in the phone's queue | Automatic; incident if long |
| Supabase | Cached content read-only; posting queues on the phone | Incident runbook "Outage" |
| **A background job stalls** | Posts stay scheduled, pushes or deletions stop | `health` alerts; fix and drain |
| **The `edge` Worker is down or its secret doesn't match** | Map pins, guest browsing and share pages fail; signed-in feeds, posting and search still work | Cloudflare status; rotate with both secrets accepted; the app falls back to the list view |
| **A quota is used up with the spend cap on** | That service stops until the next month | Alerts at 50% and 80%; raise the cap or upgrade |
| **A vendor's USD card payment fails** | The service may be restricted | One USD card for all vendors, both founders as billing contacts (founders, EC-69) |

- **Incidents:** the [incident runbook](../operations/incident-runbook.md). Switches for AI search, share-in, posting, comments, new sign-ups, and a read-only mode.

---

## 10. Cost

Planning figures from public price lists checked on 2026-10-14; not quotes.

| Item | Beta (about 60 testers) | Lagos launch (about 10,000 monthly users, assumed) | 100,000 monthly users (assumed) |
|---|---|---|---|
| Supabase | $25 | $30–75 | $110–250 |
| Cloudflare (Workers Paid, R2, Images; backup account free tier) | $5 | about $10 | about $60 |
| Anthropic | under $1 | $2–5 | $20–50 |
| Resend | $0 | $20 (Pro before public sign-ups) | $20 |
| Expo (builds) | $0 | $0–19 | $19–99 |
| Sentry | $0 (one owner, alerts to both founders) or $26 (Team) | $26 | $26–80 |
| Uptime monitor, domain | about $1 | about $1 | about $1 |
| **Monthly total** | **about $31, or $57 with Sentry Team** | **about $90–155** | **about $195–560** |
| Store fees | Apple $99 a year, Google $25 once | same | same |

No over-the-air updates in production removes the per-user EAS Update charge.

---

## 11. Scaling path: what changes, and when

| Part | Today | Trigger to change | Next step |
|---|---|---|---|
| Database compute | Micro (1 GB) | CPU above 60% for a day, or API p95 above 300 ms | Small, then Medium, then Large |
| Database disk | 8 GB included | 60% used | Archive analytics; raise the spend cap for disk growth |
| Following feed | Inbox written at publish | Accounts with over 10,000 followers | Those accounts' posts are read directly instead of fanned out (hybrid) |
| Pins | Per-tile function, cached 60 s at Cloudflare | Over 20,000 pinned places in a city | Vector map tiles made by PostGIS |
| Search | Postgres full-text and trigram | Misses in the test set, or p95 above 300 ms | pgvector with Supabase's built-in `gte-small` embeddings; a search service only after that |
| Totals | Hourly, every active place | Refresh over 5 minutes | Incremental refresh of changed places, with member-change triggers and a nightly full rebuild |
| Analytics | Table in our database | Over 5 million events a month | PostHog (EU) or an export |
| Moderation | Founders by hand | Over 2 hours a day | Automated photo checks, more moderators |
| Photo checks | Reports and the CSAM scan (EC-49) | Sign-ups open beyond invites | An automated nudity and violence check that holds flagged photos (EC-50) |
| App updates | Store releases | Fixes needed faster than store review | Self-hosted, code-signed update server |
| Region | London | Lawyer's advice, or a Supabase African region | Move the project |

**Why Postgres will last:** OpenAI runs ChatGPT for about 800 million users on one main Postgres server with about 50 read-only copies. Instagram served 14 million users with 3 engineers on Postgres.

---

## 12. Keeping it maintainable with two people

- **Repo layout:**
  ```
  app/            Expo app (screens; admin screens built for web only)
  supabase/       migrations/, functions/, tests/ (SQL tests incl. the access-control suite), seed.sql
  workers/img/    Photo Worker
  workers/edge/   Guest and shared reads
  web/            Cloudflare Pages: share, invite, delete-account, legal
  packages/shared Generated database types, shared validation (zod), constants
  scripts/        Overture import, backups, admin scripts
  docs/           This file and everything else
  ```
- **Types generated from the database** (`supabase gen types`).
- **Tests are the spec:** the access-control suite runs both ways (can't see, and can see), and every hold has a release test (approve an edit, clear a hold, unblock and re-friend); the property test from the prototype runs in CI on every change to a permission rule, with its model written from the product documents, not copied from the schema; every requirement test names its ID.
- **Callable-function allowlist** in CI, so an accidental function in an exposed schema fails the build.
- **Boring choices:** every library maintained, licensed and pinned (CONTRIBUTING §6). New infrastructure needs a decision record.
- **Runbooks** for frequent operations: rotating a key, restoring a backup with deletion replay, banning a network of fake accounts, switching a feature off, adding a moderator, handling an account-recovery request.
- **Bus factor (R-13):** everything lives in the repo; Junior can read and build from it.

---

## 13. Lessons from other apps

| App | What made it work, or fail | What NOW does |
|---|---|---|
| **Instagram (2010–2012)** | 3 engineers, Postgres, "simplicity, minimal operational burden, instrument everything" | One Postgres, managed services, monitoring from day one |
| **Instagram and Twitter feeds** | Writing each post into followers' feeds when it is posted, with a different path for celebrity accounts | The inbox (AD-25), with a hybrid path for huge accounts (section 11) |
| **OpenAI / ChatGPT (2026)** | One main Postgres server plus read copies at 800 million users | Postgres is not our ceiling |
| **TikTok search and Nearby** | Cheap wide retrieval, then ranking; AI models kept out of the per-question path; Nearby ranks by location, topic and recency | AI only picks filters (cached); pins rank by weighted verdicts, activity and recency |
| **Beli** | A private ranked list from head-to-head "better or worse?" taps, inserted like a binary search | FR-POST-10: about log₂(n) taps, private list |
| **Yelp** | Many signals before filtering a review; advertisers get no special treatment | Weighted signals, several before acting, the trust rule (0002) |
| **Strava heat map (2018)** | Aggregated activity revealed military bases and "patterns of life" | No heat maps, no "busy now", hourly totals, thresholds, delays |
| **Snap Map and Zenly** | Location off by default, "Ghost Mode"; Zenly shut down in a cost-cutting round | No live location (NFR-SAFE-01); costs measured (R-11) |
| **Instagram Close Friends, Snapchat private stories** | Replies go privately to the poster | Private reactions on list posts (EC-02) |
| **Facebook and Instagram photo links** | Signed links that expire, cached by photo | Section 4.5 |
| **Foursquare and Overture** | Stable place IDs, change logs, merging duplicates | C-14 |
| **Daily "it's time" pushes (BeReal style)** | Everyone at the same second overloads servers | "Did you go?" spread over an hour |

---

## 14. Requirement coverage

| Requirements | Where | Not designed yet |
|---|---|---|
| FR-AUTH-01 to 12 | F-01, F-02, AD-21, section 4.10, EC-28 | FR-AUTH-09 (phone recovery; no phone in the beta) |
| FR-PROF-01 to 11 | F-02, `members`, `member_private` (interests) | |
| FR-SOC-01 to 11 | F-05, F-06 | FR-SOC-08 suggestions: rules for "followed by people you follow", "posting near you" (public posts only) and "places in common" to write at build time. FR-SOC-09 contacts (Could): deferred; hashed phone numbers can be reversed by trying every number |
| FR-MAP-01 to 12 | C-01 map, F-01, F-08, AD-11, AD-12 | |
| FR-PLC-01 to 10 | F-08, F-18, C-14 | |
| FR-POST-01 to 18 | F-03, F-04, F-17, section 4.5, AD-13 | FR-POST-18 (Launch) |
| FR-AUD-01 to 08 | F-07, AD-14, section 7.1 | |
| FR-SAVE-01 to 03 | F-11 | |
| FR-FEED-01 to 05 | F-09, F-07 | |
| FR-SHR-01, FR-SHR-02 | F-12, F-13, C-06 | |
| FR-SRCH-01, FR-SRCH-02 | F-10, section 4.7 | |
| FR-NOT-01 to 04 | section 4.9, F-04 | |
| FR-MOD-01 to 08 | F-15, F-17, section 4.11 | |
| FR-SET-01 to 03 | F-16, settings functions | |
| FR-TEAM-01 to 04 | F-19, F-17, cohorts and invite groups, weekly report | |
| FR-VEN-01 to 06 | | Later; FR-VEN-06 needs a `venue_claims` table and a rating check |
| NFR-PERF-01 to 06 | Section 8 | |
| NFR-REL-01 to 06 | Sections 4.1, 9 | |
| NFR-SEC-01 to 20 | Section 6, AD-02 to 05, AD-18, AD-21, AD-27 to 29 | |
| NFR-PRIV-01 to 09 | Section 7, F-17, `beta_end_cleanup` (NFR-PRIV-07) | |
| NFR-SAFE-01 to 03 | F-18, section 7 | |
| NFR-USE-01 to 03 | C-01 | Designed with the screens |
| NFR-COMP-01 to 04 | C-01, F-16, EC-28, EC-29 | |
| NFR-AI-01 to 05 | Section 4.7 | NFR-AI-04 needs rewording (section 15) |
| NFR-COST-01, NFR-COST-02 | Sections 4.12, 10 | |
| NFR-MAINT-01 to 03 | AD-22, section 12, AD-15 | |
| NFR-LEG-01 to 03 | C-14, F-13, public pages | |

---

## 15. Decisions this needs from the founders

**A. Changes to decision 0008 and its requirements** (to write into a new decision record and the SRS when locked):
1. Photos on Cloudflare R2 with the `img` Worker (AD-04, AD-05).
2. AI search as a filter picker (AD-08); NFR-AI-04 reworded to "The AI model returns filters from a fixed menu only; the server rejects anything else and shows only database facts"; Anthropic receives question text only.
3. Haiku 5.5 with thinking off; Jev not adopted for now (AD-09).
4. Guest reads through the `edge` Worker (AD-27); no over-the-air updates in production (AD-23); backups in a separate account (AD-20).
5. New vendors for the data map and legal item 24 (section 7.4).
6. Proposed new requirements, numbered when accepted: feed and AI search speed targets; the AI cache rule; search always runs as the member; totals refresh hourly and taps count after an hour; no times, sequence numbers or time-ordered IDs in any response; staff functions require multi-factor sign-in; health alerts for stalled jobs; two new threats (section 6.3).

**B. Product rules the design had to assume** (the design's default in brackets):
- EC-01 lists are snapshots (yes, taken at publish).
- EC-02 private reactions on list posts (yes).
- EC-04 re-friending doesn't restore old access (yes).
- EC-05 taps and saves count after an hour, totals hourly (yes).
- EC-06 accept or round the "been" count (accept in the beta).
- EC-08 a repeat post within 30 days shows the locked earlier verdict (yes).
- EC-09 deleting a post removes its rating from totals (yes).
- EC-78 (Tolu; decided 2026-10-14): FR-POST-13 uses flag mode during the private beta and hold mode before public launch.
- EC-14 "posted near you" by home area (yes).
- EC-18 posts appear 60–105 minutes after posting, ordered by day then at random (yes).
- EC-21 photo links valid 30–60 minutes, and whether to build a revoked list (no list in the beta).
- EC-45 unblocking doesn't restore hidden comments (yes).
- EC-46 pending requests approved automatically on going public (yes).
- EC-50 automated photo checks before open sign-ups (yes).
- EC-62 refused age remembered for 30 days (yes).
- EC-64 account recovery only with proof through a linked sign-in method or the original provider; otherwise a new account (yes); a 30-day cooling-off route for long-inactive accounts (no).
- EC-67 widening a live post goes through the delay again, while the current audience keeps it (yes).
- EC-92 deleting a list ends access to posts shared with it (yes).
- RV1-09 blocks apply when signed in (yes).
- RV1-26 temporary hide after 2 safety reports from established accounts (yes).

**C. Money and accounts:**
- Sentry: free plan with one owner account and alerts to both founders, or Team at $26 (free in the beta).
- Spend cap on in the beta (fail closed), reviewed before launch.
- One USD card for all vendors (EC-69).
- A separate backup Cloudflare account, held by Isaac, with sealed emergency access for Tolu (free).
- Separate staff logins for both founders.

**D. Practical blockers:**
- **A domain** for share links, invites, email and app links, before the first test build (EC-22).
- **Lawyer:** quarantine retention and the reporting route for illegal images (EC-48); hosting and transfers (legal items 12, 24).
- Accept 0008, then this design, in that order.

**E. Documents to update in the same change that locks this design** (pass 2, RV2-24):
- SRS: FR-POST-07 and decision 0006 row 13 say "1 hour"; the default becomes 60–105 minutes if EC-18 is accepted. NFR-AI-04 reworded. The new requirements in A.6.
- Following and friends §9: the block test reworded to "when signed in" (RV1-09); deleting a list ends access (EC-92).
- Beta plan: Android testers join a closed test through a Google Group, not internal testing.
- Data map: Cloudflare (photos, guest traffic, admin, backup account), Expo push, sign-in providers, TikTok, Sentry, GitHub; testers' collected Play emails, `time_zone`, `interests`, `home_area_id`, `feed_items`, `revocation_log`; Supabase and Cloudflare logs.
- Incident runbook: the restore-and-replay step; the `edge` Worker outage row.
- Test strategy: positive twins, release-path tests, the property test.
- Threat model: vendor console takeover and malicious app update (section 6.3).
- Moderation playbook: approving held edits; clearing holds through the publish step.

---

## 16. Edge-case register

Status: **Resolved** (the design handles it; tested where marked ✓), **Founders** (needs a founder's decision; default in section 15), **Spike** (to test in the week-1 spike or build), **Doc** (another document must change), **Lawyer**.

| ID | Area | Edge case | How the design handles it | Status |
|---|---|---|---|---|
| EC-01 | Lists | Adding a friend to a list later: do they see old posts? | Snapshot at publish; removals still revoke at once | Founders |
| EC-02 | Lists | Likes and comments on a list post reveal who else is on the list | Visible only to the author and the writer | Founders |
| EC-03 | Lists | A list's name leaking | Owner-only everywhere ✓ | Resolved |
| EC-04 | Friends | Re-friending restores old picked posts | Snapshot rows deleted when friendship ends ✓ | Founders |
| EC-05 | Totals | "Been here" or a save moves a count instantly | Counted after an hour; hourly refresh at a fixed minute | Founders |
| EC-06 | Totals | Comparing anonymous counts with visible posts reveals hidden visits | Threshold of 3 people, hourly batches; rounding as an option | Founders |
| EC-07 | Docs | FR-PLC-10 vs FR-PLC-04 on counts | Anonymous totals are the exception; FR-PLC-10 to say so | Doc |
| EC-08 | Ratings | Verdict required on every post vs one rating per 30 days | Earlier verdict reused and shown locked | Founders |
| EC-09 | Ratings | Deleting a post: does its verdict still count? Deleting to dodge the 30-day rule | Rating leaves totals; the 30-day clock still runs | Founders |
| EC-10 | Ratings | Half-weight ratings when an account turns 14 days old (T17) | Earlier ratings count in full once the account passes (FR-POST-12, decided by Tolu); weights computed at each hourly refresh | Resolved |
| EC-11 | Ratings | Recruited friend groups look like a burst | Invite group shown to moderators (FR-TEAM-04); flag mode in the beta; no code exemption | Resolved |
| EC-12 | Ratings | Carrier NAT: many phones share one IP | Network signal weak; never acted on alone | Resolved |
| EC-13 | Security | A client could fake the IP header the database reads | Test which header is reliable; drop the signal if none | Spike |
| EC-14 | Notifications | "Posted near you" needs a location we never store | Optional home area | Founders |
| EC-15 | Notifications | Lock-screen text leaks | Generic text | Resolved |
| EC-16 | Notifications | Push after access was lost | Details fetched through a permission check | Resolved |
| EC-17 | Notifications | Tecno and Infinix battery savers | In-app inbox; high priority; test on release builds | Spike |
| EC-18 | Privacy | Posting time recovered from sequence numbers, time-ordered IDs or publish timing | Dates only; random IDs; encrypted cursors; random order within a day ✓; jittered publishing | Founders |
| EC-19 | Privacy | GPS and time in photo metadata | Phone strips; WebP re-encode; original deleted | Spike |
| EC-20 | Security | A booby-trapped image file | Re-encode; type by content; size and dimension caps | Resolved |
| EC-21 | Privacy | A photo link outlives access | 30–60 minutes for every photo ✓; purge on takedown; optional revoked list | Founders |
| EC-22 | Launch | No product domain yet | Choose before the first test build | Founders |
| EC-23 | Launch | Shared links open the browser | `.well-known` files | Resolved |
| EC-24 | Beta | Invites through app-store installs | Invite page with TestFlight link, Play email collection, code | Resolved |
| EC-25 | Email | Code floods exhaust Resend's 100 a day; codes guessed | Turnstile, tester-list hook, 8-digit codes valid 10 minutes, per-address limits, Resend Pro before public sign-ups | Resolved |
| EC-26 | Email | Supabase's default email limit is very low | Raise it after connecting the hook | Resolved |
| EC-27 | Sign-in | Secure storage holds 2 KB | Encrypted session, key in secure storage | Resolved |
| EC-28 | Stores | Apple token revocation at deletion | Re-authorise with Apple, then revoke | Resolved |
| EC-29 | Stores | Google Play web deletion page; abuse of it | `/delete-account` requires signing in | Resolved |
| EC-30 | Backups | Project deletion deletes backups; retention | Locked copies in a separate account; 7 and 30 days | Founders |
| EC-31 | Backups | Photos lost (bug, leaked key, lost account) | Photo mirror in the locked backup account, kept in step with deletions once locks end | Founders |
| EC-32 | Speed | Edge Functions run far from the database | Pinned to London | Resolved |
| EC-33 | AI | Refusal, timeout or error | Keyword results stay | Resolved |
| EC-34 | AI | Costs run away | Caps and budgets | Resolved |
| EC-35 | AI | Output off the menu | Dropped by the server ✓ | Resolved |
| EC-36 | Search | Overture offices and studios | Category filter; unpinned rank lower | Resolved |
| EC-37 | Places | Duplicates and merges | Merge procedure keeps one rating per member | Resolved |
| EC-38 | Safety | A member pins a home | Pending place: adder and friends only ✓ | Resolved |
| EC-39 | Sign-in | Banned member's token still works | Status and session checked on every call | Resolved |
| EC-40 | Privacy | A member goes private while their photo shows elsewhere | Previews chosen per viewer, public-ness computed when read ✓; WhatsApp's own copies can't be recalled | Resolved |
| EC-41 | Privacy | Deleted accounts survive in backups | Up to backup retention; in the privacy notice; replay after restore | Doc |
| EC-42 | Profiles | Username grabbed right after a change | Old usernames held 30 days | Resolved |
| EC-43 | Profiles | "Places been" counts Only-me posts | Counts only posts the viewer can see | Resolved |
| EC-44 | Versions | Old app calls a changed function | New names; minimum version | Resolved |
| EC-45 | Blocks | Hidden comments after unblocking | Stay hidden | Founders |
| EC-46 | Privacy | Pending requests when going public | Approved automatically | Founders |
| EC-47 | Share-in | TikTok tracking IDs | Stripped | Resolved |
| EC-48 | Safety | Illegal images must be kept for the authorities | Separate locked quarantine bucket, key offline | Lawyer |
| EC-49 | Safety | Cloudflare's CSAM scan may not cover Worker responses | Ask Cloudflare; route through the zone cache if not | Spike |
| EC-50 | Safety | R-32 says every photo is checked before it shows | CSAM scan and reports in the beta; automated checks before open sign-ups | Founders |
| EC-51 | Data | Legal hold vs deletion | `legal_hold` stops the purge | Resolved |
| EC-52 | Attack surface | GraphQL and Realtime on by default | Switched off | Resolved |
| EC-53 | Maps | Base-map labels; attribution | Hidden; attribution kept | Resolved |
| EC-54 | Time | "Tonight" vs "This weekend" | Phone's local day | Resolved |
| EC-55 | Posting | Audience edited during the wait | Snapshot at publish, so edits apply | Resolved |
| EC-56 | Push | One phone, several accounts | Token deleted at sign-out, re-assigned on registration | Resolved |
| EC-57 | Comments | Comments switched off after some exist | Hidden, shown again if switched back on | Resolved |
| EC-58 | Moderation | Disguised risky words or false hits | Normalised text, word boundaries, a person decides | Resolved |
| EC-59 | Insider | Founders' direct SQL not logged | Read-only default; `pgaudit` on write roles; incident log | Resolved |
| EC-60 | Moderation | An edit adds risky words to a live post; an approved edit must then be releasable | Old text stays live and the edit is held ✓; a staff approval releases it and is logged ✓ | Resolved |
| EC-61 | Privacy | Shared phones: cached data, queued posts and photos cross between members | Per-member stores, wipe on member change, acting-member check | Resolved |
| EC-62 | Safety | An under-18 retries the age gate | Refusal remembered 30 days on the login | Founders |
| EC-63 | Data | A restore brings back deleted data and removed access | Every access-removing event in `revocation_log`, copied off-site hourly, replayed in time order before reopening | Resolved |
| EC-64 | Accounts | Account recovery without a phone; a thief claiming to be the owner | Linked backup sign-in; no handover without proof; silence is never proof | Founders |
| EC-65 | Photos | Purging a Worker's cache entry by address | Check in the spike; 10-minute edge cache bounds it | Spike |
| EC-66 | Privacy | Locations or IPs in logs | POST only; guests via the edge Worker; no body logging | Resolved |
| EC-67 | Posting | Widening a live post skips the delay and notifications | Goes through the delay again | Founders |
| EC-68 | Speed | Carriers may route Lagos users to Europe | Check `cf-ray` location per carrier | Spike |
| EC-69 | Operations | A failed USD card payment restricts a service | One USD card, both founders as billing contacts | Founders |
| EC-70 | Security | A phished Expo login pushes a malicious update | No over-the-air updates in production | Founders |
| EC-71 | Security | A stolen staff session on a phone | Staff functions need multi-factor and a recent sign-in from a separate staff login | Founders |
| EC-72 | Security | Guests scrape the API and switch it off by exhausting quotas | `edge` Worker with rate limits; guest functions need its secret | Resolved |
| EC-73 | Data | Two simultaneous follow-backs miss each other; bulk deletes exhaust locks | Friendship computed when read; pair locks only in single API calls ✓ | Resolved |
| EC-74 | Data | A stale copy shows content after the rule changes | Public-ness and friendship computed when read; inbox and totals list candidates only ✓ | Resolved |
| EC-75 | Ranking | Fake accounts buy visibility with saves, likes and "Been here" | One weighting function for every signal; bursts checked on all of them | Founders (E12) |
| EC-76 | Posting | A post goes live outside the publish job (a moderator clears a hold) without its date, rank, snapshot, inbox rows or notifications | One publish function for the job and for moderators; a trigger refuses any other way of making a post live ✓ (pass 2: the first fix only filled in the date, so the check could never fail) | Resolved |
| EC-77 | Speed | The single visibility rule is costly per row, so queries that check every row get slow (map tiles were 20 times slower with a function-based place rule) | Simple rules written inline; queries walk an index newest-first and stop early; rule cost tested at launch scale ✓ | Resolved |
| EC-78 | Docs | T17 put FR-POST-17 in flag mode for the beta, but FR-POST-13 still holds young-account bursts, which is exactly what recruited friend groups look like | FR-POST-13 also uses flag mode during the beta and hold mode before public launch, with the same global setting | Resolved |
| EC-79 | Security | Anyone posts to the `send-email` hook and makes it send NOW-branded phishing | Signed-webhook check; links only from our own site address | Resolved |
| EC-80 | Privacy | The tester-list check answers differently for testers, revealing who uses NOW | Same answer for every address; non-testers just get no email | Resolved |
| EC-81 | Data | Posts vanish when their place closes or is merged | Closed places stay visible without a pin ✓; merges move posts and keep old links working | Resolved |
| EC-82 | Privacy | `follow` answers "not allowed" when blocked, revealing the block | Block, unknown and inactive all answer "not found" ✓ | Resolved |
| EC-83 | Security | Helpers that take any member ID answer questions about other people if ever reachable | API roles run only wrappers that decide for themselves ✓ | Resolved |
| EC-84 | Privacy | The `edge` Worker serves one member's answer to others from its cache | Strips identity, caches only guest functions, never caches token-bearing requests | Spike (test when built) |
| EC-85 | Data | Switching triggers off for a bulk job switches them off for every member | Bulk mode honoured only in the bulk session ✓ | Resolved |
| EC-86 | Analytics | Events stored with member IDs are not pseudonymous | `analytics_id` is a keyed hash; the key is deleted on the beta data-deletion date | Resolved |
| EC-87 | Privacy | Cursors readable or alterable | Encrypted with integrity check; a one-character change is refused ✓ | Resolved |
| EC-88 | Privacy | A pin stays up to an hour after its only public poster goes private | Pins re-check for a public post when read ✓ | Resolved |
| EC-89 | Data | Backup photos either can't rebuild the bucket or keep deleted members' photos forever | Mirror with deletions applied once locks end; copy runs from the production side | Founders |
| EC-90 | Posting | Widening a live post hides it from its current audience during the delay | Pending audience applied by the publish step | Resolved |
| EC-91 | Security | The deletion page shares a site with pages showing member text | Own subdomain, strict content policy, sign-out right after | Resolved |
| EC-92 | Lists | What happens to posts shared with a list when the list is deleted | Everyone on it loses access (fail closed) ✓ | Founders |
| EC-93 | Availability | One post that can't publish stops every post from publishing | Each post published on its own; a failure holds only that post, with the reason ✓ | Resolved |
| EC-94 | Privacy | A block leaves list and snapshot rows, so unblock and re-friend restores old access | Any ended follow cleans up unconditionally ✓ | Resolved |
| EC-95 | Security | The staff "recent sign-in" check reads the token's issue time, which renews hourly | Uses the multi-factor time in the token's `amr` claim | Resolved |
| EC-96 | Security | Over-the-air updates switched on in production by mistake | Production build profile has them off; CI refuses otherwise | Resolved |
| EC-97 | Operations | A job stops running without logging a failure | `health` checks each job's last success | Resolved |

---

## 17. Prototype evidence

A working prototype of the core database runs the design on PGlite (PostgreSQL 18 with PostGIS compiled to WebAssembly), with Supabase's roles emulated: [prototypes/architecture-check](../../prototypes/architecture-check/README.md). It is throwaway evidence, not production code. Results on 2026-10-14:

| Test | What it checked | Result |
|---|---|---|
| Visibility property test (run 3 times, two schema versions) | 800 members, about 30,000 random events (follows, unfollows, blocks, list edits, picks, re-friending, privacy switches, bans, post status changes, member-added places and approvals), about 13,000 posts; every post checked for 150 viewers and a guest against an independent model of the rules | About 1.96 million viewer–post pairs per run, **0 disagreements**; the signer's visibility function agreed with RLS on every pair checked |
| Scenario tests | Following-and-friends §9 through the API functions, plus every pass-1 fix (pending places, previews, signer, cursors, inbox, risky edits) | **57 of 57 pass** |
| Signing tests | Photo links, upload tickets, receipts: valid, tampered, expired, re-targeted, unknown key, key rotation | **21 of 21 pass** |
| AI output check | Invented areas, SQL text, wrong types, nested objects, look-alike characters, non-JSON | **14 of 14 pass** |
| Speed, launch scale | 5,000 members, about 266,000 follows, 60,000 posts, about 16,000 places | Section 8 and below |

**Bugs the prototype found in the design (now fixed above):**
1. Relationship tables with no read rule made caller-rights functions silently return nothing ("people you follow went" was empty). Negative tests all passed; only a positive test caught it (P12).
2. A lock taken per row inside the follow trigger ran out of lock memory in a bulk operation ("out of shared memory"), which is what an account deletion with thousands of follows would do. Fixed by computing friendship when read (AD-26).
3. A public post at a pending place was visible to guests on the first schema (reproduced, then fixed; RV1-01).
4. PostGIS and trigram operators need their extension schema on the function's search path.
5. A post made live outside the publish job had no date or rank, which broke the inbox (EC-76). Fixed with a database check and one publish path.
6. Moving the place rule into a function made map tiles about 20 times slower and the preview card about 100 times slower at a busy place. Fixed by writing simple rules inline and by queries that stop at the first visible post (EC-77).

**Speed** (WebAssembly Postgres, single thread; native Postgres on Supabase is typically several times faster):

| Query | Median |
|---|---|
| Following feed, member following 762 people: direct query, page 1 / page 2 | 1,626 ms / 3,526 ms |
| Following feed, same member: inbox, page 1 / page 2 | **22 ms / 29 ms** |
| Following feed, typical member: inbox | 18 ms |
| Public pins for one map tile (Lekki, zoom 13 / most of Lagos, zoom 11) | 70 ms / 111 ms |
| Place page, busiest place (about 2,400 posts) | 17 ms |
| Search with area, category and keyword / keyword with a typo | 25 ms / 242 ms |
| Publishing 500 due posts | 4 ms |
| Totals refresh, all places | 2.5 s (hourly) |
| Unbounded "all posts I can see" (what the API must never do) | 8.9 s |

---

## Appendix A. Glossary
- **API:** the set of named functions the app may call.
- **CDN / edge cache:** copies kept on servers near the member.
- **Edge Function:** a small TypeScript program Supabase runs for us.
- **Fan-out / inbox:** when a post publishes, a row is written into each follower's inbox, so reading the feed is one quick look-up.
- **HMAC:** a keyed hash; proof that we created a link or ticket.
- **Monorepo:** one repository holding all parts of the system.
- **Permission engine / RLS (Row Level Security):** rules inside Postgres that filter every row by who is asking.
- **Public projection:** what is safe for anyone: public posts by public, active accounts at live or closed places, and totals from 3 people.
- **Revocation log:** an append-only list of every event that took access away, used to repeat them after restoring a backup.
- **Schema:** a named section of the database.
- **Security definer / invoker:** whether a database function runs with its owner's rights or the caller's.
- **Snapshot (audience):** who may see a list or picked post, fixed when it is published.
- **Worker:** a small program Cloudflare runs on its servers.

## Appendix B. Sources (checked 2026-10-14)
- Supabase: pricing https://supabase.com/pricing; Smart CDN https://supabase.com/docs/guides/storage/cdn/smart-cdn; image transformations https://supabase.com/docs/guides/storage/serving/image-transformations; backups https://supabase.com/docs/guides/platform/backups; Edge Function limits and regions https://supabase.com/docs/guides/functions/limits, https://supabase.com/docs/guides/functions/regional-invocation; RLS https://supabase.com/docs/guides/database/postgres/row-level-security; Auth hooks https://supabase.com/docs/guides/auth/auth-hooks; send-email hook https://supabase.com/docs/guides/auth/auth-hooks/send-email-hook; token claims https://supabase.com/docs/guides/auth/jwt-fields; sessions https://supabase.com/docs/guides/auth/sessions; captcha https://supabase.com/docs/guides/auth/auth-captcha; email codes https://supabase.com/docs/guides/auth/auth-email-passwordless; OTP length (6–10) https://supabase.com/docs/guides/local-development/cli/config; Cron https://supabase.com/docs/guides/cron/quickstart; embeddings https://supabase.com/docs/guides/ai/quickstarts/generate-text-embeddings; spend cap https://supabase.com/docs/guides/platform/cost-control; API log fields https://supabase.com/docs/guides/observability/log-field-reference.
- Cloudflare: R2 pricing https://developers.cloudflare.com/r2/pricing; R2 data location https://developers.cloudflare.com/r2/reference/data-location/; R2 bucket locks https://developers.cloudflare.com/r2/buckets/bucket-locks/; Images pricing and binding https://developers.cloudflare.com/images/pricing, https://developers.cloudflare.com/images/optimization/binding/; Images metadata option https://developers.cloudflare.com/images/worker; Workers limits https://developers.cloudflare.com/workers/platform/limits; cache purge https://developers.cloudflare.com/workers/cache/purge/; CSAM scanning https://developers.cloudflare.com/cache/reference/csam-scanning/.
- Expo: plans https://docs.expo.dev/billing/plans/; update code signing https://docs.expo.dev/eas-update/code-signing/; push https://docs.expo.dev/push-notifications/sending-notifications/, https://docs.expo.dev/push-notifications/faq/; SDK 55 https://expo.dev/blog/upgrading-to-sdk-55.
- MapLibre React Native annotations: https://maplibre.org/maplibre-react-native/docs/guides/annotations
- Resend pricing: https://resend.com/pricing; daily cap (third-party): https://costbench.com/software/email-api/resend/free-plan/
- Sentry pricing: https://sentry.io/pricing/
- Apple account deletion and token revocation: https://developer.apple.com/support/offering-account-deletion-in-your-app, https://developer.apple.com/documentation/technotes/tn3194-handling-account-deletions-and-revoking-tokens-for-sign-in-with-apple
- Google Play: account deletion https://support.google.com/googleplay/android-developer/answer/13327111; target API https://developer.android.com/google/play/requirements/target-sdk; test tracks https://support.google.com/googleplay/android-developer/answer/9845334; new personal accounts' testing rule https://support.google.com/googleplay/android-developer/answer/14151465
- Anthropic data retention: https://privacy.claude.com/en/articles/7996866-how-long-do-you-store-my-organization-s-data; Haiku 5.5 latency with thinking: https://artificialanalysis.ai/models/claude-haiku-5-5-low/providers
- Jev (third-party summaries): https://openrouter.ai/typesafe/jev-1.13, https://www.layer3labs.io/guides/jev-explained
- OpenAI on Postgres: https://openai.com/index/scaling-postgresql/; Instagram's early architecture: https://highscalability.com/instagram-architecture-14-million-users-terabytes-of-photos/
- Beli (third-party): https://notes.ansonbiggs.com/rating-has-never-been-so-good/; Strava: https://www.engadget.com/2018/03/13/after-exposing-secret-military-bases-strava-restricts-data-visi/; TikTok Nearby: https://techcrunch.com/2025/12/04/tiktok-rolls-out-a-nearby-feed-to-display-local-content-in-select-countries/
- Overture GERS: https://docs.overturemaps.org/gers/stability; Opensignal Nigeria: https://insights.opensignal.com/nigeria

## Appendix C. Review log
- **Pass 1 (2026-10-14):** an independent reviewer read v1 against every NOW document and found 40 issues: 2 Critical (posts at pending places became public; shared phones leaked cached data and queued posts), 11 High, 17 Medium, 10 Low. Junior reproduced the testable ones in the prototype (the pending-place leak reproduced on v1), fixed all 40 in this version, and tested the fixes (section 17). The prototype separately found 4 design bugs, also fixed. Founder decisions added to section 15.

- **Pass 2 (2026-10-14):** the same reviewer verified the pass-1 fixes (none "not fixed"; 7 partly fixed) and found 24 new issues: 2 High (a block left list and snapshot rows behind, so unblocking and becoming friends again restored old access; one post that couldn't publish stopped every post from publishing), 13 Medium, 9 Low. Junior reproduced the block bug, fixed all 24 and the 7 partial fixes in v3, extended the property test to the paths where the bugs hid (unblocks, closed places, list deletion, snapshots at publish, holds and clears), and re-ran every test (section 17).

## Change log
- 2026-10-14, Junior for Isaac: v3 after review pass 2 (prototype schema v3).
- 2026-10-14, Junior for Isaac: v2 after review pass 1 and prototype testing.
- 2026-10-14, Junior for Isaac: v1 draft for the edge-case review passes.
