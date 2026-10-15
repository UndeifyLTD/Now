# Database (DB)

**Owners:** Isaac (base, permissions, social graph, photos, map reads, moderation and rating integrity) and Tolu (accounts, places, posts, ratings, totals, feeds, search, notifications, analytics). **Status:** Draft v1 by Junior for Isaac, 2026-10-15. Tolu's tasks are proposed until he agrees. **Change control:** Isaac, Tolu or Junior on their instruction ([CONTRIBUTING](../../../CONTRIBUTING.md) §2).

The Supabase Postgres database is the core of NOW and its permission engine (system architecture principle P1): every table, every rule about who sees what, every function the app calls, and the scheduled jobs. Each task is owned by the person who owns that feature end to end, so the two founders write different migrations and tables. Where one person's code calls the other's, it goes through a contract in [contracts.md](../contracts.md) §2, never by reaching into the other's tables.

**Design source:** [system architecture](../../engineering/system-architecture.md) §4.2 (schemas, settings, tables), §4.3 (the API), §4.8 (jobs), §5 (journeys F-01 to F-19), §7.1 (the visibility rule). The [prototype](../../../prototypes/architecture-check/README.md) (schema v4, 141 rule checks) is evidence to learn from, **not code to copy**: the build starts from fresh migrations in `supabase/migrations`.

## 1. Rules for every migration and function
1. **Fresh migrations, small and ordered.** One migration per task where possible, named after the task ID (`20261016120000_db_21_can_view.sql`). "Expand, then contract" for changes to live tables.
2. **The app calls only `api` functions** (AD-02); tables live in `app`, helpers in `private`, staff functions in `admin_api`, analytics in `analytics`. Only `api` and `admin_api` are exposed.
3. **Every function** starts with `private.require_member()` (DB-04), keeps an empty `search_path`, names extension objects in full, validates its inputs, caps page sizes at 100, returns dates and never times, and answers "not found" for anything a block, an inactive member or a missing row hides (system architecture §4.3).
4. **Every rule has a "can see" twin** (principle P12): a test that something hidden stays hidden comes with a test that something allowed is shown.
5. **Tests ship with the migration** in `supabase/tests`, named with the requirement IDs they prove. The access-control suite (SEC-02) must stay green on every pull request.
6. **Derived data never grants access** (P2): totals, pins, inboxes and caches list candidates only; every post is checked again when read.
7. **Bulk mode** (imports, restores) is a one-transaction flag (`set_config(..., true)`), never a session setting (system architecture §4.8).
8. **Types regenerate** in CI after every schema change (FND-15).

## 2. Build order
```mermaid
flowchart LR
  B[Base: DB-01 to DB-05] --> ACC[Accounts: DB-10, DB-11, DB-16]
  B --> STUB[Contract stubs: DB-17, DB-18]
  ACC --> SOC[Social tables: DB-20]
  ACC --> PL[Places and posts: DB-30, DB-31]
  SOC --> VIS[Visibility: DB-21]
  PL --> VIS
  STUB --> POST[create_post, ratings, publish: DB-32 to DB-34]
  VIS --> POST
  PH[Photos: DB-50] --> POST
  POST --> STATS[Totals: DB-37]
  STATS --> READ[Place reads DB-38, pins DB-55]
  POST --> FEED[Feeds: DB-41]
  VIS --> FOLLOW[Follow: DB-22]
```
M1 (the walking skeleton) needs the left half of this diagram end to end. Everything else is M2.

