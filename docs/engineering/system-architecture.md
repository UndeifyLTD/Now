# NOW system architecture

**Owner:** Tolu. **Status:** Draft v6 by Junior for Isaac and Tolu, 2026-10-15. v4 came after review passes 1 (40 findings), 2 (24) and 3 (24, the last pass on Isaac's word) and prototype testing. v5 moves all hosting outside Supabase from Cloudflare to AWS, and the base map from OpenFreeMap to Protomaps on AWS, on Isaac's call (2026-10-15; section 15 A.9). The AWS parts have had no review pass and no test. v6 brings in accepted decisions 0009 (phone and SMS code sign-in) and 0010 (the member's post timer; hard caps only on SMS and AI); Junior's proposals that go beyond those decisions are marked "proposed" and listed in section 15 A.10. v6.1 adds server-side SMS abuse limits (proposed, EC-127 and EC-130) and Isaac's acceptance of the beta tester list. The pass-3 changes to the prototype are tested (section 17); the document-only changes are not, at Isaac's request. **Accepted by Isaac on 2026-10-15 except backups in a separate AWS account (AD-20; open question E16); Tolu, who owns it, to agree** (section 15). Review pass 4 covered the AWS parts (Appendix C). It builds on decision 0008 (proposed by Tolu, accepted with conditions by Isaac on 2026-10-15, with A.2, A.3 and A.9 folded in) and changes parts of it (section 15). This is the "technical design" listed as planned in the [document register](../document-register.md), written early at Isaac's request. **Change control:** Isaac, Tolu or Junior only, via an approved pull request.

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
    EF[Edge Functions: request-code, check-code, ai-search, share-in, jobs, account, send-email] --> PG
    CRON[Scheduled jobs + queues] --> PG
  end
  subgraph AWS["AWS (production account): CloudFront + London"]
    EDGE[edge function: guest and shared reads, cached, rate-limited] --> API
    IMG[img function] --> S3P[(S3 photo bucket, London)]
    TILES[tiles function] --> S3M[(S3 base map: Protomaps, Nigeria)]
    WEB[Public pages: share, invite, delete-account, legal]
  end
  ADM[Admin console behind Cloudflare Access]
  BK[(Backup account: separate AWS login, locked bucket, pulls copies)]
  Q -->|members: HTTPS| API
  Q -->|guests and pins| EDGE
  Q -->|sign-in| AUTH
  Q -->|AI search, share-in| EF
  Q -->|upload + view photos| IMG
  Q -->|base-map tiles| TILES
  EF -->|question only| ANT[Anthropic Haiku 5.5]
  EF -->|caption lookup| TT[TikTok oEmbed]
  EF -->|push| EXPO[Expo Push to FCM/APNs]
  EF -->|VerifyNow codes for beta sign-in| SMS[Message Central VerifyNow, decision 0012]
  EF -->|recovery emails only| RES[Resend email]
  WEB -->|public data only| EDGE
  ADM -->|staff functions, MFA, logged| API
  BK -.->|weekly encrypted dump, read-only role| PG
  BK -.->|pulls new photos, read-only role| S3P
```

In plain words:

1. **One phone app** for Android and iOS, built with Expo. It talks to a small set of named server functions, never to database tables directly.
2. **Supabase in London is the core.** Postgres holds all data and is also the *permission engine*: one database rule decides who sees each post (section 7.1), so a bug in the app can't leak a friends-only post.
3. **Derived data never grants access.** Totals, map pins, feed inboxes and caches only list candidates; every post is checked against the rule again when it is read.
4. **Photos live in Amazon S3 in London**, behind a small AWS program (a *Lambda function*) that checks every upload and re-encodes it with all location and time data removed. Amazon's content delivery network (*CloudFront*) serves them and checks each photo link first. Photo links are signed only after the permission check, and expire within an hour.
5. **Guests and shared map data go through an `edge` function** behind CloudFront that caches and rate-limits, so scrapers can't run up the database or the bills. **The base map is ours too:** a Protomaps map file of Nigeria in S3, served as map tiles through CloudFront, so no map company other than our own host (AWS, which sees the address and tile area at CloudFront, with logs off) sees which areas members look at (section 4.15).
6. **AI search only turns a question into filters** from our fixed menu. The AI never sees a post or a member.
7. **Nothing reveals the time of a visit:** dates only, posts appear when the member's timer says (about an hour by default, plus a random extra), feeds are ordered by day, and totals change once an hour.
8. **Background jobs run inside Postgres** (scheduled jobs and queues), and a health check alerts the founders if any of them stalls.
9. **Backups sit in a separate account** that pulls its copies with read-only access, so a stolen production login holds no key that can touch them.
10. **No servers of our own.** Everything is a managed service, configured from files in the repo.

---

## 2. Principles

| # | Principle | What it means in practice |
|---|---|---|
| P1 | **Postgres is the source of truth and the permission engine** | Every read of member content passes one visibility rule in the database (NFR-SEC-01). |
| P2 | **Derived data never grants access** | Totals, pins, inboxes, caches and signed links are produced only from data the rule allows, and are re-checked when read. A stale copy can hide something; it can never show something it shouldn't. |
| P3 | **One language, plus SQL** | TypeScript for the app, Edge Functions, Lambda functions and scripts; SQL for the database. |
| P4 | **Managed services, no servers** | No machines to patch, no Kubernetes, no Redis, no separate search engine until a measured trigger says so (section 11). |
| P5 | **A small, versioned API** | The app calls named functions (`api.get_place`, `api.create_post`), never tables. |
| P6 | **Private by construction** | Public surfaces read only the *public projection*: public posts by public, active accounts at live or closed places. Anything public that is computed from all posts (totals, ranking, price filters) uses only values that have passed their threshold (pass 3). |
| P7 | **No clock leaks** | Dates only; random IDs; no time-ordered numbers in responses; batched totals; delayed, jittered publishing. |
| P8 | **Every outside service has an off switch and a fallback** | Map tiles fail → list view. AI fails → keyword search. Share-in fails → pick the place by hand. Push fails → in-app inbox. |
| P9 | **Data-light by default** | Small photos, compact responses, caching on the phone, no autoplay (NFR-PERF-03 to 06). |
| P10 | **Scale by triggers, not guesses** | Each part names the number that tells us to upgrade it (section 11). |
| P11 | **Everything as code; vendor logins are production** | Schema, rules, functions, AWS resources and settings deploy from the repo. Every vendor console is protected like production: multi-factor sign-in, no shared logins. |
| P12 | **Every "can't see" test has a "can see" twin** | A rule that hides too much passes every negative test; the prototype caught exactly this (section 17). |

---

## 3. Architecture decisions (accepted by Isaac and Tolu on 2026-10-15 except AD-20, open question E16)

"Changes 0008" means it differs from Tolu's proposal in decision 0008. "Pass 1", "pass 2" and "pass 3" mark a decision changed after that review pass.

| ID | Decision | Rejected | Why |
|---|---|---|---|
| AD-01 | Supabase (Postgres, PostGIS, RLS, Auth) in London as the core | Firebase; our own API server | As in 0008. Complex audience rules become database rules the app can't bypass. |
| AD-02 | **The app calls only functions in an `api` schema; tables live in a schema the API doesn't expose** | Letting the app query tables directly | Old app versions keep working when tables change; validation and limits sit in one place; RLS stays on every table as a second wall. |
| AD-03 | **Write-path model** (pass 1, tightened in pass 2): reads run with the caller's rights (*security invoker*), so RLS applies. Writes that touch only the caller's own rows do too; writes with wider effects (follow, block, publish) are owner-mode functions that take the caller's identity only from `auth.uid()`. Side effects on other people's rows happen in owner-mode triggers and helpers in the unexposed `private` schema, each with `search_path = ''`. **API roles can run only wrapper functions that decide for `auth.uid()`; helpers that accept any member ID are owner-only** (so even a mistaken exposure can't turn them into "are these two friends?" or "is X blocked?" oracles). The posts-policy wrapper also checks that the values it is given are the row's own, so made-up values can't ask "would X's post be visible to me?" (pass 3, RV3-14). Nobody gets execute rights by default; CI checks every callable function against an allowlist, and fails any function in `api`, `admin_api` or `private` without an empty `search_path` (pass 3). | Owner-mode API functions that check permissions by hand | One permission rule set, tested once; no member-callable function writes another member's rows or answers questions about other members. |
| AD-04 | **Photos in S3 (London) behind an `img` Lambda function that re-encodes them with `sharp`; served through CloudFront, where a CloudFront Function checks each link; links signed by Postgres after the visibility check, valid 30–60 minutes** (changes 0008; pass 1; moved to AWS in v5) | Supabase Storage with its image transformations; Cloudflare R2 with Cloudflare Images (v4) | One cloud for photos, map and guest traffic (AD-30); Lambda has the memory to re-encode large photos; CloudFront's cache is keyed by photo, so signed links still share a cache. Supabase's signed links can't share a cache between viewers. Cost per processed photo is measured in the spike. |
| AD-05 | **Uploads use tickets**: Postgres issues a short-lived signed ticket per photo; the `img` function checks it; no database key in the function | A function with a database service key | If the function leaks, nobody gets database access. |
| AD-06 | Background work runs on Supabase Cron and Supabase Queues inside Postgres | A separate job server or Redis | Nothing extra to run. |
| AD-07 | Edge Functions pinned to London (`x-region: eu-west-2`) | Default routing (nearest the member) | They talk to the database several times per request. |
| AD-08 | **AI search = the AI picks filters from our menu; Postgres finds results** (changes 0008; chosen by Isaac on 2026-10-15, Tolu agreed on 2026-10-15) | The AI reads candidate posts and picks IDs | No post text leaves our database: no prompt injection from posts, no member data to a US vendor, cheaper, cacheable. |
| AD-09 | **AI provider: Claude Haiku 5.5, thinking switched off, structured output** | Jev; GPT-5 nano; Gemini Flash-Lite; small open models | Section 4.7. |
| AD-10 | Keyword search with Postgres full-text and trigram matching; meaning-based search only on a trigger | A search service | Our data is small; one database is simpler. |
| AD-11 | **Map pins per map tile, shared by everyone, carrying nothing attributable** (pass 1): place, category and anonymous totals only. The preview photo is chosen per viewer when a pin is tapped. When read, a pin is shown only if the place still has a live public post with a photo by an active public account, so a member going private drops their pin at once (pass 2; photo rule FR-MAP-03, pass 3). **Public summary thresholds** (pass 3, RV3-03; P16 accepted 2026-10-17): public views use public posts only; no rolled-up summary below 3 eligible public posts. Friend-specific reads may also use friends-only posts visible to that viewer. Saves and "Been here" taps never affect public summaries, ranking or search. No score or rank value is ever returned; guest search re-checks public-ness when read, like pins. | Pins with a "best photo"; trusting the hourly copy for pin eligibility; ranking by the raw score | Shared data can't respect blocks or a member going private; per-viewer reads can. A raw score moves when a hidden post is added, which tells a guest that someone posted privately. |
| AD-12 | **Place totals precomputed hourly** (pass 1) for every place with activity, at a fixed minute; a post's rating counts only once the post is live **and an hour has passed since it was written**, whatever timer the member picked (0010), so a "Post now" post can't move a public count while the member may still be there (pass 3, RV3-06). Public outputs use public posts only and no public summary appears before 3 eligible public posts (P16); a friend-specific read may include friends-only posts visible to that viewer. Saves and "Been here" taps do not affect public outputs; no refresh time is ever exposed. Slower refreshes or rounding at quiet places: founders (section 15) | Live counts; refreshing only changed places | Fast reads, and counts can't be watched to time a visit. |
| AD-13 | A separate **`ratings` table**: one active verdict per member per place, counted only while its source exists | Verdict only on the post | Lets FR-POST-11 live with FR-POST-02 and lets "Did you go?" rate without a post. |
| AD-14 | **List and pick audiences are snapshots taken when the post is published** (pass 1: at publish, not at creation); removals take effect at once. **Changing the audience of a live post follows one rule** (pass 3, RV3-13): whoever loses access loses it at once; whoever gains it gains it only after the posting delay (or at once with "Post now"), from the list or picks as they are then; until then only people in both the old and the new audience see it (F-07) | Live lists (adding someone later reveals old posts) | Safer default. Needs a founder's OK (EC-01, EC-98). |
| AD-15 | Analytics events in our own database: facts from the server, interface events from the phone (pass 1). Events carry `analytics_id = HMAC(member, analytics key)`, never the member ID. **Deleting the key alone does not unlink events** (pass 3, RV3-11): an event's exact time can be joined back to a sign-up, follow or publish time. So on the beta data-deletion date the beta's event rows are deleted and only weekly aggregates are kept (NFR-PRIV-07), and events kept after launch store the date only, never a time. Share-page opens are counted by the `edge` function with no identity (pass 2) | PostHog, Firebase Analytics | No new vendor for 60 testers; server facts can't be lost or faked. |
| AD-16 | Crash and error reports: Sentry (EU region), personal data scrubbed (pass 1 settings) | No crash reporting | NFR-REL-04. Plan choice in section 15. |
| AD-17 | Push: Expo Push Service with enhanced security on; generic lock-screen text; details fetched after a permission check | Direct FCM/APNs | Free, one API (FR-NOT-03, NFR-SEC-18). |
| AD-18 | **Staff functions require multi-factor sign-in and a recent sign-in, from separate staff logins** (pass 1); the admin console is the app's admin screens built for web, behind Cloudflare Access (kept in v5 as a free tool that hosts no member data; Isaac, 2026-10-15) | Staff power on personal accounts; Access as the only lock | A stolen phone session can't reach staff functions; Access only hides the console, it doesn't guard the database. |
| AD-19 | Public pages through CloudFront: static files in S3; share and invite pages rendered by the `edge` function from the public projection, cached 5 minutes (v5) | Vercel free plan; Cloudflare Pages (v4) | One cloud (AD-30). |
| AD-20 | **Backups: Supabase daily (7 days) plus a weekly encrypted copy of the database and a mirror of the photos in a separate AWS account with a 30-day S3 Object Lock** (pass 1; AWS in v5). **The backup side pulls; production holds no key for it** (pass 3, RV3-08): a scheduled Lambda function in the backup account copies new photos through a read-only role that the production bucket's policy allows, and applies deletions from the hourly revocation-log export once each copy's lock ends, so deleted members' photos don't live on. The weekly database dump runs in a scheduled workflow in a separate private backup repository (its own secrets: a read-only database role; it reaches AWS through GitHub's OIDC sign-in, with short-lived credentials for a role that can only add files to the backup bucket) and is encrypted with `age` before upload. A lifecycle rule deletes dumps at 35 days, after their 30-day lock. Tolu gets sealed emergency access (pass 2) | Supabase backups only; copies in the same account; a production-side job with a key for the backup bucket (that key could delete every copy once its lock ended) | Deleting a project deletes its backups; one stolen production login must not reach the backups at all. |
| AD-21 | Sessions: Supabase Auth; every API call checks the session still exists; sessions end after 30 days unused or 180 days at most (pass 1) | Token expiry alone; sessions that never end | "Log out of all devices", bans and lost phones take effect. |
| AD-22 | Feature switches and the minimum app version in `app_config`, checked by the app and the server | A paid flag service | NFR-MAINT-01, enforced on the server. |
| AD-23 | **No over-the-air updates to production builds** (pass 1). Store and TestFlight/Play-testing releases only; EAS Update only for internal development builds. Enforced: the production build profile turns updates off, and CI fails a production build that has them on (pass 2). **Store builds are protected too** (pass 3, RV3-12): the App Store Connect API key (narrowest role that can upload) and the Play service account are kept out of EAS and used only from the protected GitHub environment that needs the other founder's approval; Play App Signing and Play's managed publishing are on, so nothing reaches testers until a founder presses publish | Unsigned EAS Update in production; submission credentials stored in EAS | A phished Expo login could push code into every member's app, or build attacker code and submit it; code signing needs EAS's $199 plan. |
| AD-24 | One repository for app, database, functions, AWS setup and docs | Separate repos | One pull request changes database and app together. |
| AD-25 | **Following feed from a per-member inbox** (`feed_items`), written when a post publishes (pass 1, from the prototype) | Building the feed on every read | 22 ms instead of 1.6 s for a member following 762 people (section 17). The inbox lists candidates only. |
| AD-26 | **Friendship and public-ness are computed when read, never stored** (pass 1, from the prototype) | A `friendships` table and an `is_public_effective` column kept in step by triggers | Removes race conditions and missed update paths; the trigger version also failed bulk operations by exhausting the lock table. |
| AD-27 | **Guest reads and shared reads go through the `edge` function behind CloudFront and AWS WAF** (pass 1; AWS in v5): cached, rate-limited, and the only caller allowed to run guest functions | Guests calling Supabase directly with the public key | A scraper can't run up the Supabase bill, which has no hard cap (0010); members' IP addresses don't reach Supabase's logs. |
| AD-28 | **No clock in the order** (pass 1): posts are ordered by Lagos date, then by a random rank within the day; cursors are encrypted with OpenPGP symmetric encryption, which adds a random key and an integrity check, so a cursor reveals nothing and a changed one is refused (pass 2); a cursor is made with the newest key and read with any active key, so a key rotation doesn't break open feeds (pass 3); all IDs are random (UUID v4) | A global sequence number in cursors | A sequence number works as a clock and recovers posting times (RV1-04). |
| AD-29 | **One visibility function** (`private.can_view`) used by the RLS policy and by the photo signer (pass 1) | Separate checks | They can't drift apart; the prototype checks they agree on every post. |
| AD-30 | **All hosting outside Supabase is on AWS** (v5, Isaac 2026-10-15): CloudFront on a flat-rate plan (no overage charges for the plan's distribution; EC-124), S3 and Lambda in London, AWS WAF; the base map is Protomaps on S3, served as tiles by a `tiles` function (section 4.15) | Cloudflare (v4); OpenFreeMap tiles; Mapbox | One vendor for hosting, one bill, one setup to secure; a fixed monthly price for CloudFront; the base map no longer rests on a free service with no SLA. Costs: no hard cap on Lambda and S3 (EC-121); a misconfigured bucket is the classic AWS breach (EC-122). |

---

## 4. Components

### 4.1 Phone app (C-01)
- **Expo (React Native), TypeScript,** Expo Router. SDK version set at project setup; Expo SDK 55 and later run only on React Native's "New Architecture" (NFR-COMP-03 open).
- **Server data:** TanStack Query, persisted to the phone so the map and recent places show instantly (NFR-PERF-06, NFR-REL-05).
- **Shared phones** (pass 1, EC-61): every local store is keyed by member: the persisted cache (`now-cache-<member>`), the photo cache keys, the offline posting queue and the encrypted session. **At sign-out** the member's cache and the image cache are wiped (pass 2); only their unsent queue stays, and the next person sees only "1 unsent post from another account". **The same wipe runs whenever the server ends the session** (pass 3): "log out of all devices", a ban, a deletion request or expiry. The app learns this on its next call or when it is reopened, and wipes before showing anything. A lost phone that stays offline still holds its cache, so **the persisted cache keeps public content only by default; non-public posts and photos are held in memory and re-fetched** (founders, section 15; the cost is a slower first screen for friends' posts). `create_post` takes the member the phone thinks is posting and rejects a mismatch. The guest cache is separate and holds public data only.
- **Map:** MapLibre React Native drawing our own Protomaps base map (section 4.15); pins as one GeoJSON source with a symbol layer and built-in clustering. Base-map shop labels hidden; OpenStreetMap, Protomaps and Overture attribution visible (NFR-LEG-01).
- **Photos:** `expo-image`, disk cache keyed by photo ID and size (prefixed by member); FlashList for long lists.
- **Posting queue:** post and photos saved on the phone first, uploaded with retries; a client-made ID stops duplicates (NFR-REL-01).
- **Sign-in:** phone number and SMS code only in the beta (0009): +234 preset, numbers parsed to the international format on the phone and again on the server; a Turnstile token with every code request. Session encrypted with a key in the phone's secure storage (secure storage holds only 2 KB) (NFR-SEC-13).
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
| `admin_api` | Staff functions: each requires a staff role, multi-factor sign-in (`aal2`) with the authenticator app pinned to the role, and a TOTP step within 12 hours (read from Supabase Auth's `auth.sessions` and `auth.mfa_amr_claims`, not from the token: not its issue time, which renews hourly, and not its `amr` claim, which a stolen service key could get re-issued with a new authenticator; DB-07), and writes the audit log. The one exception: three server-side functions the service key calls (`add_beta_testers`, `remove_beta_testers`, `sms_allowed`; DB-16), listed with reasons in the DB-03 test | Yes, but only staff logins pass the checks |
| `app` | All tables | No |
| `private` | Owner-mode helpers, triggers, jobs, signing | No |
| `analytics` | Events and weekly aggregates | No |

**Settings that matter:**
- Exposed schemas: `api` and `admin_api` only. GraphQL and Realtime off. Supabase Storage not used. Maximum 100 rows per response (NFR-SEC-19).
- Default execute rights revoked from `PUBLIC` in every schema; grants listed explicitly (AD-03).
- Extensions (PostGIS, pg_trgm, pgcrypto) live in Supabase's `extensions` schema. Every function keeps an empty `search_path` and names extension functions, types and operators in full (`extensions.ST_X`, `operator(extensions.&&)`), as the v4 prototype does (pass 3; v3 put the schema on the search path instead).
- Session token lifetime 1 hour; refresh-token rotation on; sessions end after 30 days without use or 180 days at most (AD-21).
- **Beta sign-in codes** (decision 0012; section 4.10): `request-code` uses Turnstile, the country allowlist, rate limits and the tester list; it returns the same answer at once for every number and sends in the background. `check-code` validates a single-use, device-bound attempt with VerifyNow and starts a normal Supabase session only after verification. Public sign-up, email sign-in and Supabase's built-in phone provider are off. A founder-run support check follows a resend if a code does not arrive (FR-AUTH-17). VerifyNow's data location, retention, DPA and request-body support remain pre-tester conditions. After Undeify Ltd is registered, 0009's Send SMS hook is the planned way back.
- Auth audit log: either switched off in the database (Supabase keeps its own logs) or added to the data map with a 90-day clean-up (RV1-16).
- No spend cap on Supabase (0010): Supabase's spend cap, which Pro switches on by default (to confirm at setup), is switched off; usage tracked with alerts at 50% and 80%. Hard caps only on SMS codes (in `request-code` for the beta) and AI search (in `ai-search`) (NFR-COST-02).
- The `pgaudit` extension logs writes by the founders' direct-access roles, **and reads of `auth.users`, `posts`, `member_private`, `audience_lists`, `audience_list_members` and `post_audience` by any direct role, `postgres` included** (pass 3, RV3-10). Logs are exported **daily**, because Supabase keeps them 7 days. Whether founders keep a standing read-only role or use break-glass access only: founders (section 15; the design's default is break-glass) (EC-59).

**Main tables** (extends the [data model](data-model.md); new tables marked ★):

| Table | Key columns | Notes |
|---|---|---|
| `members` | id, username, display_name, photo_id, bio, home_city, is_private, status (active, pending_deletion, banned), is_team, cohort, created_at, username_changed_at | The phone number and any recovery email stay in `auth.users` and are never returned by the API (FR-AUTH-15) |
| `member_private` ★ | member_id, is_18_plus, rules_version, home_area_id, time_zone, interests, strikes, posting_paused_until, rating_restricted_until, legal_hold | Owner and staff only |
| `follows` | follower_id, followed_id, created_at | Friends = both directions exist (AD-26) |
| `follow_requests` | requester_id, target_id, created_at | A row is a pending request; answering deletes it, so no refusal history is kept (DB-20) |
| `block_pairs` ★ | a_id, b_id, blocker_id | Both orders; only the blocker can read a row. The blocker is part of the key, so when two people block each other, one unblocking never lifts the other's block; a mirror key keeps every row paired (DB-20, 2026-10-22: the prototype's `(a_id, b_id)` key lost the second block) |
| `mutes` | member_id, muted_id | |
| `audience_lists`, `audience_list_members` | | Owner only |
| `places` | id, public_id, name, category_id, geom, area_id, source, overture_id, status (live, pending, closed, merged, rejected), merged_into, added_by | `added_by` is never returned by the API; a rejected place's name, geom and added_by are erased within 30 days, ID kept (D0011 point 10) |
| `areas` ★ | id, name, synonyms, polygon | |
| `posts` | id (UUID v4), client_id, author_id, place_id, text, pending_text, tags, audience, list_id, pending_audience, pending_list_id, pending_at, status, publish_at, published_on (Lagos date), day_rank (random), visited_month, comments_off, deleted_on, held_reason, created_at | No sequence numbers; `pending_text` holds an edit waiting for review. **Status** (pass 3, RV3-02): `scheduled` and `held` come before the first publish (a check keeps `published_on` empty); `live` and `hidden` after it (hidden = taken down by staff or the safety hide, pending a decision); `removed` and `deleted` are final. **Exact times are kept only while needed** (pass 3, RV3-22): `publish_at` and `created_at` are cut to the date once the abuse-signal retention (NFR-PRIV-09) has passed. Deleted posts are erased 30 days after deletion |
| `post_audience` ★ | post_id, member_id, source_list_id | Snapshot taken at publish (AD-14) |
| `post_audience_pending` ★ | post_id, member_id | Picked people waiting for a widening to apply (AD-14, F-07); grants nothing |
| `post_picks` ★ | post_id, member_id | The people picked for a "Choose people" post until it is published (E19); the snapshot reads them; a pick grants nothing |
| `post_photos`, `photos` ★ | | Files in S3 |
| ~~`upload_tickets`~~ | | Dropped 2026-10-22 (DB-51): the `img` function can't write to the database, so nothing could mark a ticket used. `photos` (id, owner_id, status: ticketed, attached, deleting; created_at) carries the photo's life; receipts are single-use because `verify_receipt` claims a ticketed photo |
| `feed_items` ★ | member_id, post_id, author_id, published_on, day_rank | The inbox (AD-25); newest 300 per member kept |
| `ratings` ★ | id, member_id, place_id, verdict, price_bucket, source (post, did_you_go), source_id, status (pending, active, held, superseded, removed), active_from, created_at | One pending or active rating per member per place (partial unique index on both states, so two posts at once can't create two pending ratings; pass 3) |
| `place_stats` ★ | place_id, eligible_public_post_count, raters, price_givers, worth_weighted, rater_weight, worth_rate, price_median, price_varies, top_tags, score, public_pin | No refresh time stored or shown. No API role can read the table; public outputs use eligible public posts only, require 3 posts for a summary and 3 price-givers for a price, and never use saves or "Been here" taps (P16) |
| `saves`, `been_here` | saves: id, member_id, place_id, created_at, asked_on, answered_on; been_here: member_id, place_id, source (tap, did_you_go), created_at | Owner-only state; never used in public outputs or ranking (P16); "Did you go?" asked once per save (DB-40) |
| `likes`, `comments` | | Comments have `pending_text` too |
| `ranking_comparisons` | | Owner only (FR-POST-10) |
| `notifications`, `notification_prefs`, `push_tokens` | | |
| `reports`, `moderation_items`, `moderation_actions`, `legal_requests` | | Staff only |
| `revocation_log` ★ | kind, ids, new_value, at | Append-only, no content. Every event that takes access away, written by triggers on the tables concerned: post deletion, removal or hide; audience narrowing (with the new audience value, so the replay can apply it); photo removal; comment deletion or hide; account deletion, purge or ban; session revocation and "log out of all devices"; a phone number or recovery email changed; a staff role removed; a place rejected; an invite revoked; a push token removed; block; going private; unfollow or removed follower; list removal or deletion (pass 3 added the events after "photo removal" up to "push token removed", RV3-09). Pulled off-site hourly by the backup account; replayed in time order after a restore (pass 2, EC-63) |
| `abuse_signals` ★ | member_id, kind, value_hmac, created_at | Keyed hashes; retention per NFR-PRIV-09 |
| `rate_buckets` ★ | key (a member ID or a keyed hash, never a raw number), action, window_start, count; limits per action in `rate_limits` (DB-04) | |
| `invites` | code, inviter_id, expires_at, revoked, used_by | |
| `app_config` ★ | key, value | Switches, limits, minimum version, word-list version |
| `search_terms` ★ | term, maps_to | Shared by keyword search and the AI menu |
| `ai_query_cache` ★ | query_hash, menu_version, prompt_version, model, filters | No question text stored; written only by the `ai-search` function (pass 3) |
| `age_refusals` ★ | identity_hmac, refused_until | Keyed hash of the sign-in identity (the phone number in the beta), kept 30 days, so the 7-day clean-up of logins without a profile doesn't erase an under-18 refusal (pass 3, RV3-18) |
| `staff`, `audit_log` | staff: login_id, role (`founder` or `moderator`), totp_factor_id, added_at. audit_log: at, staff_id, action, target_ids, reason | Staff logins are never members and have no phone number (DB-07). Each role is pinned to one authenticator app; the staff check reads the session's level and factor from Supabase Auth's tables, not the token. The audit log is append-only: one row per staff action, IDs and a short reason, no content, purged after 12 months; founders add and remove staff over a direct connection ([moderation playbook](../operations/moderation-playbook.md) §2a) |

### 4.3 The API (C-03)
Every function first checks the session still exists (the token's `session_id`), the member is active and has accepted the community rules.

| Group | Functions (examples) |
|---|---|
| Map | `get_pins_tile(z, x, y, category)` (shared, via the `edge` function), `get_follow_pins(bbox)`, `get_weekend_strip(lat, lng)` |
| Places | `get_place(public_id)`, `get_place_preview(place)` (per viewer), `get_place_posts(place, order, cursor)`, `add_place(...)` |
| Posts | `request_photo_uploads(count)`, `create_post(acting_member, ...)`, `update_post`, `change_audience(post, audience, list, picks, post_now)` (F-07), `delete_post`, `get_post` |
| Social | `follow` (a private account gets a request), `unfollow`, `respond_request`, `remove_follower`, `block`, `unblock`, `mute`, `get_followers(username)`, `get_following(username)` (a private account's lists only for itself and approved followers, FR-SOC-11; members only; `get_followers` tested in the prototype, pass 3) |
| Lists | `create_list`, `rename_list`, `set_list_members`, `delete_list` |
| Feed | `get_following_feed(cursor)`, `get_near_feed(lat, lng, cursor)` |
| Saves | `save_place`, `unsave_place`, `mark_been_here`, `answer_did_you_go` |
| Search | `search(text, lat, lng)`; AI search calls `search_with_filters(...)` |
| Profile | `create_profile(username, dob, invite_code, rules_version)`, `update_profile`, `get_profile`, `set_private` |
| Settings | `get_settings`, `set_notification_prefs`, `request_account_deletion`, `restore_account`, `add_recovery_email` (FR-AUTH-19; gives the same answer whether or not another account already holds the address, and emails that account's owner instead; never Supabase's `updateUser({email})` directly, which answers `email_exists`; pass 3, RV3-07), `change_phone` (needs a fresh code to the current number, then a code to the new one; FR-AUTH-18) |
| Reports | `report(target_type, target_id, reason, note)` |
| Config | `get_app_config()` |
| Analytics | `log_ui_events(batch)` (interface events only; capped) |

**Rules for every function:**
- Inputs validated; page sizes capped.
- Others' content carries dates, never times (FR-POST-08); no sequence numbers or time-ordered IDs (AD-28).
- Cursors are encrypted with OpenPGP symmetric encryption (a random session key and an integrity check) with keys in Supabase Vault (AD-28).
- Anything a block hides returns exactly what "not found" returns, including follow, request and profile calls: a block, an unknown member and an inactive member all give the same answer (pass 2; follow, request answers and profiles tested in pass 3).
- No function returns a score, rank or other number computed from hidden posts (AD-11, pass 3).
- Anything carrying a member's location is a POST, never a GET (location never in an address, so never in logs). The one exception is the shared pin tile (`z/x/y`), which names a map area, not a person; it goes through CloudFront and the `edge` function; CloudFront access logs are off and the function never logs addresses.
- Breaking changes get a new name (`get_place_v2`); the old one stays until no supported app version uses it.

### 4.4 Edge Functions (C-04)
TypeScript, pinned to London, used only where SQL can't do the job. **Every function authenticates its caller** (pass 1, RV1-15): member functions read the member from the token and refuse anonymous callers; none accepts a member ID from the caller; `jobs` accepts only a secret header (kept in Vault for the database and in function secrets), compared in constant time; `request-code` and `check-code` are unauthenticated entry points that enforce the beta's tester, country, attempt and device rules; `send-email` is called by Supabase Auth and verifies its signed webhook (the "Standard Webhooks" signature with the hook secret) and builds links only from our own configured site address, never from addresses in the payload, so it can't be used to send NOW-branded phishing (pass 2). The `send-sms` hook is for the post-registration route, not the beta.

| Function | Job |
|---|---|
| `request-code` | Turnstile, country allowlist, tester-list and rate-limit checks; same immediate answer for every number; sends the VerifyNow request in the background and stores a server-only attempt record (decision 0012) |
| `check-code` | Checks attempt expiry, use, device binding and guess count; checks the code with VerifyNow and exchanges a single-use Supabase sign-in token for a session (decision 0012) |
| `sms-gate` | Proposed app-attestation and send-ticket route (EC-127), not used in the beta; review after migration to the Send SMS hook if its limits require it |
| `ai-search` | Parse a question into filters (section 4.7), run the search as the member |
| `share-in` | TikTok caption lookup and place suggestions (F-13) |
| `send-sms` | Supabase Auth's future Send SMS hook (0009, decision 0012 "Way back"); not used for beta sign-in |
| `send-email` | Supabase Auth's "send email" hook, for recovery-email verification only in the beta (FR-AUTH-19): per-address limits, then Resend |
| `jobs` | Every 30 seconds from Supabase Cron: pushes, photo deletions, account purges, founder safety alerts; Apple token revocations once Apple sign-in is added (Later) |
| `account` | Data export (FR-SET-02); new-device notices (FR-AUTH-18); Apple sign-in token revocation at deletion once Apple sign-in is added (Later, EC-28) |
| `health` | Returns an error when any job has stalled (section 4.12) |
| `backup-feed` | Gives the backup account's Lambda function the new `revocation_log` rows (kinds, IDs and times, no content) since its last read. It accepts only requests signed with an Ed25519 key that lives in the backup account; production holds only the public half, which can't sign (pass 3, RV3-08) |

### 4.5 Photo service: `img` Lambda function, S3 and CloudFront (C-05)

```mermaid
sequenceDiagram
  participant A as App
  participant P as Postgres (api)
  participant W as img function (Lambda, London)
  participant R as S3 bucket (London)
  A->>P: request_photo_uploads(3)
  P-->>A: 3 photo IDs + signed tickets (10 min)
  A->>W: PUT /u/{photo_id} + ticket + JPEG
  W->>W: check ticket, size, file type, dimensions
  W->>R: store incoming/{photo_id} (only if absent)
  W->>W: sharp: re-encode WebP 1080 px and 400 px, metadata dropped
  W->>R: store p/{photo_id}/l and s, delete incoming
  W-->>A: receipt (signed)
  A->>P: create_post(..., photos with receipts)
  P->>P: verify receipts, owner, 1-5 photos
```

- **Phone first:** shrink to 1,440 px, JPEG quality about 0.7 (about 150–250 KB, NFR-PERF-03).
- **Upload route** (v5 review, EC-128; settled in pass 4, RV4-01): CloudFront's Origin Access Control in front of the `img` function URL, and the app sends the SHA-256 hash of each photo with the PUT. **Fallback only if the hash fails on low-end phones:** the `img` function checks the ticket first and then issues a presigned S3 **POST** with a size limit (`content-length-range`, 3 MB) to `incoming/`, and finishes on the S3 event. Never a presigned link from Postgres or Supabase: that would need a stored AWS key (section 4.13 says none exists), and a presigned PUT can't limit size.
- **Function checks:** ticket valid (signed with an active key; retired keys are refused, pass 3), for this photo and member, unused: the function writes `incoming/{photo_id}` and `p/{photo_id}/…` only if they don't exist yet (S3 conditional writes, `If-None-Match`), so a ticket reused within its 10 minutes can't overwrite a finished photo (pass 3, RV3-15); under 3 MB; JPEG, PNG or WebP by content; dimensions read from the file header first and refused above 6,000 px, and `sharp`'s input pixel limit set to match, so a crafted file can't exhaust the function's memory (v5 review); animation refused (NFR-SEC-11).
- **Re-encode:** WebP at 1,080 px and 400 px with `sharp`, which keeps no metadata unless told to (the function never tells it to); a test checks the output carries no EXIF or XMP; rotation applied first; original deleted (NFR-PRIV-08).
- **Serving:** `https://img.<domain>/v1/{photo_id}/{s|l}?e=…&k=…&s=…`. Postgres signs only after `private.can_view` passes for the post that holds the photo (AD-29). A CloudFront Function checks signature and expiry on every request, before the cache (keys in CloudFront KeyValueStore); CloudFront then serves from its cache (keyed by photo, not signature, 10 minutes) or from S3 through Origin Access Control, so the bucket is never public. **Accepted risk** (pass 3, RV3-15): the link key is a shared secret (HMAC), so whoever steals it from the CloudFront key store can sign links for any photo ID they know. Photo IDs are random and never shown for posts a viewer can't see, and the key rotates yearly and on any suspicion. Ed25519 links (CloudFront would hold only the public half) need signing outside Postgres, because pgcrypto can't make Ed25519 signatures; revisit before public launch.
- **One expiry rule for every photo** (pass 1, RV1-08): valid until the end of the next 30-minute window, 30–60 minutes. Every viewer in a window gets the same link, so caches still work. The phone's cache is keyed by photo, so renewed links don't download again.
- **Takedown:** delete from S3, then invalidate the photo's paths in CloudFront (EC-65); an optional list of revoked photo IDs in the key store, checked by the CloudFront Function (founders, EC-21).
- **Buckets:** in London (`eu-west-2`, Supabase's region), encrypted at rest with S3-managed keys (SSE-S3, so the backup account's read role needs no key grant; pass 4, RV4-06), with S3 Block Public Access on for the whole account: photos, plus a separate **quarantine** bucket in the backup account for illegal images, reachable only with Isaac's offline login and locked (S3 Object Lock) for the period the lawyer sets (EC-48).

### 4.6 Public web (C-06)
**The `edge` function's rules** (pass 2, RV2-12; AWS in v5), written down and tested because everything else relies on them:
- It strips `Authorization` headers and cookies, and calls Supabase only as a guest with its secret header; it never forwards a member's identity.
- It caches only an allowlist of guest functions; it never caches a request that arrived with a token, or a response marked private. **CloudFront caches GET requests only** (v5 review): pin tiles, place pages and share pages are cached; guest calls that carry a location are POSTs (section 4.3) and always reach the function, so the reserved-concurrency brake and WAF limits are what protect the database from them.
- Rate limits per address (AWS WAF rate-based rules) are sized for carrier NAT (many phones share one address). **A global brake on guest cache misses** sits on top: the function's reserved concurrency (a fixed maximum of copies running at once) caps guest database calls, so scrapers rotating addresses can't run up the Supabase bill, which has no hard cap (0010); past the budget, guests get cached data or "try again later". Parameters are checked before any database call: zoom 10–18, tile numbers inside the grid, page sizes capped (pass 3, RV3-20; the database checks them again).
- CloudFront access logs are off; the function never logs addresses or request bodies; every function's CloudWatch logs are kept 14 days (v5 review).
- Two secrets are accepted during a rotation.

Public pages through CloudFront (static files from S3; share and invite pages rendered by the `edge` function from the public projection only):
- `/p/{public_id}`: shared place page (FR-SHR-01). Public posts from public, active accounts at live or closed places; a public summary appears only after 3 eligible public posts, and a price also needs 3 distinct price-givers. Saves and "Been here" taps do not affect public results. Open Graph preview for WhatsApp. Nothing about the sharer. Cached 5 minutes.
- `/i/{code}`: invite page: how to join the beta. iPhone: the public TestFlight link. Android: the page collects the tester's Google Play email, which a founder adds to the internal testing list (up to 100 testers; Play testing tracks admit listed emails only; RV1-33; Isaac, 2026-10-15). The invite code to enter in the app.
- `account.<domain>/delete` (pass 1, RV1-12; own subdomain in pass 2): **the visitor must sign in** with a phone number and a fresh SMS code (Supabase Auth on the web; FR-AUTH-18) and then confirm; the page calls `request_account_deletion` as that member and signs out straight away. Rate-limited, strict content security policy, and on a different subdomain from the share pages, so a script hidden in member text on a share page can't reach the session. Nobody can delete someone else's account by typing their phone number.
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
- **Cache key:** hash of the normalised question + menu version + prompt version + model. **The model receives the same normalised text the key was made from** (pass 3, RV3-21): otherwise characters removed by normalisation (invisible tag characters, for example) could carry instructions whose answer is cached for everyone asking the same question. Only the `ai-search` function can write the cache.
- **Fallbacks:** keyword search runs at the same moment and stays on screen if the AI times out, errors or refuses.
- **Limits:** per member per day (NFR-AI-02; start at 30); **a hard monthly cap enforced in `ai-search`** (0010, NFR-COST-02; amount set by the founders inside the planning budget), with a global daily budget inside it (start at $5); Anthropic's own spend limit as a backstop. When the cap is reached, AI search switches off and keyword search stays.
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
| `publish_due_posts` | every minute | Each due post goes through **the one publish step** (`publish_post`): Lagos date, random day rank, list snapshot from the list's current members who are still friends (AD-14), picks trimmed to current friends, rating activated, inbox rows for every follower (inbox rows are only candidates; via a queue for accounts with over 1,000 followers), "posted near you" queued for allowed people (FR-POST-07, FR-NOT-04). **Each post is published on its own** (pass 2): one that fails, for example because its list was deleted during the wait, is held with the reason and its author is told, and the rest still publish. A database trigger refuses any other way of making a post live (EC-76). **Pass 3:** only a post that has never been live and is `scheduled` or `held` can be published or held, so a post deleted or removed during the wait can never come back (RV3-01); a post whose author was banned or asked for deletion during the wait is held, not published (RV3-17); a post another run is already publishing is skipped (`FOR UPDATE SKIP LOCKED`), and a deadlock or lock timeout leaves the post for the next run instead of holding it; before taking the list snapshot it locks the list rows and the follow rows between the author and each member, so a removal or unfollow at the same moment waits and then cleans up what was written (RV3-04) |
| `apply_due_audience_changes` | every minute | Applies widenings whose delay has passed (AD-14, F-07): the new audience, the list snapshot or picks as they are then, notifications to the newly allowed people. A widening on a post removed or deleted meanwhile, or to a list deleted meanwhile, is dropped (pass 3) |
| `purge_deleted_posts` | daily | Erases posts 30 days after their author deleted them, with their photos, and cuts exact times to dates once the abuse-signal retention has passed (pass 3, RV3-22) |
| `refresh_place_stats` | hourly at :05, every place with activity in 90 days; nightly for all | Totals, pin eligibility, scores (AD-12) |
| `burst_check` | every 10 minutes | Burst rules on ratings, saves, likes and "Been here" (F-17); flag mode in the private beta, hold mode before public launch (FR-POST-17) |
| `jobs` Edge Function | every 30 seconds | Drains queues: pushes, safety alerts, photo deletions (Apple revocations once Apple sign-in is added, Later) |
| `push_receipts` | every 15 minutes | Removes dead push tokens |
| `did_you_go` | daily 18:00 Lagos time, spread over an hour | Prompts for saves 3–5 days old (FR-SAVE-03) |
| `purge_deleted_accounts` | daily | Deletes accounts 30 days after the request unless restored or on legal hold (FR-SET-03) |
| `cleanup` | daily | Unused upload tickets and files, expired invites, old rate buckets, abuse signals past retention (NFR-PRIV-09), analytics past 13 months, inboxes beyond 300 items, logins with no profile after 7 days (an under-18 refusal survives in `age_refusals` for its 30 days, RV3-18) |
| `consistency_check` | nightly | Lists contain only friends; no snapshot row between non-friends; inbox rows only for followers. It deletes any stale row it finds, logs it and alerts (it should find none) |
| Backup function (Lambda in the backup account) | hourly | Pulls new revocation-log rows through `backup-feed`, copies new photos through its read-only role, and applies deletions to copies whose lock has ended (AD-20, pass 3) |
| `beta_end_cleanup` | once, on the date in the beta plan | Deletes tester data that isn't moving to the public app (NFR-PRIV-07) |
| `weekly_report` | Mondays | The six beta measures (FR-TEAM-02) |

Bulk operations (imports, restores) run in a **bulk mode** that per-row triggers honour only in that bulk session and never in a member's or guest's session (tested: a member who sets the flag still triggers the clean-up), then rebuild derived data in one set-based step and run `consistency_check`. The flag is set for one transaction only (`set_config(..., true)`), never for a session, because Supabase's pooler hands connections to other jobs (pass 3). Switching triggers off for the table would switch them off for every member at the same time (pass 2, RV2-13). For larger jobs, the app's read-only switch is turned on first.

### 4.9 Notifications (C-09)
- A notification is a row first (the in-app inbox is the source of truth), then a push through Expo with **enhanced push security on**, so a leaked push token can't be used to send fake NOW notifications (RV1-35).
- Push text is generic: no place names, post text or list names (FR-NOT-03). The push carries only the notification ID; the app fetches details through a permission check (NFR-SEC-18).
- Each type can be switched off (FR-NOT-02). Quiet hours 22:00–08:00 in the member's own time zone (default Lagos) except security messages. At most one "posted near you" a day. **As built (DB-44, proposed, Tolu to confirm):** a switched-off type makes no notification at all; quiet hours hold back only the push, so the notification waits in the app and no push follows at 08:00; notifications are kept 90 days. Every read, and every push when it is sent, checks again that the member may still see what it is about (T-23).
- "Near you" uses the member's optional home area, never live location (EC-14).
- **Safety alerts to the founders** (pass 1, RV1-26): a report in a safety category (threat, home address, child safety, illegal image, stalking) pushes and emails both founders at once.
- Tecno and Infinix battery savers can delay pushes; high priority is used for visible notifications (EC-17).

### 4.10 SMS and email (C-10)
- **Beta code flow** (decision 0012): `request-code` checks Turnstile, parses the number with libphonenumber, enforces the country allowlist and per-number, per-device, per-network and IP limits, and checks the tester list. It gives the same immediate answer for every number and sends only for testers in the background. A sign-in-attempt row stores a random `attempt_id`, a keyed phone hash, VerifyNow's `verificationId`, install ID, expiry and guess count; the `verificationId` never leaves the server.
- **Code check:** `check-code` rejects unknown, expired, used, wrong-device or locked attempts with one generic answer. It allows at most 5 wrong guesses, verifies with VerifyNow, marks the attempt used in a single conditional update, then creates or finds a phone-confirmed Supabase user and exchanges a one-time admin sign-in token on the server for a normal session. The app gets the session only over HTTPS; the token never reaches the phone.
- **Supabase settings:** public sign-up, email sign-in and the built-in phone provider stay off. The service key and VerifyNow credentials live only in Edge Function secrets. NOW-controlled logs never contain codes, `verificationId`s, sign-in tokens, sessions or full phone numbers (NFR-SEC-25). VerifyNow may log codes and numbers in URL requests; confirm its data location and retention, request-body support and DPA before tester data (decision 0012 condition 5).
- **Delivery and fallback:** resend after the cooldown, then a founder-run support check; the person keeps browsing as a guest. Test delivery on MTN, Airtel, Glo and 9mobile, including DND numbers, and each allowlisted country before the beta (NFR-REL-07). Do not promise a WhatsApp or voice fallback.
- **Way back after registration:** enable Supabase phone sign-in with the `send-sms` hook and retire `request-code` and `check-code` (decision 0012). The proposed app-attestation/send-ticket and verify-rate-cutoff work (EC-127, EC-130) is not a beta dependency and must be reviewed against that route before use.
- **Email** is used only to verify an optional recovery email (FR-AUTH-19) and for founders' alerts: Resend's free plan, from a domain we control (SPF, DKIM). Email sign-in returns only when FR-AUTH-03 and FR-AUTH-05 do (Later).

### 4.11 Admin console (C-11)
- The app's admin screens built for the web, at `admin.<domain>`, behind Cloudflare Access (free up to 50 users). Kept in v5 as a free tool that hosts no member data (Isaac, 2026-10-15).
- **Access hides the console; it does not guard the database.** The guard is in the database: every `admin_api` function requires a staff role, multi-factor sign-in (`aal2`) and a sign-in within 12 hours, and writes `audit_log` (NFR-SEC-07, NFR-SEC-09, NFR-SEC-17), apart from DB-16's three service-key functions, which no staff login can call.
- **Separate staff logins** (founders decide, RV1-05): staff accounts that can't post or follow, so no phone carries staff power.
- Strict content security policy; member text shown as plain text only (a script hidden in a post can't run in the console).
- Moderators see only held or reported items. Looking up a member's phone number or recovery email is founders-only, logged with a reason (NFR-SEC-17).
- Queues: safety, photo complaints, held posts and comments (including held edits), reports, under-18 reports, new places, bursts with the testers' invite groups (flagged within a day in the beta; FR-MOD-03, FR-TEAM-04; [moderation playbook](../operations/moderation-playbook.md)).
- Clearing a held post sends it through the same publish step as the scheduler (date, rank, snapshot, inbox, notifications), never a bare status change (EC-76). Only a post that has never been live can be held or cleared (pass 3).
- **Hide and keep are separate from hold and clear** (pass 3, RV3-02): hiding a live post makes it `hidden`; "keep" returns it to `live` exactly as it was (same date, rank, audience rows and inbox rows), with no new snapshot, no new inbox rows and no notifications. Re-publishing a once-live post would give it to people added to a list since, move its date and notify again.
- **Approving a held edit names the text the moderator read** (its SHA-256 hash). If the author changed or replaced that text since, the approval is refused and the item shows again; a later clean edit replaces any edit waiting for review (pass 3, RV3-05).

### 4.12 Monitoring (C-12)
- **`health` fails** (so the uptime monitor alerts both founders) when (pass 1, RV1-13):
  - the oldest due, unheld post is more than 5 minutes late, or any post failed to publish in the last hour (a held-on-failure post is a moderation item, but a pattern of failures is a bug, so it also alerts);
  - any queue's oldest message is over 10 minutes old or has been read over 5 times;
  - the scheduler's run log shows failures in the last hour, or any job's last success is older than twice its interval (a job that silently stopped running, pass 2);
  - an account is past day 30 and not purged;
  - database disk passes 80%.
- **Quota alerts** at 50% and 80% of Supabase egress, Edge Function calls and disk; AWS Budgets alerts and CloudFront plan usage; Anthropic and Resend limits (NFR-COST-02).
- **Sentry** (EU region) for the app, Edge Functions and Lambda functions, with the scrubbing settings in section 4.1.
- **Supabase logs** (kept 7 days on Pro); slow-query report; Supabase's security advisor fails CI on findings such as an owner-mode function without a fixed `search_path`. The advisor doesn't flag a `search_path` that is fixed but not empty, so CI also runs the prototype's own check: every function in `api`, `admin_api` and `private` must set it to empty (pass 3, RV3-14).
- **Backups are fresh:** `health` also fails when the newest locked dump is over 8 days old or the backup function hasn't read `backup-feed` for 3 hours (pass 3).

### 4.13 Delivery and environments (C-13)

| Environment | Database | Photos and pages | App |
|---|---|---|---|
| Development | Local Supabase (Docker) or a free dev project | Functions run locally; a development AWS account | Expo development build (EAS Update allowed here) |
| Staging | Free Supabase project in a separate organisation | A separate staging AWS account | Internal preview builds |
| Production | Supabase Pro, London | Production AWS account, London buckets, CloudFront | Store, TestFlight and Play-testing builds only |

- **CI on every pull request:** type checks, lint, unit tests, database tests including the access-control suite and its positive twins, the callable-function allowlist, Supabase advisors, dependency scan (Dependabot and `npm audit`, critical findings block, NFR-SEC-08), secret scan.
- **GitHub hardening** (pass 1, RV1-06): actions pinned by commit hash; no `pull_request_target`; production deploys only from `main` through a protected environment that needs the other founder's approval. Store submissions run only from that environment too (AD-23). Deploys to AWS sign in through GitHub's OIDC, so no long-lived AWS key exists anywhere. Backups don't run from this repository at all: the dump runs in the separate private backup repository (AD-20, pass 3).
- **Database changes** follow "expand, then contract".
- **Secrets:** GitHub environment secrets, Supabase function secrets and Vault, AWS Systems Manager Parameter Store (encrypted) for Lambda secrets, CloudFront KeyValueStore for the photo-link keys, a password manager; none in the repo (NFR-SEC-03). EAS holds build-time settings only, never store-submission credentials (AD-23, pass 3).

### 4.14 Place data pipeline (C-14)
1. DuckDB SQL extracts Overture places for the area.
2. In-scope categories and a minimum confidence only; Overture categories mapped to NOW's chips.
3. Load into staging; match by Overture ID, then by name similarity and distance (under 50 m). **Pending member-added places are never touched by an import** (pass 1).
4. Duplicates merge into one place through a merge procedure: posts move to the surviving place; per member, duplicate ratings, saves and "Been here" taps are merged, keeping the newest; the old ID points to the new one, resolved by an owner-mode lookup so old links still work (EC-37).
5. **A place that closes keeps its posts:** closed places stay visible with a "Closed" label and their totals, but are never pins (pass 2; tested: in the first version, members' posts vanished when a venue closed).
6. Licence re-checked each release; attribution in the app (FR-PLC-01, NFR-LEG-01).

### 4.15 Base map: Protomaps on AWS (C-15)
New in v5 (Isaac, 2026-10-15; AD-30). Replaces OpenFreeMap.
- **The map file:** a Protomaps base map of Nigeria (about 400 MB, zoom levels 0–15; MapLibre zooms past 15 without adding detail) in a private S3 bucket in London, rebuilt from OpenStreetMap at most monthly. The style, fonts and icons sit beside it, so the map depends on no outside service.
- **Served as ordinary tiles:** phones never read the big file directly. The `tiles` Lambda function reads the piece it needs and returns standard `z/x/y` vector tiles; CloudFront caches them for a long time, with the map version in the address so a new build never mixes with old tiles. Phones then cache tiles the normal way on Android and iOS (EC-123).
- **Attribution** (pass 4, RV4-04): the base map is built from OpenStreetMap (Open Database Licence), so "© OpenStreetMap contributors" with a link is shown on the map at all times, beside the Protomaps and Overture credits (NFR-LEG-01, legal item 23). The tiles are a produced work under the licence: attribution only; NOW's own place data stays separate (0008 condition 4).
- **Detail:** the base map's detail is OpenStreetMap's, the same as every other non-Google map. How complete Lekki, VI and the mainland are is checked in the spike against Google Maps. NOW's own detail is its pins and Overture places.
- **Scraping and cost:** CloudFront's flat-rate plan has no overage charges for its distribution (any extra distribution is pay-as-you-go, EC-124); AWS WAF limits requests per address; a tile names an area, not a person, and carries no member data.
- **Failure:** tiles fail → the list view (P8, NFR-REL-06), and the phone still shows the areas it has cached. Recovery is a redeploy; there is no outside map vendor to switch to.
- **Speed:** CloudFront has had an edge location in Lagos since 2023; whether each carrier reaches it is checked in the spike (EC-68).

---

## 5. Key journeys, step by step

"DB" means the database enforces it, so the app can't skip it.

### F-01 First open as a guest (FR-AUTH-01, FR-AUTH-12, FR-MAP-01 to 09)
1. The very first open shows one welcome screen (FR-AUTH-12, decided by Tolu); Explore goes straight to the map as a guest. After that, the cached map from last time shows at once, then refreshes (NFR-PERF-01).
2. Location: explanation first, then the phone's prompt; "no" opens the area picker (FR-MAP-02).
3. Pins come from the `edge` function per tile, cached 60 seconds (FR-MAP-03, FR-MAP-10). Tapping a pin shows the card at once from the pin data; the photo arrives through `get_place_preview` (NFR-PERF-02).
4. If tiles fail, the list view opens with the same results (NFR-REL-06).

### F-02 Sign-up and sign-in (FR-AUTH-02 to 19, FR-PROF-01 to 04)
1. An action that needs an account → a short explanation → "Continue with phone" → phone number (+234 preset; allowlisted countries accepted, others refused with a clear message, FR-AUTH-14) → the app gets a send ticket from `sms-gate` with its attestation (proposed, EC-127) → SMS code (Turnstile on the request; in the beta, codes go only to numbers on the tester list, with the same answer either way; accepted by both founders, 2026-10-15) (FR-AUTH-13, FR-AUTH-16).
2. `create_profile` (DB): username rules and reserved words (FR-PROF-01, FR-PROF-10); date of birth checked and thrown away, only "18 or over" kept (FR-AUTH-07); a refusal is remembered for 30 days so it can't simply be retried (founders, EC-62), as a keyed hash of the sign-in identity in `age_refusals`, because the login itself is deleted by the 7-day clean-up (pass 3, RV3-18); rules version recorded (FR-AUTH-10); invite code in the beta.
3. A login without a profile can do nothing and is deleted after 7 days.
4. The guest's interrupted action completes (FR-AUTH-02). Same response whether a number has an account or not (NFR-SEC-12).
5. **New device** (FR-AUTH-18): after sign-in the app registers its install ID with the session; the API refuses a session that hasn't registered, so the step can't be skipped (proposed, A.10). A new device sends a notice to the member's other devices and, if set, the recovery email. A fresh code is needed before changing the phone number or deleting the account (Supabase reauthentication). **These codes are never stopped by the SMS cap** (proposed, A.10): a share of the monthly cap is kept for them, and if a code still can't be sent, a founder-run, logged support check deletes the account (EC-129), because deletion is required by Apple, Google and the NDPA.
6. **Recovery** (FR-AUTH-19): after the first week, the app suggests "Add a recovery email". Adding it goes through our own function, which answers the same whether or not the address belongs to another account and emails that account's owner instead, so members can't use it to find out who uses NOW (pass 3, RV3-07). **Replacing an existing recovery email waits 24 hours** unless a fresh code to the current phone confirms it; the current address is told at once, and the member, or "log out of all devices", can cancel it (decided by Tolu, 2026-10-23; NOW-SF-141). A first recovery email added from a phone first signed in within the last day waits 24 hours the same way, so a stolen session can't plant one (Tolu, 2026-10-23). **Support never hands over an account without proof** (pass 2): only through the verified recovery email or a founder-run, logged support check (FR-AUTH-19); otherwise the person starts a new account, as on Instagram. **Recycled numbers** (E14, which Tolu put after the beta and before public launch; Junior's proposal for then): a sign-in by code to an account unused for 90 days or more needs a code sent to the recovery email too, or waits for the support check, so a number's new holder never gets the account on the code alone (EC-126). In the beta, the new-device notice (step 5) is the only guard. Silence from the owner is never proof (EC-64; founders may add a 30-day cooling-off route for long-inactive accounts, with notice in the app and by email).

### F-03 Posting (FR-POST-01 to 09, 11, 15; FR-AUD-01 to 07)
1. Pick the place (nearby or search) or add one (F-18).
2. Photos uploaded with tickets (section 4.5). Verdict, price bucket, tags, text, audience, when it shows.
3. `create_post(acting_member, ...)` (DB): the acting member matches the token (EC-61); rate limit; receipts verified; 1–5 photos; text length; audience valid; past visit within 3 months (FR-POST-15).
4. **Rating:** a rating in the last 30 days, **pending ones included** (pass 2), is reused and its verdict is shown locked ("You rated this 12 days ago"); otherwise a new rating is created as **pending**, and becomes active only when the post goes live (AD-12, EC-08). Counting pending ratings stops two ratings for one place colliding at publish; the unique index covers pending and active ratings, so two posts made at the same moment can't both create one (pass 3).
5. **Risky words** (DB trigger on every text write, pass 1): a new post is held; an edit to a live or hidden post keeps the old text and holds the edit; a removed or deleted post never changes status this way (pass 3) (FR-POST-06, EC-60). The text is normalised first: compatibility forms folded (full-width letters), accents and tone marks removed, everything that isn't a letter or digit turned into a space, then whole words and phrases matched without regular expressions, so punctuation, line breaks and look-alike letters don't hide a word and "scampi" doesn't trip "scam" (pass 3, RV3-16, tested). Spelling tricks such as "sc4m" still pass; reports are the backstop.
6. Status `scheduled`. **The member's timer** (0010 as amended 2026-10-22, FR-POST-19): about 1 hour by default, or the member's own delay on a dial from 5 minutes to 24 hours, used exactly, or tonight or tomorrow morning. The default, tonight and tomorrow morning get a random extra of 0–30 minutes and go out at the next quarter-hour, so the default is 60–105 minutes. "Tonight" is 22:00 Lagos time and is offered only before 21:00; "tomorrow morning" is 08:00 (the same day when chosen before 05:00). Only `publish_at` is stored, never the choice. **"Post now":** shows within a minute; the app warns that people may then know the member is there. No location is used to decide when the member has left (0010).
7. Until it is live, the post appears nowhere except to its author (FR-POST-07). Edits to the audience during the wait apply, because the snapshot is taken at publish.

### F-04 Publishing (FR-POST-07, FR-NOT-04)
Every minute, due posts that aren't held go live: Lagos date and random day rank; the audience snapshot for lists and picks; the rating activated; inbox rows for followers allowed to see the post; "posted near you" queued for allowed people. Nothing else changes until the next hourly totals refresh.

### F-05 Following and friends (FR-SOC-01 to 05, 10, 11)
- `follow`, `unfollow`, `remove_follower`, `respond_request` and `block` each take a lock on the pair for the transaction, so two simultaneous actions by the same two people can't miss each other (AD-26).
- **Anything that checks friendship before writing a list or audience row locks the follow rows first** (pass 3, RV3-04): publishing, `set_list_members`, picks and audience changes take a key-share lock on the follow rows between the author and each person before the check. An unfollow or block has to delete those rows, so it waits, and its clean-up then sees the new rows; if it came first, the check sees it. Without this, a row written at the same moment as an unfollow could survive and come back on re-friending. Reasoned through, not tested: the prototype has a single connection; the build's test suite needs a two-connection test on real Postgres.
- Friends = both follow each other, worked out when read. "@ada followed you back: you're now friends" is sent by `follow` when it sees both directions.
- **Any follow ending** (unfollow, remove follower, block) means the two are no longer friends, so both are removed from each other's lists and every snapshot row between them is deleted, unconditionally; access to friends, list and picked posts ends at once (FR-AUD-04). Re-friending doesn't bring old access back (EC-04), including after a block and unblock (pass 2: the first version skipped the clean-up when a block removed both follows at once; reproduced and fixed). The unfollower's inbox drops that author.
- A new follow puts the author's newest 20 posts into the follower's inbox.
- Switching to private keeps followers (FR-SOC-05); the member's public posts leave every public surface at once, because public-ness is computed when read (AD-26). Pending requests on going public are approved automatically, but never one from a blocked or inactive member (founders, EC-46; tested in pass 3).
- **Follow requests** (FR-SOC-03): following a private account creates a request; only the account's owner can answer it, and the answer for a request that no longer exists is "not found" (tested in pass 3).

### F-06 Block and mute (FR-SOC-06, 07)
- **The rule, restated** (founders, pass 1, RV1-09): a block applies whenever either member is signed in. Public posts stay visible to people who are signed out, as on Instagram, because guests have no identity to block. **Proposed, pending the founders (RV1-09, section 15 B):** following-and-friends §6 and §9 still say a blocked person can't see the blocker through any endpoint, and are reworded only if this is accepted.
- Block (DB, one transaction): follows both ways removed, follow requests both ways deleted (pass 3, RV3-19, tested), `block_pairs` written, the blocked member's comments on the blocker's posts hidden. Every per-viewer read excludes blocked pairs: posts, profiles, search, suggestions, comments, likes, "people you follow went", previews. Shared data (pins) carries nothing attributable. Errors caused by a block look like "not found". Only the blocker can see the block exists.
- **Mute** hides the muted member's posts everywhere for the muter: feeds, the "People I follow" map and "people you follow went" (following-and-friends §6).

### F-07 Lists and picks (FR-AUD-01 to 08)
- Names and members are visible to the owner only. Viewers see "shared with a list", never the name.
- Comments and likes on list and picked posts are visible only to the author and to the person who made them (EC-02).
- **Snapshot at publish.** **Deleting a list ends access** to the posts shared with it for everyone on it (pass 2: the safer default; the app says so when deleting). "Save as list" from a pick saves the picked people who are still friends.
- **Changing the audience of a live post** (`change_audience`, pass 3, RV3-13; tested in the prototype and in the property test). The rule: whoever loses access loses it at once; whoever gains it gains it only after the posting delay (the default timer, 60–105 minutes, because the member's original choice is not stored; proposed in v6), or at once with "Post now", from the list or picks as they are then; until then only people in both audiences see the post. FR-NOT-04 notifications go to the newly allowed people when the change applies (by `apply_due_audience_changes`; EC-67, EC-98).

| From → to | At once | After the delay |
|---|---|---|
| Anything → Only me | Only the author | – |
| Public → Friends | Friends (and the author) | – |
| Public or Friends → a list or picks | The friends on the list, or the picked friends (a snapshot) | – |
| A list or picks → another list or picks | People in both: the old snapshot minus anyone not in the new one | Everyone in the new list (as it is then) or the new picks who are still friends |
| A list, picks or Only me → Friends or Public | No change | Friends, or Public |
| Only me → a list or picks | Only the author | The list as it is then, or the picks still friends |
| Friends → Public | No change | Public |

  A newer change replaces one still waiting. A waiting widening is dropped if the post is removed or deleted, or its list is deleted, before it applies. Picked people who stop being friends during the wait are not added, even if they re-friend (EC-04).

### F-08 Place preview and page (FR-PLC-02 to 10, FR-MAP-12)
- **Public summaries** from `place_stats`: public posts only, with no rolled-up summary until at least 3 eligible public posts contribute (P16, accepted 2026-10-17). Below that, show visible posts with their authors, not a place verdict. Friends' views may include friends-only posts the viewer can see. Saves and "Been here" taps never affect public summaries, ranking or search. Held ratings, banned and deleted accounts are left out (FR-POST-16).
- **Photos, posts and "people you follow went"** only from posts the viewer may see (FR-PLC-05, FR-PLC-10). Friends first. The preview photo is picked per viewer (AD-11).
- Team-seeded posts carry "NOW team · visited [date]" (FR-PLC-06).

### F-09 Feeds (FR-FEED-01 to 05, FR-MAP-08)
- **Following:** read from the member's inbox, newest day first, random order within a day; every candidate re-checked by the visibility rule; muted members removed. Older than the newest 300 inbox items: the slower direct query.
- **Near you and "This weekend / Tonight":** public projection, around the rounded location, ranked by weighted likes and recency (F-17); the phone's local day decides "Tonight" or "This weekend".

### F-10 Search (FR-SRCH-01, 02)
- **Keyword:** places (including unpinned Overture places, ranked lower), areas and usernames, with typo tolerance; blocked pairs excluded for members; `search_terms` maps slang ("the island", "chop", "turn up"). Guests search through the `edge` function.
- **AI** (members only): section 4.7.

### F-11 Save, Been here, "Did you go?" (FR-SAVE-01 to 03, FR-PLC-08)
Owner-only rows. Saves and "Been here" taps do not affect public outputs (P16, accepted 2026-10-17). "Did you go?" asks once per save, 3–5 days later; "yes" records "Been here" privately and an optional rating (30-day rule applies); only an eligible public post can affect a public summary or ranking.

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
- **Optional:** a post reported in a safety category by 2 established accounts (over 14 days old) is hidden pending review; this is temporary, so a person still decides (founders, RV1-26). It uses the `hidden` state, so "keep" restores the post exactly as it was (pass 3, RV3-02).
- Staff act through `admin_api`: keep, ask for a correction, hide, remove a photo, strike, pause posting 7 days (second strike), restrict rating, ask for an extra check, ban (FR-MOD-04, FR-MOD-08). **Extra check in the beta:** confirm a fresh SMS code, or add and verify a recovery email.
- A held edit is released by a staff function that marks the text as reviewed, so the risky-word check lets it through, and logs the approval (pass 2; tested: before this fix an approved edit could never go live). The approval carries the hash of the text the moderator read and is refused if that text changed (pass 3, RV3-05, tested).
- "I'm in this photo" removes the photo (FR-MOD-02). Illegal images go to the quarantine bucket (EC-48).
- Legal and government requests are logged in `legal_requests` (FR-MOD-05).

### F-16 Account deletion, restore and data export (FR-SET-02, FR-SET-03, FR-AUTH-08)
1. Request in the app or on `/delete-account` after signing in: status `pending_deletion`; everything the member made disappears at once; sessions signed out; push tokens removed; Apple tokens revoked after the member confirms with Apple, once Apple sign-in is added (Later, EC-28).
2. Signing back in within 30 days offers "Restore".
3. After 30 days (unless on legal hold): the member's rows and photo files are deleted, each deletion written to `revocation_log`; totals recalculate at the next refresh.
4. Backups age out within their retention (EC-30); the photo mirror applies the deletions once each locked copy's lock ends. A restore replays `revocation_log` (EC-63).
5. **Export:** the `account` function builds one JSON file of the member's own data with links to their own photos valid 7 days, at most once a day. These links are the one exception to the 30–60-minute rule in section 4.5: they cover only the member's own photos, use a separate export key and path, and are listed only in the file sent to the member (pass 3, RV3-24).

### F-17 Rating and ranking integrity (FR-POST-11 to 13, 16 to 18; FR-MOD-08; FR-MAP-04)
- **One weighting function for eligible ranking signals** (pass 1, RV1-18): public ratings and likes from accounts under 14 days old (or with fewer than 3 places rated) count half; one rating per account per place; held signals count nothing. It feeds public summaries and pin ranking, Near you and the "This weekend" strip (open question E12 decides the exact numbers). Saves and "Been here" taps do not feed public outputs (P16, accepted 2026-10-17).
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
| Guest → CloudFront → `edge` function → API | AWS WAF rate limits and CloudFront caching; guest functions run only when the function's secret header is present |
| AWS account → its resources (v5) | S3 Block Public Access on for every account; buckets reachable only through CloudFront Origin Access Control or named roles; one least-privilege role per function; CloudTrail on; IAM Access Analyzer flags anything shared outside the account; all of it as code, reviewed in pull requests (EC-122). **Pass 4 (RV4-03):** development, staging and production sit in one AWS Organization with policies that no account can override: CloudTrail can't be switched off, Block Public Access can't be turned off, the organisation can't be left, and only London (`eu-west-2`) and `us-east-1` can be used (CloudFront's certificates, its firewall rules and KeyValueStore live in `us-east-1`); an alert email to both founders on any root sign-in or change to IAM; GuardDuty's cost checked in the spike |
| AWS backup account (pass 4, RV4-02) | **Outside** that Organization, so a stolen management login can't reach it; root held by Isaac offline, sealed access for Tolu (AD-20). The production bucket lets its read role copy photos, including private ones: a stolen backup account could read them, so its logins are the most protected we have (accepted risk, RV4-05) |
| Phone → `img` function and CloudFront | Upload tickets and links signed by Postgres after the visibility check; file checks; re-encoding (NFR-SEC-11) |
| Edge Functions → outside services | Caller authenticated first; allowlisted hosts only (NFR-SEC-05); keys in function secrets |
| Staff → database | Separate staff logins, multi-factor sign-in and a recent sign-in checked in every staff function, audit log; Cloudflare Access hides the console (NFR-SEC-07, NFR-SEC-17) |
| Founders → production data | No standing access by default: a break-glass role switched on for an incident and off after it (founders may choose a standing read-only role instead, section 15); reads of personal tables and all writes by direct roles, `postgres` included, logged by `pgaudit` and exported daily; direct SQL only in an incident, written in the incident log (EC-59, pass 3 RV3-10). The founders' laptop is shared (R-16), so direct access needs its own browser profile and multi-factor sign-in |
| **People → vendor consoles** (pass 1, RV1-06) | Supabase, AWS (production, staging and backup accounts: root user locked away with a hardware key and no access keys, daily sign-in through IAM Identity Center), Cloudflare (Access and Turnstile only), GitHub, Expo, Apple, Google Play, Anthropic, Message Central/VerifyNow (sender ID and spend), Resend, Sentry, domain registrar: multi-factor sign-in with an app or hardware key on every one, no shared logins, a separate browser profile per founder, recovery codes kept offline |

### 6.2 Secrets inventory (names only)
| Secret | Stored in | Rotation |
|---|---|---|
| Supabase service key | Supabase function secrets only | On any suspicion |
| Database deploy role | GitHub production environment (approval needed) | Yearly and on staff change |
| Database backup role (read-only) | The separate backup repository's scheduled workflow only (AD-20, pass 3) | Yearly |
| Backup upload role (add files only, that bucket only) | No stored key: the backup repository's workflow signs in through GitHub OIDC; the backup function uses its own role | Not needed |
| Read-only access to production photos for the mirror | No stored key: a role in the backup account that the production bucket's policy allows to read | Not needed |
| `backup-feed` signing key (Ed25519 private half) | The backup account's Parameter Store; production holds the public half | Yearly |
| Store submission keys (App Store Connect API key, Play service account) | GitHub production environment (approval needed), never EAS (AD-23, pass 3) | Yearly and on staff change |
| Anthropic key for the CI request check | GitHub CI secret, a separate key with its own low spend limit (pass 3) | Yearly |
| Photo ticket, photo link, receipt and cursor keys | Supabase Vault, the `img` function's Parameter Store entries and CloudFront KeyValueStore; two keys active during rotation; a retired key verifies nothing (pass 3) | Yearly |
| `jobs` caller secret, `edge` function secret, `request-code`, `check-code` and `send-email` secrets | Vault, function secrets and Parameter Store | Yearly |
| Anthropic, VerifyNow, Resend, Expo push access keys | Supabase function secrets | Yearly |
| Turnstile secret key | Supabase Auth's CAPTCHA settings | Yearly |
| Play Integrity service account (decodes Android attestations for `sms-gate`; proposed, EC-127). App Attest needs no secret, only Apple's public root certificate | Supabase function secrets | Yearly |
| Apple sign-in key, Google client secrets (Later, when those sign-in methods return) | Supabase Auth settings, function secrets | When the provider requires |
| AWS access for functions | No stored keys: each Lambda function runs with its own least-privilege role. Production holds no access to the backup account; the mirror is pulled from the backup side (pass 3, RV3-08) | Not needed |
| Backup account login and the quarantine bucket key | Isaac, offline; Tolu holds sealed emergency access to the backup account (founders) | Never online |
| Backup encryption key (private half) | Offline with both founders | Never online |

### 6.3 Threat coverage
Every threat in the [threat model](../security/threat-model.md) maps to a control: T-01 to T-05 (section 7.1, AD-02, AD-03, AD-29), T-06 and T-07 (AD-08), T-08 (section 4.5), T-09 (F-03, AD-28), T-10 (F-18), T-11 to T-14 (F-02, AD-21, section 4.10), T-15 (F-17), T-16 (F-15), T-17 (FR-SOC-10 limits), T-18 (section 4.5), T-19 (F-13), T-20 (AD-27, row caps), T-21 (section 4.11), T-22 (section 6.2), T-23 (section 4.9), T-24 (section 9), T-25 (F-15), T-26 (section 4.7 limits), T-27 (F-02), T-28 (F-15), T-29 (CONTRIBUTING). T-30 (a misconfigured AWS account; section 6.1, EC-122, RV4-02, RV4-03), T-31 (a vendor console taken over; section 6.1) and T-32 (a malicious app update; AD-23).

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

The prototype checks this function against an independent model of [following and friends](../product/following-and-friends.md) §3 on about 1.5 million viewer–post pairs per full run, with zero disagreements (section 17). For speed, the place part of the rule is also written inline in the places policy; the property test checks the two copies against the model on every run, so they can't drift (pass 2).

### 7.2 Time
- Posts show a date, never a time (FR-POST-08); feeds order by day, then at random (AD-28); IDs are random; cursors encrypted.
- Posts appear when the member's timer says (0010, FR-POST-19): by default about 1 hour plus a random 0–30 minutes, at the next quarter-hour (60–105 minutes). Live location is never used (0010).
- Totals change once an hour at a fixed minute; taps, saves, "Did you go?" ratings and posts (including "Post now" posts) count only once an hour old (AD-12, pass 3). A count can't move while the member may still be at the place.
- **Residual risk the founders accept or reduce** (pass 3 corrected this; v3 said a count can't be watched to time a visit):
  - Someone comparing a place's anonymous "been" count with the public posts they can see learns that hidden visits happened, though not by whom. At a quiet place, an owner who watches the hourly verdict can match a new hidden "No" with that evening's customers, to within a few hours.
  - When an account passes its 14-day half weight, every place it rated shifts at the same refresh, which links those ratings together.
  - Ways to blunt this (founders, section 15): refresh verdict and price daily at places with under 10 contributors; round counts above 10 to the nearest 5 (EC-06); apply the 14-day weight change on a random later day per account.

### 7.3 Location and logs
- Phone location is rounded to about 100 m, sent only in request bodies and never stored (NFR-PRIV-02).
- Shared pins and guest reads come through CloudFront and the `edge` function, and base-map tiles through CloudFront and the `tiles` function, so members' IP addresses and viewed areas don't land in Supabase's API logs (which keep the address and IP for 7 days) or with an outside map company. CloudFront access logs stay off.
- Edge Functions never log request bodies. Logs held by Supabase and AWS (function logs, without addresses or bodies) are listed in the data map.
- Photo location data removed on the phone and again by re-encoding (NFR-PRIV-08). No heat maps, no "busy now" (the Strava lesson, section 13).

### 7.4 Who receives data (for the data map and legal item 24)
| Service | Receives | New in this design? |
|---|---|---|
| Supabase (London) | Everything in the database; API, auth and function logs for 7 days | No (logs: yes) |
| Amazon Web Services (production account) | Photos (S3 in London), base-map tiles, public page and guest API traffic through CloudFront; viewers' IP addresses at CloudFront (not logged) | **Yes: photos, map, guest traffic** (v5; replaces OpenFreeMap) |
| Amazon Web Services (backup account) | Encrypted database dumps, photo copies, revocation-log rows (IDs only); dumps deleted at 35 days | **Yes** |
| Cloudflare (Access and Turnstile only) | Staff sign-ins to the admin console; the bot check on sign-in code requests (the visitor's IP address and browser signals) | **Yes** (kept by Isaac, 2026-10-15) |
| Anthropic | Question text only; kept up to 30 days | **Changed: no posts** |
| Message Central (VerifyNow) | Beta sign-in phone number and one-time code; VerifyNow returns a `verificationId` to NOW's server. Provider URL logs may include the number and code; location, retention and DPA must be checked before tester data (D0012 condition 5). | **Yes** (D0012) |
| Resend | Recovery email address and its verification code, only if a member adds one | **Changed** (0009: no sign-in codes) |
| Expo push service, then Google FCM and Apple APNs | Push token and generic text | **Yes** |
| Google and Apple sign-in | Nothing in the beta (Later, 0009) | No |
| Google Play Integrity and Apple App Attest | The app's attestation on each code request: device and app integrity signals, no phone number (proposed, EC-127) | **Yes** (proposed, v6.1) |
| TikTok | The TikTok link a member shared (from our server) | **Yes** |
| Sentry (EU) | Crash reports, scrubbed | **Yes** |
| GitHub (separate private backup repository) | The weekly dump passes through its scheduled workflow, encrypted before upload and never stored there (pass 3) | **Yes** |

Data the members give that the map must list: `home_area_id` (optional), time zone, interests.

---

## 8. Speed and data use

| Target | Requirement | How the design meets it |
|---|---|---|
| Map usable in 3 s on a 3–4 GB phone on 4G | NFR-PERF-01 | Cached map and pins from last session first; pins per tile, compact, cached at CloudFront; base-map tiles cached at CloudFront and on the phone; symbol layers |
| Preview in 1 s | NFR-PERF-02 | Card text travels with the pin; the photo is a small second request |
| Photo about 200 KB | NFR-PERF-03 | 1,440 px on the phone; 1,080 px and 400 px versions served |
| Session under 10 MB | NFR-PERF-05 | First session about 3–4 MB; later 1–2 MB |
| Feed | NFR-PERF-07 | Inbox: 22–30 ms per page in the prototype, against 1.6–3.5 s for the direct query |
| AI answer | NFR-PERF-08 | Keyword results at once; AI refinement about 1.2–2 s for a new question |

Round trips from Lagos to London take about 100–250 ms on mobile networks (about 50 ms is the physical minimum). CloudFront has had an edge location in Lagos since 2023; whether MTN, Airtel and Glo users reach it or one in Europe depends on each carrier's routing; the spike checks it (EC-68).

---

## 9. Reliability, backups and incidents
- **Targets:** best effort in the beta; 99.5% a month after launch (NFR-REL-03).
- **Backups** (AD-20): Supabase daily, 7 days. Weekly: `pg_dump | age | upload` streamed (nothing unencrypted on disk) from the separate backup repository's scheduled workflow, with a read-only database role, to the backup account; photos are pulled into the backup account hourly by its own Lambda function. The bucket is locked for 30 days (S3 Object Lock in compliance mode), so nobody can delete a copy early, not even us; dumps are deleted at 35 days by a lifecycle rule, so a deleted member's data lives in backups for at most 35 days (in the privacy notice, EC-41). Restore test before launch (NFR-REL-02; R-33).
- **Restore procedure** (pass 1, RV1-21; widened in passes 2 and 3): restore; **revoke every session and refresh token** (pass 3, RV3-09); pause the scheduled jobs (`publish_due_posts`, `apply_due_audience_changes`) and clear pending audience widenings the author may have cancelled after the backup (DB-06 review); replay every `revocation_log` event since the backup time in time order (every kind listed in section 4.2, in `at, id` order: narrowing to the stored new value and removing the logged `audience_members_removed` people); run `consistency_check`; staff then re-apply any "keep" of a hidden post and any unban made after the backup, which the log doesn't hold (it records only removals; accepted, DB-57 review); only then let members back in. The log is pulled off-site hourly, so a lost database loses at most an hour of it.
- **What each failure does:**

| Fails | Members see | Recovery |
|---|---|---|
| Base-map tiles (`tiles` function or CloudFront) | List view and search still work; cached map areas still show | Redeploy; AWS status |
| Anthropic | Keyword search only | Automatic |
| VerifyNow | Signed-in members carry on (sessions last up to 180 days); new sign-ups and logins wait; guests keep browsing | Resend after the cooldown, then the founder-run support check (FR-AUTH-17) |
| Resend | Recovery-email checks wait | Automatic retries |
| Expo push | In-app notifications still appear | Automatic retries |
| `img` function, S3 or CloudFront | Posts load without photos; posting waits in the phone's queue | Automatic; incident if long |
| Supabase | Cached content read-only; posting queues on the phone | Incident runbook "Outage" |
| **A background job stalls** | Posts stay scheduled, pushes or deletions stop | `health` alerts; fix and drain |
| **The `edge` function is down or its secret doesn't match** | Map pins, guest browsing and share pages fail; signed-in feeds, posting and search still work | AWS status; rotate with both secrets accepted; the app falls back to the list view |
| **The SMS or AI cap is reached** (0010) | Codes pause (foreign numbers first) for sign-ups, logins on a new device and number changes; codes for account deletion use the reserved share, then the support route (EC-129); guests and members already signed in keep using NOW; or AI search switches off and keyword search stays | Alerts at 50% and 80%; a founder raises the cap |
| **An AWS bill runs away** (v5) | Nothing at first | CloudFront on a flat-rate plan; reserved concurrency on every function; AWS Budgets alerts at 50% and 80% (EC-121) |
| **A vendor's USD card payment fails** | The service may be restricted | One USD card for all vendors, both founders as billing contacts (founders, EC-69) |

- **Incidents:** the [incident runbook](../operations/incident-runbook.md). Switches for AI search, share-in, posting, comments, new sign-ups, and a read-only mode.

---

## 10. Cost

Planning figures from public price lists checked on 2026-10-14; not quotes. The AWS row (v5) is Junior's estimate from 2026-10-15 and has not been priced.

| Item | Beta (about 60 testers) | Lagos launch (about 10,000 monthly users, assumed) | 100,000 monthly users (assumed) |
|---|---|---|---|
| Supabase | $25 | $30–75 | $110–250 |
| AWS (CloudFront flat-rate Free or Pro plan with WAF; Lambda, S3, Parameter Store; backup account) | $0–15 | about $15–30 | about $50–250 |
| Anthropic | under $1 | $2–5 | $20–50 |
| Resend (recovery emails only) | $0 | $0 | $0–20 |
| SMS codes (not in the totals; ₦6.50–10 per +234 code, 2025 vendor pages, unverified for 2026; foreign codes cost more; capped) | under ₦5,000 | ₦30,000–60,000 (Junior's estimate: 3,000–6,000 codes) | ₦300,000–600,000 |
| Expo (builds) | $0 | $0–19 | $19–99 |
| Sentry | $0 (one owner, alerts to both founders) or $26 (Team) | $26 | $26–80 |
| Uptime monitor, domain | about $1 | about $1 | about $1 |
| **Monthly total (dollars, before SMS)** | **about $26–41, or $52–67 with Sentry Team** | **about $75–155** | **about $225–750** |
| Store fees | Apple $99 a year, Google $25 once | same | same |

No over-the-air updates in production removes the per-user EAS Update charge.

---

## 11. Scaling path: what changes, and when

| Part | Today | Trigger to change | Next step |
|---|---|---|---|
| Database compute | Micro (1 GB) | CPU above 60% for a day, or API p95 above 300 ms | Small, then Medium, then Large |
| Database disk | 8 GB included | 60% used | Archive analytics; buy more disk (no spend cap, 0010) |
| Following feed | Inbox written at publish | Accounts with over 10,000 followers | Those accounts' posts are read directly instead of fanned out (hybrid) |
| Pins | Per-tile function, cached 60 s at CloudFront | Over 20,000 pinned places in a city | Vector map tiles made by PostGIS |
| Search | Postgres full-text and trigram | Misses in the test set, or p95 above 300 ms | pgvector with Supabase's built-in `gte-small` embeddings; a search service only after that |
| Totals | Hourly, every active place | Refresh over 5 minutes | Incremental refresh of changed places, with member-change triggers and a nightly full rebuild |
| Analytics | Table in our database | Over 5 million events a month | PostHog (EU) or an export |
| Moderation | Founders by hand | Over 2 hours a day | Automated photo checks, more moderators |
| Photo checks | Reports, plus a known-image (CSAM) check: PhotoDNA or Arachnid Shield, applied for 2026-10-15 (EC-49) | Sign-ups open beyond invites | An automated nudity and violence check that holds flagged photos (EC-50) |
| App updates | Store releases | Fixes needed faster than store review | Self-hosted, code-signed update server |
| Region | London | Lawyer's advice, or a Supabase African region | Move the project |

**Why Postgres will last:** OpenAI runs ChatGPT for about 800 million users on one main Postgres server with about 50 read-only copies. Instagram served 14 million users with 3 engineers on Postgres.

---

## 12. Keeping it maintainable with two people

- **Repo layout:**
  ```
  app/            Expo app (screens; admin screens built for web only)
  supabase/       migrations/, functions/, tests/ (SQL tests incl. the access-control suite), seed.sql
  aws/img/        Photo function
  aws/edge/       Guest and shared reads, share pages
  aws/tiles/      Base-map tiles
  aws/infra/      AWS setup as code: buckets, CloudFront, WAF, roles
  web/            Static pages: invite, delete-account, legal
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
| FR-AUTH-01 to 20 | F-01, F-02, AD-21, section 4.10, `request-code`, `check-code`, sign-in attempt and internal-address data (D0012) | FR-AUTH-03 to 06 Later (0009); FR-AUTH-09 open (E4); FR-AUTH-11 dropped |
| FR-PROF-01 to 11 | F-02, `members`, `member_private` (interests) | |
| FR-SOC-01 to 11 | F-05, F-06; FR-SOC-03 follow requests and FR-SOC-11 follower lists in section 4.3 (pass 3) | FR-SOC-08 suggestions: rules for "followed by people you follow", "posting near you" (public posts only) and "places in common" to write at build time. FR-SOC-09 contacts (Could): deferred; hashed phone numbers can be reversed by trying every number |
| FR-MAP-01 to 12 | C-01 map, F-01, F-08, AD-11 (FR-MAP-03: pins need a public post with a photo, pass 3), AD-12 | |
| FR-PLC-01 to 21 | F-08, F-18, C-14, DB-52 summary rules | |
| FR-POST-01 to 23 | F-03, F-04, F-17, section 4.5, AD-13, place corrections and post moves | FR-POST-18 (Launch) |
| FR-AUD-01 to 08 | F-07, AD-14, section 7.1 | |
| FR-SAVE-01 to 03 | F-11 | |
| FR-FEED-01 to 05 | F-09, F-07 | |
| FR-SHR-01, FR-SHR-02 | F-12, F-13, C-06 | |
| FR-SRCH-01, FR-SRCH-02 | F-10, section 4.7 | |
| FR-NOT-01 to 04 | section 4.9, F-04 | |
| FR-MOD-01 to 10 | F-15, F-17, section 4.11, place-correction reports and wrong-place reports | |
| FR-SET-01 to 03 | F-16, settings functions | |
| FR-TEAM-01 to 04 | F-19, F-17, cohorts and invite groups, weekly report | |
| FR-VEN-01 to 06 | | Later; FR-VEN-06 needs a `venue_claims` table and a rating check |
| NFR-PERF-01 to 08 | Section 8 | |
| NFR-REL-01 to 09 | Sections 4.1, 4.10, 9 | |
| NFR-SEC-01 to 25 | Section 6, AD-02 to 05, AD-18, AD-21, AD-27 to 29; NFR-SEC-21, 22 and 25 in sections 4.2 and 4.10, implemented by `request-code` and `check-code` (D0012) | NFR-SEC-21's limits and NFR-SEC-22's tests remain unmet until BE-28 is built and passes in CI; VerifyNow data conditions must pass before testers |
| NFR-PRIV-01 to 12 | Section 7, F-17, `beta_end_cleanup` (NFR-PRIV-07) | |
| NFR-SAFE-01 to 03 | F-18, section 7 | |
| NFR-USE-01 to 03 | C-01 | Designed with the screens |
| NFR-COMP-01 to 04 | C-01, F-16, EC-28, EC-29 | |
| NFR-AI-01 to 06 | Section 4.7 | NFR-AI-04 reworded in the SRS (2026-10-15) |
| NFR-COST-01, NFR-COST-02 | Sections 4.12, 10 | |
| NFR-MAINT-01 to 03 | AD-22, section 12, AD-15 | |
| NFR-LEG-01 to 03 | C-14, F-13, public pages | |

---

## 15. Decisions this needs from the founders

**Isaac's decisions on this section (2026-10-15)**, after review pass 4. Tolu, who owns this design, to agree:
- **Accepted:** A.4 guest reads through the `edge` function and no over-the-air updates in production; A.6 (the new requirements, now NFR-PERF-07, NFR-PERF-08, NFR-AI-06, NFR-SEC-23, NFR-SEC-24, NFR-PRIV-10 to 12, NFR-REL-08 and NFR-REL-09); A.10 (all of Junior's proposals; Tolu sets the timer choices); all of B with the design's defaults, plus: the "been" count shown exactly in the beta (EC-06), no revoked-link list in the beta (EC-21), hourly totals in the beta and, before public launch, a daily refresh at places with under 10 contributors and a random day for the 14-day weight change (EC-99); all of C: Sentry free plan (Isaac signs in, Tolu gets alerts by email), CloudFront Free plan for the beta, one USD card with both founders as billing contacts, separate staff logins, the separate private backup repository, break-glass database access (EC-59).
- **CSAM check (A.9, EC-49):** apply now for Microsoft PhotoDNA and Project Arachnid's Shield; the invite-only beta runs on reports; the hash check is required before sign-ups open beyond invites.
- **Android testers:** Google Play **internal testing** (up to 100 testers added by email, no Google review), not a closed test through a Google Group (Isaac's E11 direction).
- **Not decided:** backups in a separate AWS account (A.4, AD-20, RV4-02). Isaac is discussing it with Tolu (open question E16); until then AD-20 stands as written.
- **Still open (D):** the domain and engaging the lawyer.

**A. Changes to decision 0008 and its requirements** (to write into a new decision record and the SRS when locked; **A.2, A.3 and A.9 done: folded into 0008 when Isaac accepted it on 2026-10-15**):
1. Photos in S3 with the `img` function and CloudFront (AD-04, AD-05; AWS in v5).
2. AI search as a filter picker (AD-08; Tolu agreed on 2026-10-15); NFR-AI-04 reworded to "The AI model returns filters from a fixed menu only; the server rejects anything else and shows only database facts"; Anthropic receives question text only.
3. Haiku 5.5 with thinking off; Jev not adopted for now (AD-09).
4. Guest reads through the `edge` function (AD-27); no over-the-air updates in production (AD-23); backups in a separate account (AD-20).
5. New vendors for the data map and legal item 24 (section 7.4).
6. Proposed new requirements, numbered when accepted: feed and AI search speed targets; the AI cache rule; search always runs as the member; public place outputs refresh hourly, eligible public posts count only after an hour live, and saves or "Been here" taps never affect public outputs (amended by P16); no times, sequence numbers or time-ordered IDs in any response; no score, rank or other number computed from posts the viewer cannot see, with public summaries requiring 3 eligible public posts and price summaries 3 distinct price-givers; a post that was live can never be published again, and a removed or deleted post never comes back (pass 3); staff functions require multi-factor sign-in; health alerts for stalled jobs and stale backups; two new threats (section 6.3).
7. **Decision 0009** (phone and SMS code sign-in, proposed by Tolu, **accepted by Isaac on 2026-10-15** with foreign numbers from a founder-set allowlist; amended by decision 0012 on 2026-10-17): sections 4.1, 4.2, 4.4, 4.10, F-02, 7.4, 9 and 10 now describe the VerifyNow beta route, its open pre-tester conditions, recovery by email or support check, and the new-device rule. The Send SMS hook remains the route after registration.
8. **Decision 0010** (proposed by Tolu on 2026-10-15, after this design was written, and **accepted by Isaac on 2026-10-15**; it also records Tolu's acceptance of this design apart from the spend cap; **that acceptance covers v4 only**, so v6's proposals need Tolu's agreement too; the AWS direction was agreed on 2026-10-15, 0008): the member picks a post timer (about 1 hour by default, or 2 hours, 3 hours, tonight, tomorrow morning, plus up to about 30 random minutes; on 2026-10-22 a dial from 5 minutes to 24 hours replaced the 2- and 3-hour choices, see F-03 step 6), which replaces EC-18's 60–105 minutes in F-03 step 6, section 7.2 and AD-12; and hard spend caps apply only to SMS codes and AI search, so "Spend cap on in the beta (fail closed)" in C is replaced. Supabase and AWS are tracked but never stopped, so the `edge` function's global brake (section 4.6) becomes the main guard against a scraper running up the bill; the "quota used up with the spend cap on" row in section 9 applies only to SMS and AI. **Brought into v6:** F-03 step 6, section 7.2 and AD-12 use the member's timer; the spend-cap lines in sections 4.2 and 9 follow 0010.
9. **AWS for all hosting** (Isaac's call, 2026-10-15; v5, AD-30; **Tolu agreed on 2026-10-15; folded into 0008 on 2026-10-15**; review pass 4 done on the v5 design, 0008 condition 12): photos, the base map (Protomaps, replacing OpenFreeMap), guest reads, public pages and backups move from Cloudflare to AWS. **Kept on Cloudflare** (Isaac, 2026-10-15): Access for the admin console (FR-MOD-09) and Turnstile (a free bot check), free tools that host no member data. **Lost with Cloudflare:** its free CSAM scanning tool (EC-49). **Decided by both founders on 2026-10-15** (top of this section): the invite-only beta runs with reports only (no automated CSAM check); a hash-matching service (PhotoDNA or Arachnid Shield, both free after vetting) checks every upload before sign-ups open beyond invites, and the applications go in now. R-32 and EC-50 follow. **For the spike:** tile caching on Android and iOS through the `tiles` function (EC-123), what the CloudFront flat-rate plan covers (EC-124), carriers reaching the Lagos edge (EC-68), and how complete OpenStreetMap is in Lagos.
10. **Junior's proposals in v6** (beyond 0009 and 0010; founders accept or change): in the beta, SMS codes only to numbers on the tester list, with one clear message for everyone (EC-125; **accepted by Isaac and Tolu on 2026-10-15**); the beta's VerifyNow route is now in decision 0012; the proposed `sms-gate` app-attestation/send-ticket route (EC-127) and verify-rate cut-off (EC-130) are not beta dependencies and must be reviewed if needed for the post-registration Send SMS hook; before public launch, a sign-in to an account unused for 90 days needs the recovery email or a support check (E14, EC-126); codes for account deletion and number changes never stopped by the SMS cap, with a support route as the fallback (EC-129); audience widenings wait for the default timer (F-07); "tonight" = 22:00 Lagos time, offered before 21:00, and "tomorrow morning" = 08:00 (Tolu sets the timer choices, 0010); the API refuses sessions that haven't registered a device (FR-AUTH-18).

**B. Product rules the design had to assume** (the design's default in brackets):
- EC-01 lists are snapshots (yes, taken at publish).
- EC-02 private reactions on list posts (yes).
- EC-04 re-friending doesn't restore old access (yes).
- EC-05 the earlier assumption that taps and saves affect public totals is superseded by P16 (accepted by Isaac 2026-10-17): neither affects public outputs.
- EC-06 the earlier "been" count is not public; P16 (accepted by Isaac 2026-10-17) resolves the concern by excluding taps from public outputs.
- EC-08 a repeat post within 30 days shows the locked earlier verdict (yes).
- EC-09 deleting a post removes its rating from totals (yes).
- EC-78 (Tolu; decided 2026-10-14): FR-POST-13 uses flag mode during the private beta and hold mode before public launch.
- EC-14 "posted near you" by home area (yes).
- EC-18 ~~posts appear 60–105 minutes after posting~~ replaced by 0010: the member's timer, by default 60–105 minutes; ordered by day then at random (yes).
- EC-21 photo links valid 30–60 minutes, and whether to build a revoked list (no list in the beta).
- EC-45 unblocking doesn't restore hidden comments (yes).
- EC-46 pending requests approved automatically on going public (yes).
- EC-50 automated photo checks before open sign-ups (yes).
- EC-62 refused age remembered for 30 days (yes).
- EC-64 account recovery only with proof: the verified recovery email or a founder-run, logged support check (FR-AUTH-19); otherwise a new account (yes); a 30-day cooling-off route for long-inactive accounts (no).
- EC-67 widening a live post goes through the delay again, while the current audience keeps it (yes).
- EC-92 deleting a list ends access to posts shared with it (yes).
- RV1-09 blocks apply when signed in (yes).
- RV1-26 temporary hide after 2 safety reports from established accounts (yes; with the `hidden` state from pass 3, "keep" restores the post exactly as it was).
- EC-98 the audience-change rule in F-07: losses at once, gains after the delay, list to list included (yes).
- EC-99 totals at quiet places: refresh verdict and price daily under 10 contributors, round counts above 10, a random day for the 14-day weight change (the beta default is hourly with the 1-hour rule only; Junior recommends the daily refresh for quiet places before public launch).
- EC-100 the phone keeps only public content in its stored cache; friends' posts are held in memory (yes).

**C. Money and accounts:**
- Sentry: free plan (one user: one founder signs in, the other gets alerts by email only; never a shared login), or Team at $26 (free in the beta).
- A separate private GitHub repository for the backup workflow (free; GitHub Free includes 2,000 Actions minutes a month for private repositories, and the weekly dump needs a few minutes).
- ~~Spend cap on in the beta (fail closed), reviewed before launch.~~ **Replaced by decision 0010 (accepted by Isaac 2026-10-15):** hard caps on SMS codes and AI search only; everything else tracked with alerts at 50% and 80% (A.8).
- One USD card for all vendors (EC-69).
- AWS accounts for production, staging and backups (free to open); CloudFront flat-rate plan, Free ($0) or Pro ($15 a month) (A.9).
- A separate backup AWS account, held by Isaac, with sealed emergency access for Tolu (free). **Backups pulled from the backup side** (AD-20, EC-89, pass 3): the photo copy runs hourly, so up to an hour of new photos can be lost along with production; the dump is weekly, so up to a week of database changes (Supabase's daily backups cover the rest unless the project itself is deleted).
- **Founders' direct database access** (EC-59, pass 3): break-glass only, switched on per incident (the design's default), or a standing read-only role with every read of personal tables logged.
- Separate staff logins for both founders.

**D. Practical blockers:**
- **A domain** for share links, invites, email and app links, before the first test build (EC-22).
- **Lawyer:** quarantine retention and the reporting route for illegal images (EC-48); hosting and transfers (legal items 12, 24).
- ~~Accept 0008~~ (accepted by Isaac on 2026-10-15, with A.2, A.3 and A.9 folded in), then this design.

**E. Documents to update in the same change that locks this design** (pass 2, RV2-24):
- SRS: FR-POST-07 and FR-POST-19 already describe the member's timer (0010). NFR-AI-04 reworded. The new requirements in A.6. FR-PLC-10 to say anonymous totals are the exception (EC-07).
- The "1 hour" wording should match the member's timer (0010): following-and-friends §8, the user walkthrough, the beta plan, threat T-09, risk R-15 and decision 0002's note (check in the consistency review).
- **Tester pack (participant notice)** (pass 3): it says Anthropic answers AI search "using public posts". Under this design Anthropic receives the question only, and Cloudflare (Turnstile), the AWS backup account, Expo push, Sentry, GitHub and TikTok also receive data (section 7.4). Testers consent to this text (legal item 1), so it must match before the first invite.
- Analytics plan §2 (pass 3): beta event rows deleted on the data-deletion date, aggregates kept; dates only on kept events (AD-15).
- Data model (pass 3): post states (`hidden`), `post_audience_pending`, `age_refusals`, `price_givers`, the wider `revocation_log`, deleted posts erased after 30 days.
- Privacy notice (when drafted): backups keep deleted data for up to 35 days.
- Following and friends §9: the block test reworded to "when signed in" (RV1-09); deleting a list ends access (EC-92).
- ~~Beta plan: Android testers join a closed test through a Google Group, not internal testing.~~ Replaced (Isaac, 2026-10-15): Google Play internal testing.
- Data map: AWS (photos, map, guest traffic, backup account), Cloudflare (Access and Turnstile), Expo push, Message Central/VerifyNow, TikTok, Sentry, GitHub; testers' collected Play emails, `time_zone`, `interests`, `home_area_id`, `feed_items`, `revocation_log`; Supabase and AWS logs.
- Incident runbook: the restore-and-replay step (revoke all sessions first, pass 3); the `edge` function outage row; break-glass database access (EC-59).
- Test strategy: positive twins, release-path tests, the property test.
- Threat model: vendor console takeover and malicious app update, including store builds (section 6.3).
- Moderation playbook: approving held edits (the approval names the text read); clearing holds through the publish step; hide and keep for live posts, which never re-publish (pass 3).
- Test strategy (pass 3): the two-connection race tests for F-05's locks; the scenario and property tests for audience changes, hide and keep, and thresholds on search and pins.

---

## 16. Edge-case register

Status: **Resolved** (the design handles it; tested where marked ✓), **Founders** (needs a founder's decision; default in section 15), **Spike** (to test in the week-1 spike or build), **Doc** (another document must change), **Lawyer**.

| ID | Area | Edge case | How the design handles it | Status |
|---|---|---|---|---|
| EC-01 | Lists | Adding a friend to a list later: do they see old posts? | Snapshot at publish; removals still revoke at once | Founders |
| EC-02 | Lists | Likes and comments on a list post reveal who else is on the list | Visible only to the author and the writer | Founders |
| EC-03 | Lists | A list's name leaking | Owner-only everywhere ✓ | Resolved |
| EC-04 | Friends | Re-friending restores old picked posts | Snapshot rows deleted when friendship ends ✓ | Founders |
| EC-05 | Totals | "Been here" or a save changes a public result | Neither affects public summaries, ranking or search (P16, accepted by Isaac 2026-10-17) | Resolved |
| EC-06 | Totals | Comparing public summaries with visible posts reveals hidden visits | Public summaries use public posts only and require 3 eligible public posts; friends' views use only posts that viewer can see (P16, accepted by Isaac 2026-10-17) | Resolved |
| EC-07 | Docs | FR-PLC-10 vs FR-PLC-04 on counts | Public summaries use only eligible public posts; FR-PLC-10 and FR-PLC-04 now agree (P16, accepted by Isaac 2026-10-17) | Resolved |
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
| EC-25 | Email | Code floods exhaust Resend's 100 a day; codes guessed | Turnstile, tester-list hook, 8-digit codes valid 10 minutes, per-address limits, Resend Pro before public sign-ups (Later: email sign-in moved to Later by 0009; the same rules apply to SMS, EC-125) | Resolved |
| EC-26 | Email | Supabase's default email limit is very low | Raise it after connecting the hook | Resolved |
| EC-27 | Sign-in | Secure storage holds 2 KB | Encrypted session, key in secure storage | Resolved |
| EC-28 | Stores | Apple token revocation at deletion | Re-authorise with Apple, then revoke (Later: no Apple sign-in in the beta, 0009) | Resolved |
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
| EC-49 | Safety | Known illegal images (CSAM) must be caught; Cloudflare's free scanning tool goes with the move to AWS (v5) | Check every upload in the `img` function before its post can go live, against a hash-matching service, before sign-ups open beyond invites; reports cover the beta. **Both founders, 2026-10-15:** apply now for PhotoDNA and Arachnid Shield; reports in the invite-only beta; the hash check before sign-ups open beyond invites. Candidates (researched 2026-10-15): Microsoft PhotoDNA Cloud Service and Project Arachnid's Shield (free after vetting), Google's Content Safety API (free after approval; a classifier that ranks unknown images for review), Thorn Safer (custom price). A match is never shown or forwarded; the lawyer sets preservation and reporting (EC-48) | Founders, lawyer |
| EC-50 | Safety | R-32 said every photo is checked before it shows | Both founders, 2026-10-15: reports in the invite-only beta; the known-image hash check (EC-49) and automated checks before sign-ups open beyond invites; R-32 updated | Resolved (decision) |
| EC-51 | Data | Legal hold vs deletion | `legal_hold` stops the purge | Resolved |
| EC-52 | Attack surface | GraphQL and Realtime on by default | Switched off | Resolved |
| EC-53 | Maps | Base-map labels; attribution | Hidden; attribution kept | Resolved |
| EC-54 | Time | "Tonight" vs "This weekend" | Phone's local day | Resolved |
| EC-55 | Posting | Audience edited during the wait | Snapshot at publish, so edits apply | Resolved |
| EC-56 | Push | One phone, several accounts | Token deleted at sign-out, re-assigned on registration | Resolved |
| EC-57 | Comments | Comments switched off after some exist | Hidden, shown again if switched back on | Resolved |
| EC-58 | Moderation | Disguised risky words or false hits | Normalised text, word boundaries, a person decides | Resolved |
| EC-59 | Insider | Founders' direct SQL not logged | Break-glass access by default; `pgaudit` on writes and on reads of personal tables, exported daily; incident log (pass 3: reads were not logged) | Founders |
| EC-60 | Moderation | An edit adds risky words to a live post; an approved edit must then be releasable | Old text stays live and the edit is held ✓; a staff approval releases it and is logged ✓ | Resolved |
| EC-61 | Privacy | Shared phones: cached data, queued posts and photos cross between members | Per-member stores, wipe on member change, acting-member check | Resolved |
| EC-62 | Safety | An under-18 retries the age gate | Refusal remembered 30 days as a keyed hash of the sign-in identity (pass 3: on the login it was wiped after 7 days) | Founders |
| EC-63 | Data | A restore brings back deleted data and removed access | Every access-removing event in `revocation_log` (widened in pass 3), pulled off-site hourly, replayed in time order before reopening; all sessions revoked first | Resolved |
| EC-64 | Accounts | A lost or changed number; a thief claiming to be the owner | Verified recovery email or a founder-run, logged support check (FR-AUTH-19); no handover without proof; silence is never proof | Founders |
| EC-65 | Photos | Removing a cached photo at once | CloudFront invalidation by path; the 10-minute cache bounds it | Spike (test when built) |
| EC-66 | Privacy | Locations or IPs in logs | POST only; guests via the `edge` function; CloudFront logs off; no body logging | Resolved |
| EC-67 | Posting | Widening a live post skips the delay and notifications | Goes through the delay again, through `change_audience` and its own job ✓ (pass 3: v3 had no code path for it) | Founders |
| EC-68 | Speed | Carriers may route Lagos users to Europe | Check the CloudFront edge (`x-amz-cf-pop` header) per carrier | Spike |
| EC-69 | Operations | A failed USD card payment restricts a service | One USD card, both founders as billing contacts | Founders |
| EC-70 | Security | A phished Expo login pushes a malicious update | No over-the-air updates in production; store submission keys kept out of EAS (pass 3, EC-111) | Founders |
| EC-71 | Security | A stolen staff session on a phone | Staff functions need multi-factor and a recent sign-in from a separate staff login | Founders |
| EC-72 | Security | Guests scrape the API and switch it off by exhausting quotas | `edge` function with AWS WAF rate limits; guest functions need its secret | Resolved |
| EC-73 | Data | Two simultaneous follow-backs miss each other; bulk deletes exhaust locks | Friendship computed when read; pair locks only in single API calls ✓ | Resolved |
| EC-74 | Data | A stale copy shows content after the rule changes | Public-ness and friendship computed when read; inbox and totals list candidates only ✓ | Resolved |
| EC-75 | Ranking | Fake accounts buy visibility with saves, likes and "Been here" | One weighting function for every signal; bursts checked on all of them | Founders (E12) |
| EC-76 | Posting | A post goes live outside the publish job (a moderator clears a hold) without its date, rank, snapshot, inbox rows or notifications | One publish function for the job and for moderators; a trigger refuses any other way of making a post live ✓ (pass 2: the first fix only filled in the date, so the check could never fail) | Resolved |
| EC-77 | Speed | The single visibility rule is costly per row, so queries that check every row get slow (map tiles were 20 times slower with a function-based place rule) | Simple rules written inline; queries walk an index newest-first and stop early; rule cost tested at launch scale ✓ | Resolved |
| EC-78 | Docs | T17 put FR-POST-17 in flag mode for the beta, but FR-POST-13 still holds young-account bursts, which is exactly what recruited friend groups look like | FR-POST-13 also uses flag mode during the beta and hold mode before public launch, with the same global setting | Resolved |
| EC-79 | Security | Anyone posts to the `send-email` hook and makes it send NOW-branded phishing | Signed-webhook check; links only from our own site address | Resolved |
| EC-80 | Privacy | The tester-list check answers differently for testers, revealing who uses NOW | Same answer for every number; non-testers get no code and the same "invite-only beta" message as anyone whose code is late (with EC-125: accepted by both founders 2026-10-15) | Founders |
| EC-81 | Data | Posts vanish when their place closes or is merged | Closed places stay visible without a pin ✓; merges move posts and keep old links working | Resolved |
| EC-82 | Privacy | `follow` answers "not allowed" when blocked, revealing the block | Block, unknown and inactive all answer "not found" ✓ | Resolved |
| EC-83 | Security | Helpers that take any member ID answer questions about other people if ever reachable | API roles run only wrappers that decide for themselves ✓ | Resolved |
| EC-84 | Privacy | The `edge` function or CloudFront serves one member's answer to others from its cache | Strips identity, caches only guest functions, never caches token-bearing requests | Spike (test when built) |
| EC-85 | Data | Switching triggers off for a bulk job switches them off for every member | Bulk mode honoured only in the bulk session ✓ | Resolved |
| EC-86 | Analytics | Events stored with member IDs are not pseudonymous | `analytics_id` is a keyed hash; on the beta data-deletion date the beta's events are deleted and only aggregates kept (pass 3, EC-110) | Resolved |
| EC-87 | Privacy | Cursors readable or alterable | Encrypted with integrity check; a one-character change is refused ✓ | Resolved |
| EC-88 | Privacy | A pin stays up to an hour after its only public poster goes private | Pins re-check for a public post when read ✓ | Resolved |
| EC-89 | Data | Backup photos either can't rebuild the bucket or keep deleted members' photos forever | Mirror with deletions applied once locks end; pulled by the backup account (pass 3, EC-107) | Founders |
| EC-90 | Posting | Widening a live post hides it from its current audience during the delay | Current viewers in both audiences keep it; `apply_due_audience_changes` adds the rest ✓ (pass 3) | Resolved |
| EC-91 | Security | The deletion page shares a site with pages showing member text | Own subdomain, strict content policy, sign-out right after | Resolved |
| EC-92 | Lists | What happens to posts shared with a list when the list is deleted | Everyone on it loses access (fail closed) ✓ | Founders |
| EC-93 | Availability | One post that can't publish stops every post from publishing | Each post published on its own; a failure holds only that post, with the reason ✓ | Resolved |
| EC-94 | Privacy | A block leaves list and snapshot rows, so unblock and re-friend restores old access | Any ended follow cleans up unconditionally ✓ | Resolved |
| EC-95 | Security | The staff "recent sign-in" check reads the token's issue time, which renews hourly | Uses the time of the session's last TOTP step, read from `auth.mfa_amr_claims` (the table the token's `amr` claim is built from), with the session's authenticator pinned to the staff role (DB-07, 2026-10-23) | Resolved |
| EC-96 | Security | Over-the-air updates switched on in production by mistake | Production build profile has them off; CI refuses otherwise | Resolved |
| EC-97 | Operations | A job stops running without logging a failure | `health` checks each job's last success | Resolved |
| EC-98 | Posting | Changing a live post's audience: list to list, narrowing to a list, picks (RV3-13) | One rule: losses at once, gains after the delay (F-07 table) ✓ | Founders |
| EC-99 | Totals | Hourly totals at a quiet place let an owner time a hidden "No"; a "Post now" post moved a count within minutes; the 14-day weight change links an account's ratings (RV3-06) | Posts count only once an hour old ✓; options for quiet places in section 15 | Founders |
| EC-100 | Privacy | A lost phone that stays offline keeps friends-only posts in its cache | Stored cache keeps public content only; wiped whenever the server ends the session | Founders |
| EC-101 | Privacy | A post deleted or removed while held comes back live through "clear" (RV3-01) | Only posts never live and waiting or held can be published or held ✓ | Resolved |
| EC-102 | Privacy | Hide-then-keep re-publishes a live post to people added to a list since, moves its date and duplicates inbox rows (RV3-02) | Separate `hidden` state; keep restores the post as it was ✓ | Resolved |
| EC-103 | Privacy | Search scores and pin prices reveal hidden posts below the threshold (RV3-03) | Thresholds on every shared value; no score returned; guest search re-checks public-ness ✓ | Resolved |
| EC-104 | Data | A list or audience row written at the same moment as an unfollow survives, and re-friending restores access (RV3-04) | Follow rows locked before the friendship check | Spike (two-connection test in the build) |
| EC-105 | Moderation | An approval releases text the moderator never read (RV3-05) | The approval names the text's hash; a newer clean edit replaces the waiting one ✓ | Resolved |
| EC-106 | Privacy | The hook's timing and "add a backup email" show whether an address uses NOW (RV3-07) | Hook answers at once for every address; backup email through our own function | Resolved |
| EC-107 | Security | A stolen production login deletes backup copies once their lock ends (RV3-08) | The backup side pulls; production holds no backup key | Founders |
| EC-108 | Data | A restore brings back revoked sessions, unlinked sign-ins, removed staff and rejected places (RV3-09) | Wider revocation log; every session revoked after a restore | Resolved |
| EC-109 | Insider | Founders' direct reads are not logged (RV3-10) | `pgaudit` reads on personal tables, daily export; break-glass by default | Founders |
| EC-110 | Analytics | Event times join back to members after the key is deleted (RV3-11) | Beta events deleted, aggregates kept; dates only on kept events | Resolved |
| EC-111 | Security | A phished Expo login builds attacker code and submits it to the stores (RV3-12) | Submission keys outside EAS, used only from the protected environment; managed publishing | Resolved |
| EC-112 | Security | The RLS wrapper answers for made-up values, revealing a block; a function with a non-empty search path (RV3-14) | Values checked against the row ✓; empty search path everywhere, checked in CI ✓ | Resolved |
| EC-113 | Security | Retired keys still verify; a key rotation breaks open cursors; a reused upload ticket overwrites a photo (RV3-15) | Active keys only ✓; any active key reads a cursor ✓; write-once objects | Resolved |
| EC-114 | Moderation | Punctuation, line breaks or look-alike letters hide a risky word (RV3-16) | Normalised text, whole-word matching ✓ | Resolved |
| EC-115 | Posting | A post whose author is banned during the wait still publishes (RV3-17) | Held instead ✓ | Resolved |
| EC-116 | Safety | The under-18 refusal is wiped by the 7-day clean-up (RV3-18) | Keyed hash kept 30 days in `age_refusals` | Resolved |
| EC-117 | Privacy | A blocked member's follow request survives and is approved when the account goes public (RV3-19) | Block deletes requests both ways; automatic approval skips blocked members ✓ | Resolved |
| EC-118 | Availability | Scrapers rotating addresses run up the Supabase bill, which has no hard cap under 0010 (RV3-20) | Reserved concurrency on the `edge` function and AWS WAF rate limits; tile and size checks in the function and the database ✓ (database part) | Spike (AWS parts, v5) |
| EC-119 | AI | Text removed by normalisation carries instructions into a shared cache entry (RV3-21) | The model gets the normalised text; only `ai-search` writes the cache | Resolved |
| EC-120 | Privacy | Deleted posts and exact times kept forever (RV3-22) | Deleted posts erased after 30 days; times cut to dates after the abuse-signal retention | Resolved |
| EC-121 | Cost | AWS has no hard spend cap; a scraper or a bug runs up Lambda, S3 or WAF charges (v5) | CloudFront on a flat-rate plan (no overage); reserved concurrency on every function; AWS Budgets alerts at 50% and 80% | Spike |
| EC-122 | Security | A public S3 bucket or an over-broad role leaks photos or backups, the classic AWS breach (v5) | Block Public Access on every account; buckets reachable only through CloudFront Origin Access Control or named roles; one role per function; IAM Access Analyzer; AWS setup as code, reviewed in pull requests | Test when built |
| EC-123 | Speed | Phones reading the Protomaps file directly may not cache tiles on Android (v5) | Phones get ordinary `z/x/y` tiles from the `tiles` function, cached by CloudFront and the phone | Spike |
| EC-124 | Cost | A CloudFront flat-rate plan covers one distribution and one root domain; NOW needs several hostnames (photos, tiles, share pages, account) (v5) | Check whether one distribution can serve them all; any extra distribution runs pay-as-you-go with budget alerts. Pass 4 (RV4-07): plan allowances are not hard limits; AWS notifies at 50%, 80% and 100%, and traffic blocked by WAF doesn't count. Junior's beta estimate is about 200,000 requests a month (tiles, photos, pins), inside the Free plan's reported 1 million (third-party figure, unverified) | Spike |
| EC-125 | Cost | SMS pumping: bots request codes to expensive numbers (T-12, 0009) | Allowlist of countries; Turnstile; per-number and per-country limits; a monthly cap with a smaller foreign cap; in the beta, codes only to testers' numbers (accepted by both founders 2026-10-15) | Founders |
| EC-126 | Accounts | A recycled number's new holder signs in to the old owner's account with the code (E14) | Accounts unused 90 days or more need the recovery email or a support check (proposed); new-device notice | Tolu (E14) |
| EC-127 | Security | The future Send SMS hook may not see the device or network, so per-device limits can't sit there (0009) | Superseded for the beta by decision 0012: `request-code` applies device, network and IP limits directly. Review the attestation and send-ticket proposal only if needed after migration to the hook; the beta does not depend on `sms-gate`. | Revisit after registration if needed |
| EC-130 | Cost | Real phones in a device farm pass attestation, so device limits slow SMS pumping but don't stop it (v6.1) | Verify-rate cut-off per country and number range, with an alert; the monthly caps as the backstop (proposed) | Spike (thresholds tuned on beta data) |
| EC-132 | Cost | Allowing "+1" by prefix lets in Caribbean countries that share it (Jamaica +1-876, Dominican Republic +1-809 and others), common SMS pumping targets (E15) | The allowlist holds country codes; the server checks the parsed number's country with libphonenumber; a test sends a +1-876 number and expects a refusal (NFR-SEC-22) | Resolved (by design; test when built) |
| EC-131 | Reliability | `@expo/app-integrity` is in alpha, with breaking changes expected; an Expo upgrade could break sign-in (v6.1) | Pinned version, one wrapper module, a sign-in test on every Expo upgrade; Google's and Apple's own libraries as the fallback | Spike |
| EC-128 | Photos | CloudFront Origin Access Control to a Lambda function URL needs the body's SHA-256 hash on every upload (v5 review) | The app sends the hash; fallback: a size-limited presigned POST issued by the `img` function after the ticket check, never by Postgres (pass 4, RV4-01) | Spike |
| EC-129 | Accounts | A reached SMS cap stops the fresh code that account deletion needs (v6 review) | A reserved share of the cap for deletion and number-change codes; a founder-run, logged support deletion as the fallback (proposed, A.10) | Founders |

---

## 17. Prototype evidence

A working prototype of the core database runs the design on PGlite (PostgreSQL 18 with PostGIS compiled to WebAssembly), with Supabase's roles emulated: [prototypes/architecture-check](../../prototypes/architecture-check/README.md). It is throwaway evidence, not production code. Results on 2026-10-14 (schema v3) and 2026-10-15 (schema v4, after review pass 3). **What was not run on v4** (stopped at Isaac's request to save cost): the full-size property test and the speed test. The document-only changes of pass 3 have no prototype test.

| Test | What it checked | Result |
|---|---|---|
| Visibility property test, v3 (full size, 2026-10-14) | 800 members, 30,000 random events (follows, unfollows, blocks and unblocks, list edits and deletions, picks, re-friending, privacy switches, bans, holds and clears, member-added places, closed places), 12,209 posts; every post checked for 120 viewers and a guest against an independent model of the rules | 1,477,289 viewer–post pairs, **0 disagreements**; place rule 175,450 checks and photo signer 317,434 checks, 0 disagreements |
| Visibility property test, v4 (small run only) | Adds staff hide and keep (never re-published), clearing or publishing removed and deleted posts, audience changes now or after the delay, and authors banned during the wait. The model was rewritten from the documents where it had copied the v3 bug (RV3-02). 200 members, 6,000 events | 99,056 viewer–post pairs, **0 disagreements**; place rule and signer also 0 |
| Scenario tests | Following-and-friends §9 through the API functions, plus every fix from passes 1–3 (pending places, previews, signer, cursors, inbox, risky edits, blocks, publishing, hide and keep, thresholds, the 1-hour rule, edit approval, the risky-word check, banned authors, audience changes, follow requests, profiles and follower lists, the RLS wrapper, search paths, key retirement and rotation) | **141 of 141 pass** on v4 (79 on v3; section 17 said 57 until pass 3) |
| Pass-3 reproduction (`repro/rv3-highs.mjs`) | The three High findings, run on the v3 schema and on v4 | **Reproduced on v3, fixed on v4** |
| Signing tests | Photo links, upload tickets, receipts: valid, tampered, expired, re-targeted, unknown key, key rotation | **21 of 21 pass** (v3) |
| AI output check | Invented areas, SQL text, wrong types, nested objects, look-alike characters, non-JSON | **14 of 14 pass** (v3) |
| Speed, launch scale | 5,000 members, about 266,000 follows, 60,000 posts, about 16,000 places | Below; measured on v2 and v3, not on v4 |

**Bugs the prototype found in the design (now fixed above):**
1. Relationship tables with no read rule made caller-rights functions silently return nothing ("people you follow went" was empty). Negative tests all passed; only a positive test caught it (P12).
2. A lock taken per row inside the follow trigger ran out of lock memory in a bulk operation ("out of shared memory"), which is what an account deletion with thousands of follows would do. Fixed by computing friendship when read (AD-26).
3. A public post at a pending place was visible to guests on the first schema (reproduced, then fixed; RV1-01).
4. PostGIS and trigram operators need their extension schema on the function's search path.
5. A post made live outside the publish job had no date or rank, which broke the inbox (EC-76). Fixed with a database check and one publish path.
6. Moving the place rule into a function made map tiles about 20 times slower and the preview card about 100 times slower at a busy place. Fixed by writing simple rules inline and by queries that stop at the first visible post (EC-77).
7. (Pass 3) The totals table had a "readable by everyone" rule, so a guest calling it directly would have seen exact counts and scores below the threshold. The API schema never exposes it, but the rule was wrong; v4 lets no API role read it.
8. (Pass 3) The property test's model re-published a post on "keep", copying the RV3-02 bug, so the test could never catch it. The model is now written from F-07 and F-15, not from the SQL.

**Speed** (WebAssembly Postgres, single thread; native Postgres on Supabase is typically several times faster). Measured on v2 and v3; **not re-measured on v4**. The reviewer's v3 re-run shared the CPU with another test, so its figures are inflated about 1.5–2 times. It found two things the table had missed: publishing is far slower than the old figure, and a member's preview at the busiest place is slow:

| Query | Median |
|---|---|
| Following feed, member following 762 people: direct query, page 1 / page 2 | 1,626 ms / 3,526 ms |
| Following feed, same member: inbox, page 1 / page 2 | **22 ms / 29 ms** |
| Following feed, typical member: inbox | 18 ms |
| Public pins for one map tile (Lekki, zoom 13 / most of Lagos, zoom 11) | 70 ms / 111 ms |
| Place page, busiest place (about 2,400 posts) | 17 ms |
| Search with area, category and keyword / keyword with a typo | 25 ms / 242 ms |
| Publishing 500 due posts with inbox fan-out (about 37,000 inbox rows), v3 | **19.2 s** (shared CPU). The earlier "4 ms" was v2's single set-based update, before each post was published on its own (pass 2). Fine at the beta's few posts a minute; past about 100 posts a minute, publish in batches and fall back to one-by-one only when a batch fails |
| Place preview at the busiest place, as a member, v3 | 576 ms (shared CPU; guests 9 ms). To profile in the build; v4's RLS wrapper adds a primary-key lookup per row checked |
| Totals refresh, all places | 2.5 s (hourly) |
| Unbounded "all posts I can see" (what the API must never do) | 8.9 s |

---

## Appendix A. Glossary
- **API:** the set of named functions the app may call.
- **CDN / edge cache:** copies kept on servers near the member.
- **CloudFront:** Amazon's CDN. A **CloudFront Function** is a tiny program it runs on each request, before its cache.
- **Edge Function:** a small TypeScript program Supabase runs for us.
- **Fan-out / inbox:** when a post publishes, a row is written into each follower's inbox, so reading the feed is one quick look-up.
- **HMAC:** a keyed hash; proof that we created a link or ticket.
- **Monorepo:** one repository holding all parts of the system.
- **Permission engine / RLS (Row Level Security):** rules inside Postgres that filter every row by who is asking.
- **Public projection:** what is safe for anyone: public posts by public, active accounts at live or closed places, and summaries only after 3 eligible public posts. A public price summary also needs 3 distinct price-givers; saves and "Been here" taps never affect public outputs (P16).
- **Revocation log:** an append-only list of every event that took access away, used to repeat them after restoring a backup.
- **Schema:** a named section of the database.
- **Security definer / invoker:** whether a database function runs with its owner's rights or the caller's.
- **Snapshot (audience):** who may see a list or picked post, fixed when it is published.
- **Lambda function:** a small program AWS runs for us when it is called.
- **Protomaps / PMTiles:** a whole map stored as one file; Protomaps makes the free OpenStreetMap-based base map we host.
- **S3:** Amazon's file storage.

## Appendix B. Sources (checked 2026-10-14)
- Supabase: pricing https://supabase.com/pricing; Smart CDN https://supabase.com/docs/guides/storage/cdn/smart-cdn; image transformations https://supabase.com/docs/guides/storage/serving/image-transformations; backups https://supabase.com/docs/guides/platform/backups; Edge Function limits and regions https://supabase.com/docs/guides/functions/limits, https://supabase.com/docs/guides/functions/regional-invocation; RLS https://supabase.com/docs/guides/database/postgres/row-level-security; Auth hooks https://supabase.com/docs/guides/auth/auth-hooks; send-email hook https://supabase.com/docs/guides/auth/auth-hooks/send-email-hook; token claims https://supabase.com/docs/guides/auth/jwt-fields; sessions https://supabase.com/docs/guides/auth/sessions; captcha https://supabase.com/docs/guides/auth/auth-captcha; email codes https://supabase.com/docs/guides/auth/auth-email-passwordless; OTP length (6–10) https://supabase.com/docs/guides/local-development/cli/config; Cron https://supabase.com/docs/guides/cron/quickstart; embeddings https://supabase.com/docs/guides/ai/quickstarts/generate-text-embeddings; spend cap https://supabase.com/docs/guides/platform/cost-control; API log fields https://supabase.com/docs/guides/observability/log-field-reference.
- AWS (checked 2026-10-15): CloudFront flat-rate plans https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/flat-rate-pricing-plan.html; CloudFront price classes https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/PriceClass.html. Protomaps downloads https://docs.protomaps.com/basemaps/downloads.
- Cloudflare (v4, before the move to AWS): R2 pricing https://developers.cloudflare.com/r2/pricing; R2 data location https://developers.cloudflare.com/r2/reference/data-location/; R2 bucket locks https://developers.cloudflare.com/r2/buckets/bucket-locks/; Images pricing and binding https://developers.cloudflare.com/images/pricing, https://developers.cloudflare.com/images/optimization/binding/; Images metadata option https://developers.cloudflare.com/images/worker; Workers limits https://developers.cloudflare.com/workers/platform/limits; cache purge https://developers.cloudflare.com/workers/cache/purge/; CSAM scanning https://developers.cloudflare.com/cache/reference/csam-scanning/.
- Expo: plans https://docs.expo.dev/billing/plans/; update code signing https://docs.expo.dev/eas-update/code-signing/; push https://docs.expo.dev/push-notifications/sending-notifications/, https://docs.expo.dev/push-notifications/faq/; SDK 55 https://expo.dev/blog/upgrading-to-sdk-55; App Integrity (checked 2026-10-15) https://docs.expo.dev/versions/latest/sdk/app-integrity/, https://expo.dev/blog/expo-app-integrity.
- Supabase Send SMS hook payload (checked 2026-10-15): https://supabase.com/docs/guides/auth/auth-hooks/send-sms-hook. Play Integrity overview: https://developer.android.com/google/play/integrity/overview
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

- **Pass 4 (2026-10-15, AWS parts only; 0008 condition 12):** Junior reviewed the v5 AWS parts (AD-04, AD-05, AD-19, AD-20, AD-27, AD-30, sections 4.5, 4.6, 4.13, 4.15, 6.1, 6.2, 9, EC-121 to EC-124, EC-128). **Not independent:** Junior wrote v5. 7 findings, all fixed in the text: RV4-01 (Medium) the presigned-link upload fallback needed a stored AWS key and couldn't limit size; RV4-02 (Medium) a backup account inside the same AWS Organization is reachable from a stolen management login; RV4-03 (Medium) no account-level guardrails (organisation policies, region lock with `us-east-1` allowed, root and IAM alerts); RV4-04 (Medium, legal) no OpenStreetMap attribution for the base map; RV4-05 (Low) the backup read role can read private photos (accepted, documented); RV4-06 (Low) bucket encryption unstated; RV4-07 (Low) flat-rate allowances aren't hard limits (estimate added). Threat T-30 added to the threat model. Still to check in the spike: EC-121, EC-123, EC-124, EC-68, EC-128.

- **Pass 3 (2026-10-14 to 15, the last pass on Isaac's word):** the reviewer verified the 29 pass-2 items (16 fixed, 8 partly fixed, 4 where the fix made a new problem, 1 not fixed) and found 24 new issues: 3 High (deleted or removed posts could come back live; hiding and keeping a post re-published it to people added to a list since; search scores and pin prices revealed hidden posts below the threshold), 11 Medium, 10 Low, so v3 did not pass. Junior reproduced the three Highs on v3, fixed them and the testable Mediums and Lows in prototype schema v4, and tested those (section 17). Isaac then asked for the rest to be fixed in this document without further tests, to save cost. Those fixes cover the email-existence checks, pulled backups, the restore replay, logged reads, analytics unlinking, store builds, the under-18 memory, the AI cache, deleted posts and times, the stale evidence, and the cross-document list in section 15.E. They are design changes reviewed only by Junior. New founder decisions: EC-98, EC-99, EC-100, EC-107, EC-109 (section 15). Not done: the full-size property test and the speed test on v4, a fourth review pass, and the docs-consistency review.

## Change log
- 2026-10-15, Claude for Tolu: Tolu accepted the architecture as Isaac did (all but AD-20, open question E16) and agreed to Isaac's E15 country list (+234, UK, US and Canada).
- 2026-10-15, Claude for Tolu: Tolu accepted the beta tester-list rule for SMS codes (EC-125, EC-80; sections 4.10, 15 A.10).
- 2026-10-15, Claude for Tolu: known-image (CSAM) check decided (A.9, EC-50; 0008 Open list): reports only in the invite-only beta, hash-matching before sign-ups open beyond invites; Tolu chose it and confirmed Isaac agrees.
- 2026-10-15, Claude for Tolu: Tolu agreed to AI search as a filter picker (AD-08, section 15 A.2; open question E10).
- 2026-10-15, Junior for Isaac: review pass 4 on the AWS parts (0008 condition 12; Appendix C): upload fallback, backup account outside the Organization, account guardrails, OpenStreetMap attribution, encryption, flat-rate allowances. 0008 (accepted 2026-10-15), 0011 (accepted 2026-10-15) and AD-08 (Isaac, Tolu to agree) brought in.
- 2026-10-15, Junior for Isaac: Isaac's E15 answer (allowlist +234, UK, US and Canada; waiting for Tolu) in section 4.10; EC-132 (+1 matched by country, not prefix). Not reviewed.
- 2026-10-15, Junior for Isaac: v6.1, SMS abuse limits. Isaac accepted the beta tester-list hook (EC-125; waiting for Tolu). Proposed for Tolu: the `sms-gate` function with app attestation and single-use send tickets, so device limits run on the server (EC-127), and the verify-rate cut-off in `send-sms` (EC-130); EC-130 and EC-131 added; Google and Apple added to section 7.4; the Play Integrity key added to section 6.2. Not reviewed and not tested.
- 2026-10-15, Junior for Isaac: v6, decisions 0009 (phone and SMS code sign-in) and 0010 (post timer, caps on SMS and AI only) brought in; Junior's proposals in section 15 A.10; EC-125 to EC-127. After the docs-consistency review (2 High, 8 Medium): no CSAM check in the beta made a founder decision (A.9), deletion codes protected from the SMS cap (EC-129), a monthly AI cap, E14 moved to before public launch, Tolu's acceptance limited to v4, the block rule marked proposed, and other documents aligned. Junior's own review of the AWS parts added the GET-only caching note, the upload-route check (EC-128), log retention and the image pixel limit. Prototype untouched (Isaac). No independent review or test.
- 2026-10-15, Junior for Isaac: v5, all hosting outside Supabase moved from Cloudflare to AWS and the base map from OpenFreeMap to Protomaps on S3 (Isaac's call); AD-30, section 4.15, EC-121 to EC-124. Not reviewed and not tested.
- 2026-10-15, Junior for Isaac: v4 after review pass 3 (prototype schema v4; document-only fixes untested at Isaac's request); merged with Tolu's EC-78 decision.
- 2026-10-14, Junior for Isaac: v3 after review pass 2 (prototype schema v3).
- 2026-10-14, Junior for Isaac: v2 after review pass 1 and prototype testing.
- 2026-10-14, Junior for Isaac: v1 draft for the edge-case review passes.
