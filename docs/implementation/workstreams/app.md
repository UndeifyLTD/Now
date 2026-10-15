# Phone app and admin console (APP)

**Owners:** Tolu (app shell, sign-in and accounts, places and posts, feeds, saves, search, sharing, notifications) and Isaac (profiles and the social graph, audiences, photos, reports, the admin console). The map screens are in [map.md](map.md). **Status:** Draft v1 by Junior for Isaac, 2026-10-15. Tolu's tasks are proposed until he agrees. **Change control:** Isaac, Tolu or Junior on their instruction ([CONTRIBUTING](../../../CONTRIBUTING.md) §2).

The Expo app for Android and iOS, screen by screen, following the [user walkthrough](../../product/user-walkthrough.md), plus the web-only admin console built from the same code (FR-MOD-09). Each screen is owned by the person who owns its feature end to end, so the two founders work in different folders of `app/`. Shared pieces (the map, the preview card, the audience picker, the photo module, the sign-in gate) are components with fixed props, listed in [contracts.md](../contracts.md) §5.

**Design source:** [system architecture](../../engineering/system-architecture.md) §4.1 (the phone app), §4.11 (admin console), §5 (journeys); [user walkthrough](../../product/user-walkthrough.md); [following and friends](../../product/following-and-friends.md).

## 1. Rules for every screen
1. **The app calls only `api` functions** through the data layer (APP-04), never tables, and never trusts itself to hide anything: the server decides who sees what (NFR-SEC-01).
2. **Nothing private outlives the member's session on the phone:** non-public posts and photos are held in memory only; everything stored is keyed by member and wiped at sign-out or when the server ends the session (EC-61, EC-100).
3. **Location travels only in request bodies,** rounded to about 100 m (EC-66).
4. **Plain English** everywhere (NFR-USE-02); dates, never times, on anyone's content; errors caused by blocks look like "not found".
5. **Designs come first:** a screen is built from its design (DES tasks in [plan.md](../plan.md) §7) and the shared kit (APP-02), never ad hoc.
6. **Folders by feature, one owner each,** so CODEOWNERS can name them: Tolu owns `app/(auth)`, `app/place`, `app/post`, `app/feed`, `app/search`, `app/saved`, `app/notifications`, `app/settings` and `app/settings/account`; Isaac owns `app/(map)`, `app/profile/[username]`, `app/settings/privacy` (blocked, muted, lists, requests), `app/report` and `app/admin`. Editing your own profile lives in `app/settings/account` (Tolu); viewing any profile lives in `app/profile` (Isaac).

## 2. Shell and shared foundations (Tolu, except APP-27)

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| APP-01 | **Expo project:** TypeScript, Expo Router, the SDK pinned (New Architecture), development builds (MapLibre needs native code), EAS profiles for development, preview and production with over-the-air updates off in production (AD-23); minimum Android and iOS versions set and written into the SRS. | Tolu | Isaac | FND-06 | NFR-COMP-01, NFR-COMP-03 | M0 | M | Code | ⬜ |
| APP-02 | **Design kit in code:** tokens, colours, type that follows the phone's font size, buttons, inputs, sheets, cards, list rows, empty and error states, from DES-01. | Tolu | Isaac | APP-01, DES-01 | NFR-USE-02 | M1 | M | Code | ⬜ |
| APP-03 | **Navigation and the sign-in gate:** tabs per the walkthrough; guests browse the public map, places, posts and profiles; `requireAccount(action)` shows the short explanation, runs sign-in and then completes the interrupted action. | Tolu | Isaac | APP-01 | FR-AUTH-01, FR-AUTH-02 | M1 | M | Code | ⬜ |
| APP-04 | **Data layer and shared-phone safety:** the API client (functions only) with generated types; TanStack Query persisted per member (`now-cache-<member>`), public content only on disk, non-public held in memory; a separate guest cache; wipe the member's cache and image cache at sign-out and whenever the server ends the session, before showing anything; the session encrypted with a key in secure storage. | Tolu | Isaac | APP-01, FND-15 | NFR-SEC-13, NFR-PERF-06 | M1 | L | Code + Security | ⬜ |
| APP-05 | **Offline posting queue:** posts and photos saved on the phone first, uploaded with retries, a client-made ID so a retry never duplicates; the queue is per member, and another account sees only "1 unsent post from another account". | Tolu | Isaac | APP-04, APP-33 | NFR-REL-01 | M2 | M | Code + Security | ⬜ |
| APP-06 | **Crash reporting and interface events:** Sentry with the scrubbing settings (FND-14); the batched `log_ui_events` client with no free text and no exact location. | Tolu | Isaac | FND-14, DB-46 | NFR-REL-04, NFR-MAINT-02, FR-TEAM-02 | M2 | S | Code + Security | ⬜ |
| APP-07 | **Welcome screen:** one screen, no slideshow, Explore goes straight to the map as a guest. | Tolu | Isaac | APP-03, DES-02 | FR-AUTH-12 | M1 | S | Code | ⬜ |
| APP-27 | **Photo module** (Isaac; used by posting, the profile and every screen with photos): pick 1–5 photos, asking for the original file with its location (`ACCESS_MEDIA_LOCATION` on Android, per SPK-06); run the caller's location check on the original before anything is stripped, keeping only its three-way result; shrink to 1,440 px at about 0.7 quality (about 200 KB); strip location and time on the phone; upload with tickets through the `img` route with the SHA-256 (BE-20); retries; return receipts with each result. A photo component that renews signed links and caches by photo ID and size, prefixed by member. Stills only, no autoplay. | Isaac | Tolu | BE-21, APP-04, SPK-06 | FR-POST-01, NFR-PERF-03, NFR-PERF-04, NFR-PRIV-08 | M1 | L | Code + Security | ⬜ |