## 3. Base (Isaac)
The ground everything else stands on: schemas, roles, test harness, CI guards and shared helpers.

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| DB-01 | **Schemas, roles and settings** (system architecture §4.2): `api`, `admin_api`, `app`, `private`, `analytics`; execute rights revoked from `PUBLIC` everywhere and granted explicitly; extensions (PostGIS, pg_trgm, pgcrypto) in `extensions`; only `api` and `admin_api` exposed; GraphQL, Realtime and Storage off; at most 100 rows per response. | Isaac | Tolu | FND-08 | NFR-SEC-01, NFR-SEC-19 | M0 | M | Code + Security | ⬜ |
| DB-02 | **Test harness:** SQL tests (`supabase test db`) and API tests that call functions through supabase-js as real signed-in members and as guests; factories for members, follows, places and posts; a helper that pairs every "can't see" check with its "can see" twin; wired into CI. | Isaac | Tolu | DB-01, FND-07 | NFR-SEC-02 | M0 | M | Code | ⬜ |
| DB-03 | **CI guards** ported from the prototype: the callable-function allowlist (any function in an exposed schema not on the list fails the build) and the empty-`search_path` check for `api`, `admin_api` and `private`; Supabase's security advisor fails the build on findings. | Isaac | Tolu | DB-02 | NFR-SEC-01 | M0 | S | Code + Security | ⬜ |
| DB-04 | **Shared helpers:** `private.require_member()` (session still exists, member active, rules accepted); the "not found" error convention; `private.check_rate(action)` on `rate_buckets`; the Lagos-date helper; cursor encryption with keys in Vault (two active during rotation, AD-28). | Isaac | Tolu | DB-01 | NFR-SEC-06, NFR-SEC-16, NFR-PRIV-11 | M1 | M | Code + Security | ⬜ |
| DB-05 | **`app_config`** and `api.get_app_config()`: feature switches (AI search, share-in, posting, comments, sign-ups, read-only), `require_invite`, the burst mode, SMS and AI limits, the minimum app version, the risky-word list version. | Tolu | Isaac | DB-01 | NFR-MAINT-01 | M1 | S | Code | ⬜ |
| DB-06 | **`revocation_log`**: append-only, no content; the trigger helper every table that takes access away uses (the full list of events in system architecture §4.2). | Isaac | Tolu | DB-01 | — | M2 | S | Code + Security | ⬜ |
| DB-07 | **Staff and audit:** `staff` and `audit_log` tables; `private.require_staff()` checks a staff role, multi-factor sign-in (`aal2`) and a multi-factor check within 12 hours from the TOTP time in the token's `amr` claim; every `admin_api` function writes the audit log; staff logins can't post or follow. | Isaac | Tolu | DB-04 | NFR-SEC-07, NFR-SEC-09, NFR-SEC-24 | M2 | M | Code + Security | ⬜ |
| DB-08 | **Direct-access logging and break-glass** (EC-59): `pgaudit` on writes by direct roles and on reads of `auth.users`, `posts`, `member_private`, `audience_lists`, `audience_list_members` and `post_audience`; daily export (Supabase keeps 7 days); the break-glass role switched on per incident and off after it. | Isaac | Tolu | DB-07, FND-11 | NFR-SEC-09 | M3 | M | Code + Security | ⬜ |
| DB-09 | **Development seed data** (`seed.sql`, never loaded in production): members of every kind (public, private, team, banned), follows and friendships, lists, places (live, pending, closed), posts in every audience and status. | Tolu | Isaac | DB-20, DB-31 | — | M1 | S | Code | ⬜ |

## 4. Accounts (Tolu)
Members, profiles, invites, the tester list, devices, recovery and deletion. The sign-in hook itself is in [backend.md](backend.md) (BE-02).

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| DB-10 | **Account tables** with their row rules: `members` (phone number and recovery email stay in `auth.users`, never returned), `member_private` (owner and staff only), `invites`, `age_refusals`, `beta_testers` (a keyed hash of each tester's number). | Tolu | Isaac | DB-01 | FR-AUTH-15, FR-PROF-01 | M1 | M | Code + Security | ⬜ |
| DB-11 | **`api.create_profile`** (F-02 step 2): username rules and reserved words; date of birth checked and thrown away, only "18 or over" kept; a refusal remembered 30 days as a keyed hash in `age_refusals`; community rules version recorded; invite code required while `require_invite` is on, with the invite group recorded for moderators; interests; team and founding-poster cohorts left out of measures. | Tolu | Isaac | DB-10, DB-04 | FR-AUTH-07, FR-AUTH-10, FR-PROF-01, FR-PROF-09, FR-PROF-10, NFR-SAFE-03, FR-TEAM-03, FR-TEAM-04 | M1 | M | Code + Security | ⬜ |
| DB-12 | **Profile editing and settings:** `update_profile` (username change at most once every 30 days), `get_settings`. | Tolu | Isaac | DB-11 | FR-PROF-02, FR-PROF-03, FR-SET-01 | M2 | S | Code | ⬜ |
| DB-13 | **Devices and recovery** (F-02 steps 5 and 6): the install ID registered with the session, and the API refuses a session that hasn't registered; `change_phone` with a fresh code to the current number, then the new one; `add_recovery_email` that answers the same whether or not another account holds the address (RV3-07); "log out of all devices". | Tolu | Isaac | DB-11 | FR-AUTH-08, FR-AUTH-09, FR-AUTH-18, FR-AUTH-19, NFR-SEC-12 | M2 | M | Code + Security | ⬜ |
| DB-14 | **Account deletion and restore** (F-16): `request_account_deletion` (everything the member made disappears at once, sessions end, push tokens removed), `restore_account` within 30 days, `purge_deleted_accounts` daily (unless on legal hold), each deletion written to `revocation_log`. | Tolu | Isaac | DB-11, DB-06 | FR-SET-03 | M2 | M | Code + Security | ⬜ |
| DB-15 | **Account clean-up** (part of the daily `cleanup` job): logins with no profile after 7 days, expired invites, old rate buckets, age refusals after 30 days. | Tolu | Isaac | DB-11 | FR-AUTH-07 | M2 | S | Code | ⬜ |
| DB-16 | **Tester list** (EC-125, accepted by both founders): a founder-only way to add a tester's number with their invite; the check `send-sms` calls; never an answer that reveals whether a number is a tester. | Tolu | Isaac | DB-10 | NFR-SEC-12, NFR-SEC-21 | M1 | S | Code + Security | ⬜ |
| DB-17 | **Tolu's contract stubs** ([contracts.md](../contracts.md) §2): `private.notify`, `private.log_event`, `private.seed_inbox` and `private.drop_from_inbox` with their final signatures, doing nothing yet, so Isaac's code can call them from M1. | Tolu | Isaac | DB-01 | — | M1 | S | Code | ⬜ |

## 5. Social graph and visibility (Isaac)
Follows, friends, requests, blocks, mutes, private accounts, saved lists, picks, and **the one visibility rule** every read of a post passes (system architecture §7.1, AD-29).

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| DB-18 | **Isaac's contract stubs** ([contracts.md](../contracts.md) §2): `private.take_audience_snapshot` (Public, Friends and Only me need none), `private.signal_weight` (returns 1), `private.check_risky_text` (returns false) with their final signatures, so Tolu's posting and totals code can call them from M1. | Isaac | Tolu | DB-01 | — | M1 | S | Code | ⬜ |
| DB-20 | **Social tables** with row rules: `follows`, `follow_requests`, `block_pairs` (both orders; only the blocker can read a row), `mutes`. Friends are never stored: both follows existing is friendship (AD-26). | Isaac | Tolu | DB-10 | FR-SOC-01, FR-SOC-03, FR-SOC-06, FR-SOC-07 | M1 | S | Code + Security | ⬜ |
| DB-21 | **The visibility rule:** `private.can_view(viewer, post)` exactly as system architecture §7.1; the posts policy wrapper that checks the values it is given are the row's own (RV3-14); the place part written inline for speed (EC-77) and checked against the function by the property test; the public projection guests and shared surfaces read. | Isaac | Tolu | DB-20, DB-31 | NFR-SEC-01, FR-PLC-10, FR-MAP-10, NFR-SAFE-02, FR-AUD-07 | M1 | L | Code + Security | ⬜ |
| DB-22 | **Follow functions** (F-05): `follow` (a private account gets a request), `unfollow`, `respond_request`, `remove_follower`; a lock on the pair per transaction; "you're now friends" through `private.notify`; any follow ending removes both from each other's lists and deletes every snapshot row between them, and the unfollower's inbox drops the author; a new follow seeds the inbox through `private.seed_inbox`; speed limits on following. | Isaac | Tolu | DB-21, DB-04, DB-17 | FR-SOC-01, FR-SOC-02, FR-SOC-03, FR-SOC-04, FR-SOC-10, FR-AUD-04 | M1 | L | Code + Security | ⬜ |
| DB-23 | **Block, unblock, mute** (F-06): one transaction removes follows and follow requests both ways, writes `block_pairs`, hides the blocked member's comments on the blocker's posts; every per-viewer read excludes blocked pairs; mute hides posts everywhere for the muter. | Isaac | Tolu | DB-22 | FR-SOC-06, FR-SOC-07 | M2 | M | Code + Security | ⬜ |
| DB-24 | **Private accounts and profiles:** `set_private` (pending requests approved automatically on going public, never from a blocked or inactive member), `get_profile` (counts, places been, no rank), `get_followers` and `get_following` (a private account's lists only for itself and approved followers), `get_profile_places` (the places on a member's profile map, from posts the viewer may see). | Isaac | Tolu | DB-22 | FR-PROF-04, FR-PROF-05, FR-PROF-07, FR-SOC-05, FR-SOC-11 | M2 | M | Code + Security | ⬜ |
| DB-25 | **Saved lists** (F-07): `create_list`, `rename_list`, `set_list_members` (friends only; locks the follow rows first, RV3-04), `delete_list` (ends access for everyone on it). Names and members visible to the owner only. | Isaac | Tolu | DB-22 | FR-AUD-02, FR-AUD-03, FR-AUD-05 | M2 | M | Code + Security | ⬜ |
| DB-26 | **Audience snapshot** (replaces the DB-18 stub): `private.take_audience_snapshot(post)` writes `post_audience` from the list's current members who are still friends, or the picks trimmed to current friends, locking the follow rows first. | Isaac | Tolu | DB-25, DB-34 | FR-AUD-01, FR-AUD-04, FR-AUD-06 | M2 | M | Code + Security | ⬜ |
| DB-27 | **Changing a live post's audience** (F-07 table): `change_audience`, `post_audience_pending`, and the `apply_due_audience_changes` job every minute; losses at once, gains after the delay; notifications to the newly allowed people. | Isaac | Tolu | DB-26 | FR-POST-09, FR-AUD-04, FR-NOT-04 | M2 | L | Code + Security | ⬜ |
| DB-28 | **`consistency_check`** nightly: lists hold only friends, no snapshot row between non-friends, inbox rows only for followers; deletes, logs and alerts on anything stale. | Isaac | Tolu | DB-26, DB-41 | FR-AUD-03 | M2 | S | Code + Security | ⬜ |
| DB-29 | **People suggestions** (FR-SOC-08; rules written at build time, system architecture §14): "followed by people you follow", "posting near you" and "places in common", from public posts only. | Isaac | Tolu | DB-24, DB-37 | FR-SOC-08 | M2 | M | Code + Security | ⬜ |

## 6. Places, posts, ratings and totals (Tolu)

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| DB-30 | **Place tables:** `places` (status live, pending, closed, merged, rejected; `added_by` never returned), `areas` (with synonyms and polygons), categories, `search_terms`; PostGIS and trigram indexes. | Tolu | Isaac | DB-01 | FR-PLC-01 | M1 | M | Code | ⬜ |
| DB-31 | **Post tables** (system architecture §4.2): `posts` (random IDs, no sequence numbers, the status rules of RV3-02 enforced by checks, `published_on` empty until first publish, posts kept with no expiry), `post_photos` (pointing at Isaac's `photos`), `likes`, `comments` (with `pending_text`). | Tolu | Isaac | DB-30, DB-10 | FR-POST-08, FR-AUD-08, NFR-SEC-16, NFR-PRIV-11 | M1 | M | Code + Security | ⬜ |
| DB-32 | **`api.create_post`** (F-03): the acting member must match the token (EC-61); rate limit; photo receipts verified through `private.verify_receipt`; 1–5 photos; verdict required; optional price bucket and tags; text length; audience valid; a past visit within 3 months shows "visited [month]"; the member's timer becomes `publish_at` with 0–30 random minutes to the next quarter-hour; "Post now"; risky words through `private.check_risky_text`. | Tolu | Isaac | DB-31, DB-33, DB-50, DB-18 | FR-POST-01, FR-POST-02, FR-POST-03, FR-POST-04, FR-POST-05, FR-POST-07, FR-POST-15, FR-POST-19 | M1 | L | Code + Security | ⬜ |
| DB-33 | **Ratings** (AD-13): one pending or active rating per member per place (partial unique index on both states); the 30-day rule reuses an earlier rating and shows it locked; pending becomes active only when the post goes live; a rating counts only while its source exists. | Tolu | Isaac | DB-31 | FR-POST-02, FR-POST-11 | M1 | M | Code + Security | ⬜ |
| DB-34 | **The one publish step** (F-04, system architecture §4.8): `private.publish_post` and the `publish_due_posts` job every minute; Lagos date and random day rank; the audience snapshot through `private.take_audience_snapshot`; rating activated; inbox rows; "posted near you" through `private.notify`; each post published on its own (one failure is held with its reason); `FOR UPDATE SKIP LOCKED`; an author banned or deleting during the wait is held; a trigger refuses any other way to make a post live; a once-live post can never be published again. | Tolu | Isaac | DB-32, DB-17, DB-18 | FR-POST-07, FR-NOT-04, NFR-REL-08 | M1 | L | Code + Security | ⬜ |
| DB-35 | **Editing and deleting posts:** `update_post` (an edit with risky words keeps the old text and holds the edit in `pending_text`), `delete_post`, `purge_deleted_posts` daily (erased 30 days after deletion; exact times cut to dates once the abuse-signal retention has passed). | Tolu | Isaac | DB-34 | FR-POST-09, NFR-PRIV-11 | M2 | M | Code + Security | ⬜ |
| DB-36 | **Adding a place** (F-18, decision 0011): `add_place` creates a pending place visible only to the adder and their friends; the same-place lookup shows only public places and pending places the member can already see; only the confirmed pin is stored, as the place's location; a rejected place's name, pin and adder link are erased within 30 days. | Tolu | Isaac | DB-30, DB-21 | FR-PLC-07, FR-PLC-11, NFR-SAFE-02, NFR-PRIV-02 | M2 | M | Code + Security | ⬜ |
| DB-37 | **Totals** (AD-12, F-08): `place_stats` (no API role can read it) and `refresh_place_stats` hourly at a fixed minute; everything counts only once an hour old; verdict and counts from 3 people, price from 3 people who gave one; held ratings, banned and deleted accounts left out; weights through `private.signal_weight`; the smoothed worth-it score; pin eligibility (a live public post with a photo by an active public account). | Tolu | Isaac | DB-33, DB-34, DB-18 | FR-PLC-04, FR-PLC-08, FR-MAP-03, FR-MAP-04, FR-MAP-12, FR-POST-16, NFR-PRIV-10, NFR-PRIV-12 | M1 | L | Code + Security | ⬜ |
| DB-38 | **Place reads:** `get_place`, `get_place_preview` (per viewer; friends first; photo signed through `private.sign_photo_url`; under 3 people the newest visible post shown as one person's post, FR-MAP-12 as amended), `get_place_posts` (encrypted cursor; each post's own verdict and price; the "NOW team · visited [date]" label; practical-tag summary). | Tolu | Isaac | DB-37, DB-21, DB-50 | FR-PLC-02, FR-PLC-03, FR-PLC-05, FR-PLC-06, FR-PLC-09, FR-PLC-12, FR-MAP-12 | M1 | L | Code + Security | ⬜ |
| DB-39 | **Likes and comments:** like, comment (risky words held), edit and delete own comments, a poster deletes comments or turns them off; on list and picked posts, comments and likes visible only to the author and the person who made them (EC-02). | Tolu | Isaac | DB-34, DB-18 | FR-FEED-03, FR-FEED-04, FR-FEED-05, FR-POST-06 | M2 | M | Code + Security | ⬜ |
| DB-40 | **Saves, "Been here" and "Did you go?"** (F-11): owner-only rows counted in totals only once an hour old; `answer_did_you_go`; the `did_you_go` job daily at 18:00 Lagos time spread over an hour. | Tolu | Isaac | DB-30 | FR-SAVE-01, FR-SAVE-02, FR-SAVE-03, NFR-PRIV-03 | M2 | M | Code + Security | ⬜ |
| DB-41 | **Feeds** (AD-25, F-09): `feed_items` inbox (newest 300 per member), the real `private.seed_inbox`, `get_following_feed` (newest day first, random within a day, every candidate re-checked, muted removed, the slower direct query past 300), `get_near_feed` (public projection around the rounded location). | Tolu | Isaac | DB-34, DB-21 | FR-FEED-01, FR-FEED-02, NFR-PERF-07 | M1 | L | Code + Security | ⬜ |
| DB-42 | **Search** (F-10): `search(text, lat, lng)` over places (unpinned Overture places ranked lower), areas and usernames with typo tolerance and `search_terms` slang, blocked pairs excluded; `search_with_filters` for AI search, always run as the asking member. | Tolu | Isaac | DB-38, DB-24 | FR-SRCH-01, NFR-SEC-23 | M2 | M | Code + Security | ⬜ |
| DB-43 | **AI query cache:** `ai_query_cache` (no question text stored), writable only by the `ai-search` function's role. | Tolu | Isaac | DB-42 | NFR-AI-06 | M2 | S | Code + Security | ⬜ |
| DB-44 | **Notifications** (system architecture §4.9): `notifications`, `notification_prefs`, `push_tokens`; the real `private.notify` (each type can be switched off; quiet hours 22:00–08:00 in the member's time zone except security messages; at most one "posted near you" a day; "near you" by home area, never live location); the queue the `jobs` function drains. | Tolu | Isaac | DB-17 | FR-NOT-01, FR-NOT-02, FR-NOT-04, NFR-SEC-18 | M2 | M | Code + Security | ⬜ |
| DB-45 | **Ranking reads:** `get_weekend_strip` ("Tonight" Monday–Wednesday, "This weekend" Thursday–Sunday, by the phone's local day) and the Near-you ranking (weighted likes and recency), from the public projection only. | Tolu | Isaac | DB-37 | FR-MAP-08, FR-FEED-02 | M2 | M | Code + Security | ⬜ |
| DB-46 | **Analytics** ([analytics plan](../../engineering/analytics-plan.md), AD-15): the `analytics` schema; server facts from triggers through the real `private.log_event`; `log_ui_events` (capped); `analytics_id` as a keyed hash; weekly aggregates; `weekly_report` (the six measures, cohorts left out, place depth); `beta_end_cleanup` deletes beta event rows and keeps weekly totals. | Tolu | Isaac | DB-17 | FR-TEAM-02, FR-TEAM-03, NFR-MAINT-02, NFR-PRIV-07, NFR-COST-01 | M2 | M | Code + Security | ⬜ |
| DB-47 | **Overture import for all of Lagos** (system architecture §4.14, decision 0011): extract, in-scope categories mapped to NOW's chips, load in bulk mode, match by Overture ID then by name and distance, never touch pending member-added places, attribution data kept. Extends `scripts/overture_places.py`. | Tolu | Isaac | DB-30 | FR-PLC-01, NFR-LEG-01 | M1 | M | Code | ⬜ |
| DB-48 | **Place merge procedure** (EC-37): posts move to the surviving place; per member, duplicate ratings, saves and "Been here" merged keeping the newest; the old ID resolves to the new one. Used by the import and by staff. | Tolu | Isaac | DB-40, DB-37 | FR-PLC-01 | M2 | M | Code + Security | ⬜ |
| DB-49 | **Private ranked list** (Could): "better or worse than…?" comparisons, about log₂(n) taps, visible to the owner only. | Tolu | Isaac | DB-33 | FR-POST-10 | M2 | S | Code | ⬜ |

## 7. Photos (Isaac)
The database half of the photo service. The AWS half (the `img` function and CloudFront) is in [backend.md](backend.md) §3.

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| DB-50 | **Photo records and signing** (system architecture §4.5): `photos` and `upload_tickets`; `request_photo_uploads(count)` issues signed 10-minute tickets; `private.verify_receipt` for `create_post`; `private.sign_photo_url` signs only after `can_view` passes, valid to the end of the next 30-minute window; two active keys during rotation, a retired key verifies nothing; a separate export key and path (F-16); unused tickets cleaned daily. | Isaac | Tolu | DB-04, DB-18, DB-21 | NFR-SEC-11, NFR-SEC-16, FR-POST-01 | M1 | L | Code + Security | ⬜ |

## 8. Map reads (Isaac)
The database half of the map. The base map, tiles and the app's map layer are in [map.md](map.md).

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| DB-55 | **Pins** (AD-11): `get_pins_tile(z, x, y, category)`, shared through the `edge` function, from the public projection only, carrying place, category and totals past their threshold, nothing attributable, re-checking public-ness when read; `get_follow_pins(bbox)` per viewer, blocks and mutes applied; tile and size parameters checked. | Isaac | Tolu | DB-37, DB-21 | FR-MAP-03, FR-MAP-05, FR-MAP-06, FR-MAP-07, FR-MAP-10, NFR-PRIV-12 | M1 | M | Code + Security | ⬜ |

## 9. Moderation and rating integrity (Isaac)
Reports, the staff functions behind the console, the risky-word check, and the fake-rating defences. This is where Isaac's threat-hunting work meets the data.

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| DB-60 | **Reports** (F-15): `report(target_type, target_id, reason, note)` (20 a day per member, de-duplicated per target), `moderation_items`; safety categories alert both founders at once through `private.notify`; the optional safety hide after 2 reports from established accounts, using the `hidden` state. | Isaac | Tolu | DB-31, DB-44 | FR-MOD-01, FR-MOD-02, FR-MOD-07 | M2 | M | Code + Security | ⬜ |
| DB-61 | **Staff functions** in `admin_api` (system architecture §4.11): the queues; keep, hide, remove, clear a hold (always through `private.publish_post`, only for a never-live post); approve a held edit by the hash of the text read; remove a photo; strikes, pause posting 7 days, restrict rating, extra check, ban; approve, reject or merge a place; log legal and government requests; founders-only identity lookup with a reason, logged; invite groups shown with bursts. | Isaac | Tolu | DB-07, DB-60, DB-34, DB-36, DB-48 | FR-MOD-02, FR-MOD-03, FR-MOD-04, FR-MOD-05, FR-MOD-06, FR-MOD-08, NFR-SEC-17, NFR-PRIV-04, FR-TEAM-04 | M2 | L | Code + Security | ⬜ |
| DB-62 | **Risky-word check** (replaces the DB-18 stub; F-03 step 5): normalise (fold compatibility forms, remove accents, non-letters to spaces), then whole words and phrases without regular expressions; the word list versioned in `app_config`. | Isaac | Tolu | DB-18, DB-05 | FR-POST-06 | M2 | M | Code + Security | ⬜ |
| DB-63 | **Rating integrity** (replaces the DB-18 stub; F-17): the real `private.signal_weight` (half weight under 14 days old or fewer than 3 places rated, counted in full once passed); `abuse_signals` as keyed hashes with 90-day retention; the `burst_check` job every 10 minutes; flag mode in the private beta, the global mode changed only through a logged staff function. | Isaac | Tolu | DB-37, DB-07 | FR-POST-12, FR-POST-13, FR-POST-16, FR-POST-17, NFR-PRIV-09 | M2 | L | Code + Security | ⬜ |
| DB-64 | **Team accounts:** a staff function marks team accounts and founding-poster cohorts; the "NOW team" badge data. | Isaac | Tolu | DB-07 | FR-TEAM-01, FR-PROF-11 | M2 | S | Code + Security | ⬜ |

## 10. Speed (Tolu)

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| DB-70 | **Profile at launch scale** on a staging copy (system architecture §17): the member preview at a busy place (EC-77), feed pages, pins per tile, publishing in batches past about 100 posts a minute; add indexes; record the numbers in the architecture. | Tolu | Isaac | DB-38, DB-41, DB-55 | NFR-PERF-02, NFR-PERF-07 | M3 | M | Code | ⬜ |