## 3. Sign-in and accounts (Tolu)

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| APP-10 | **Phone sign-in:** explanation, "Continue with phone", the number with +234 preset (parsed to international format on the phone), allowlisted countries accepted and others refused clearly, a Turnstile token with the code request, code entry, resend after the cooldown, the same invite-only message whenever no code arrives. The fallback channel is APP-16. | Tolu | Isaac | APP-03, BE-02 | FR-AUTH-13, FR-AUTH-14, FR-AUTH-16, NFR-SEC-13 | M1 | L | Code + Security | ⬜ |
| APP-11 | **Sign-up steps** in the order FR-AUTH-16 sets: after the code, date of birth (under 18 stops), the community rules, username and display name (photo and bio optional), the invite code, account type, interests; "follow a few people" (from APP-26 once it exists, skippable); then the interrupted action completes. | Tolu | Isaac | APP-10, DB-11 | FR-AUTH-07, FR-AUTH-10, FR-AUTH-16, FR-PROF-01, FR-PROF-04, FR-PROF-09 | M1 | M | Code + Security | ⬜ |
| APP-12 | **Devices and recovery:** register the install ID after sign-in; new-device notices; change phone (fresh code first); "Add a recovery email" suggested after the first week. | Tolu | Isaac | APP-10, DB-13, BE-05 | FR-AUTH-09, FR-AUTH-18, FR-AUTH-19 | M2 | M | Code + Security | ⬜ |
| APP-13 | **Settings hub:** account type (Isaac's `set_private`), the default audience (through Isaac's picker, APP-29), links to Isaac's saved lists, blocked and muted accounts and follow requests screens, location, notification switches, "log out of all devices". | Tolu | Isaac | APP-10, DB-12, DB-44, APP-29 | FR-SET-01, FR-AUTH-08, FR-NOT-02 | M2 | M | Code | ⬜ |
| APP-14 | **Edit profile:** display name, photo (through APP-27), bio, home city, username (once every 30 days). | Tolu | Isaac | DB-12, APP-27 | FR-PROF-02, FR-PROF-03 | M2 | S | Code | ⬜ |
| APP-15 | **Delete, restore and export:** request deletion (fresh code first), "Restore" when signing back in within 30 days, download my data. | Tolu | Isaac | DB-14, BE-06 | FR-SET-02, FR-SET-03 | M2 | M | Code + Security | ⬜ |
| APP-16 | **When a code doesn't arrive:** after a resend, offer the fallback channel (WhatsApp or voice) from BE-04. | Tolu | Isaac | APP-10, BE-04 | FR-AUTH-17 | M2 | S | Code | ⬜ |

## 4. Profiles, social graph and audiences (Isaac)

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| APP-20 | **Profile screen:** username, display name, photo, bio, home city, follower and following counts, places been; Posts, Map (MAP-12) and Saved tabs (Saved for the owner only); no rank or streak; "NOW team" badge; the invite link and QR code. | Isaac | Tolu | DB-24, MAP-12 | FR-PROF-05, FR-PROF-06, FR-PROF-07, FR-PROF-08, FR-PROF-11 | M2 | M | Code + Security | ⬜ |
| APP-21 | **Follow and unfollow** (M1): the follow button on profiles, post author lines and the place page, and "add by username" (`follow` takes a username, so M1 testers can find each other before search and profiles exist). | Isaac | Tolu | DB-22 | FR-SOC-01, FR-SOC-02 | M1 | M | Code + Security | ⬜ |
| APP-22 | **Block and mute:** from a profile; the blocked and muted lists in settings. | Isaac | Tolu | DB-23 | FR-SOC-06, FR-SOC-07 | M2 | S | Code + Security | ⬜ |
| APP-23 | **Audience picker** (a shared component for Tolu's posting flow), M1 version: Public, Friends, Only me. | Isaac | Tolu | APP-02 | FR-AUD-01, FR-AUD-07 | M1 | M | Code + Security | ⬜ |
| APP-24 | **Saved lists:** create, name, rename, add and remove friends, delete (the app says deleting ends access). | Isaac | Tolu | DB-25, APP-23 | FR-AUD-02, FR-AUD-03, FR-AUD-05 | M2 | M | Code + Security | ⬜ |
| APP-25 | **Change a live post's audience:** explains that new people see it only after the delay. | Isaac | Tolu | DB-27, APP-23 | FR-POST-09, FR-AUD-04 | M2 | S | Code + Security | ⬜ |
| APP-26 | **People suggestions** in sign-up and on the profile. | Isaac | Tolu | DB-29 | FR-SOC-08 | M2 | S | Code | ⬜ |
| APP-28 | **Requests and follower lists** (M2): accept or decline follow requests, followers and following lists, remove a follower, "you're now friends". | Isaac | Tolu | DB-24, APP-21 | FR-SOC-03, FR-SOC-04, FR-SOC-05, FR-SOC-11 | M2 | M | Code + Security | ⬜ |
| APP-29 | **Audience picker, full version** (M2): saved lists, Choose people with "Save as list", and the default audience. | Isaac | Tolu | DB-25, DB-26, APP-23 | FR-AUD-06 | M2 | M | Code + Security | ⬜ |

## 5. Places, posts, feeds and the rest of the app (Tolu)

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| APP-30 | **Place preview card** (shared component for the map home): renders the pin data it is handed at once, then fetches the preview: name, area, best photo, counts from 3 people, usual price, top tags; under 3 people, the newest post the viewer may see shown as one person's post. **Done when:** it opens within 1 second on 4G on the low-end phone. | Tolu | Isaac | DB-38, APP-27 | FR-PLC-02, FR-MAP-12, FR-PLC-12, NFR-PERF-02 | M1 | M | Code | ⬜ |
| APP-31 | **Place page:** photo grid, summary, posts (people you follow first, each with its own verdict and price), "people you follow went", saved count (never who; real counts once DB-40 lands in M2), practical tags, "NOW team · visited [date]". | Tolu | Isaac | DB-38 | FR-PLC-03, FR-PLC-05, FR-PLC-06, FR-PLC-08, FR-PLC-09, FR-PLC-12 | M1 | L | Code | ⬜ |
| APP-32 | **Post view, likes and comments:** date only; like; comment, edit and delete own comments; the poster deletes comments or turns them off. | Tolu | Isaac | DB-39 | FR-POST-08, FR-FEED-03, FR-FEED-04, FR-FEED-05 | M2 | M | Code | ⬜ |
| APP-33 | **Posting flow:** pick the place (nearby or search); photos through APP-27; Worth it / Mid / No; price with one-tap Skip; tags; text; audience through APP-23; the timer with "Post now" and its warning; past visits up to 3 months; "being checked" message for held posts. **Done when:** a post with only the required parts takes under 30 seconds. | Tolu | Isaac | DB-32, APP-27, APP-23 | FR-POST-01, FR-POST-02, FR-POST-03, FR-POST-04, FR-POST-05, FR-POST-06, FR-POST-07, FR-POST-15, FR-POST-19, NFR-USE-01 | M1 | L | Code + Security | ⬜ |
| APP-34 | **Adding a place and the photo-location check** (decision 0011): the "Is this the same place?" prompt; "Are you there now?" before reading location; pin drag; "Only your friends can see this until NOW checks the place"; the photo check (photo GPS and date against the chosen place and date range: matches, far away or unknown; an old photo is unknown) passed to the photo module, so only the three-way result leaves the phone. | Tolu | Isaac | DB-36, APP-33, SPK-06 | FR-PLC-07, FR-PLC-11, FR-POST-20, NFR-PRIV-02 | M2 | M | Code + Security | ⬜ |
| APP-35 | **Edit or delete my post:** text and tags (a held edit keeps the old text showing), delete. | Tolu | Isaac | DB-35 | FR-POST-09 | M2 | S | Code | ⬜ |
| APP-36 | **Following feed** (M1). Near you is APP-45. | Tolu | Isaac | DB-41 | FR-FEED-01 | M1 | M | Code | ⬜ |
| APP-37 | **"Tonight / This weekend near you" strip** (shared component for the map home). | Tolu | Isaac | DB-45 | FR-MAP-08 | M2 | S | Code | ⬜ |
| APP-38 | **Saved, "Been here" and "Did you go?"** | Tolu | Isaac | DB-40 | FR-SAVE-01, FR-SAVE-02, FR-SAVE-03 | M2 | M | Code | ⬜ |
| APP-39 | **Search:** places, areas and usernames for everyone; AI search for members, showing what NOW doesn't know (hours, dates), with a "these results are wrong" control (`ai_answer_reported`); keyword results stay when AI is off, slow or failing. | Tolu | Isaac | DB-42, BE-08 | FR-SRCH-01, FR-SRCH-02, NFR-PERF-08 | M2 | M | Code | ⬜ |
| APP-40 | **Sharing:** share a place out as a link; receive shares from TikTok and Instagram (tracking parameters removed, EC-47), suggestions from the caption, manual pick always possible. | Tolu | Isaac | BE-10, BE-24 | FR-SHR-01, FR-SHR-02 | M2 | M | Code + Security | ⬜ |
| APP-41 | **Notifications:** the in-app inbox; push registration at sign-in, token deleted locally at sign-out even offline; details fetched only through a permission check. | Tolu | Isaac | DB-44, BE-07 | FR-NOT-01, FR-NOT-02, FR-NOT-03 | M2 | M | Code + Security | ⬜ |
| APP-42 | **Private ranked list** (Could): the optional "better or worse than…?" step after posting. | Tolu | Isaac | DB-49, APP-33 | FR-POST-10 | M2 | S | Code | ⬜ |
| APP-43 | **Team posts:** the "NOW team" label on team accounts' posts. | Tolu | Isaac | DB-64, APP-31 | FR-TEAM-01, FR-PLC-06 | M2 | S | Code | ⬜ |
| APP-44 | **Accessibility pass** (before launch): screen-reader labels on key actions, large system fonts, pin meaning never by colour alone. | Tolu | Isaac | APP-02 | NFR-USE-03 | Later | M | Code | ⏸️ |
| APP-45 | **Near you feed** (M2): popular public posts nearby, ranked as DB-45 sets. | Tolu | Isaac | DB-45, APP-36 | FR-FEED-02 | M2 | S | Code | ⬜ |
| APP-46 | **Proposed by Tolu (place review, 2026-10-15), waiting for Isaac:** **"Change place"** on the author's own post within 7 days, with the new place confirmed. | Tolu | Isaac | DB-54, APP-35 | FR-POST-21 | M2 | S | Code | 🟡 |
| APP-47 | **Proposed by Tolu (place review, 2026-10-15), waiting for Isaac:** **search-first place step and confirmation:** a search box first (names, nicknames, areas, streets, landmarks across Lagos), then the closest few places, saved and recently used places, and "Can't find it? Add this place."; "Posting to [place], [area]" before the post goes out; a suggestion always needs a tap; when the photo check says far away, ask "Is [place] right?" without blocking. | Tolu | Isaac | APP-33, APP-34, DB-53 | FR-POST-22, FR-POST-23 | M2 | M | Code + Security | 🟡 |

## 6. Reports and the admin console (Isaac)

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| APP-50 | **Reporting in the app:** report a post, comment, photo, profile or place; "I'm in this photo and didn't agree"; report a member as under 18. | Isaac | Tolu | DB-60 | FR-MOD-01, FR-MOD-02, FR-MOD-07 | M2 | M | Code + Security | ⬜ |
| APP-51 | **Admin console** (web-only build of the staff screens, never in the member app): staff sign-in with multi-factor; the queues (safety, photo complaints, held posts and comments, reports, under-18, new places, bursts with invite groups); every action in DB-61; member text shown as plain text only; strict content security policy. | Isaac | Tolu | DB-61, BE-27 | FR-MOD-03, FR-MOD-04, FR-MOD-05, FR-MOD-06, FR-MOD-08, FR-MOD-09, NFR-SEC-17, NFR-SEC-24 | M2 | L | Code + Security | ⬜ |
| APP-52 | **Proposed by Tolu (place review, 2026-10-15), waiting for Isaac:** **place corrections and "Wrong place" in the app:** the "Something's wrong with this place" sheet on the place page and the "Wrong place" reason in the report button; the console's place-review screen showing reasons and the photo-location hint. | Isaac | Tolu | DB-67, DB-68, APP-50 | FR-PLC-13, FR-MOD-10 | M2 | M | Code + Security | 🟡 |
