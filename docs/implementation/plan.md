# NOW implementation plan

**Owner:** Isaac. **Status:** Draft v1 by Junior for Isaac, 2026-10-15. **Tolu's assignments are proposed until he agrees.** Dates are left out until the start date (T15) is set; capacity is known (T1, answered 2026-10-15: Isaac about 10 hours a day to the end of November, Tolu 40 hours a week). **Change control:** Isaac, Tolu or Junior on their instruction ([CONTRIBUTING](../../CONTRIBUTING.md) §2).

How NOW's private beta gets built: what has to be done, who does each part, what waits for what, and how each part is reviewed. Start with the [README](README.md) for how to read a task row. The design being built is the [system architecture](../engineering/system-architecture.md) (accepted by both founders on 2026-10-15 except backups in a separate AWS account, open question E16); the requirements are the [SRS](../requirements/srs.md); the beta is the [beta plan](../validation/beta-plan.md).

## 1. How the work is split
- **By feature, end to end.** Each founder owns whole features, from the database to the screen, so the two rarely touch the same files. Where one founder's feature uses the other's, it goes through a fixed [contract](contracts.md), with stubs so neither waits for the other's code.
- **Isaac** takes the features where security matters most, plus the map and the whole security track: foundations (repo, CI, environments, vendor accounts), the visibility rule and the social graph, audiences and lists, photos, the map, guest reads and public pages, reports and the admin console, rating integrity, and review, testing and threat hunting.
- **Tolu** takes the core product: the app shell and design kit, sign-in and accounts, places, posts, ratings and totals, feeds, saves, search and AI search, sharing, notifications, analytics, and builds and releases.
- **Some of Isaac's tasks change owners named in accepted records,** Decision 0008 names Tolu for condition 2 (access-control tests, here SEC-10), condition 4 (the map spike and checks, here SPK-02, MAP-09, MAP-15) and condition 8 (public pages, here BE-24; also open question E6). Tolu accepted the T1 split on 2026-10-15, which gives Isaac the security work (SEC-10). **The map and public-page moves are Isaac's call from 2026-10-15 and proposed until Tolu agrees;** then 0008's owner column and E6 are updated.
- **Owner and reviewer are never the same person.** Anything touching accounts, posts, visibility, uploads, AI search or personal data also gets the security review (section 8).
- **Claude sessions** (Junior) can draft code, tests or documents for a task when its owner asks. The owner stays responsible, and the other founder still reviews.

## 2. Workstreams and who owns what

| Workstream | File | Owner | Tasks |
|---|---|---|---|
| Foundations: repo, CI, environments, accounts, secrets | [workstreams/foundations.md](workstreams/foundations.md) | Isaac (FND-05 and FND-15 Tolu) | FND-01 to FND-16 |
| Database: tables, the visibility rule, API functions, jobs | [workstreams/database.md](workstreams/database.md) | Split by feature | DB-01 to DB-70 (not every number used) |
| Backend services: Edge Functions and AWS | [workstreams/backend.md](workstreams/backend.md) | Tolu (Supabase), Isaac (AWS, `health`, backups) | BE-01 to BE-27 (not every number used) |
| Map: base map, tiles, pins, map home | [workstreams/map.md](workstreams/map.md) | Isaac | MAP-01 to MAP-16 |
| Phone app and admin console | [workstreams/app.md](workstreams/app.md) | Split by feature | APP-01 to APP-51 (not every number used) |
| Security, review and threat hunting | [workstreams/security.md](workstreams/security.md) | Isaac | SEC-01 to SEC-33 (not every number used) |
| Testing, devices and release | [workstreams/testing-release.md](workstreams/testing-release.md) | Tolu (QA-03 Isaac) | QA-01 to QA-13 (QA-12 merged into SPK-08) |
| Spikes, contracts, design, beta operations | This file, sections 5 to 7 | Mixed | SPK, CON, DES, OPS |

### Who owns each feature, layer by layer
Read across a row to see every task for one feature. "—" means the feature has nothing in that layer.

| Feature | Owner | Design | Database | Backend | App | Tests and security |
|---|---|---|---|---|---|---|
| Foundations | Isaac | — | DB-01 to DB-04, DB-06 to DB-08, DB-19 | BE-01 (Tolu) | APP-01 (Tolu), APP-04 | SEC-01 to SEC-03, SEC-19 |
| Sign-in and accounts | Tolu | DES-02 | DB-10 to DB-16, DB-59 | BE-02 to BE-06, BE-12, BE-13 | APP-03, APP-07, APP-10 to APP-16 | SEC-14, SEC-24, SPK-03, SPK-10 |
| Social graph and profiles | Isaac | DES-03 | DB-20, DB-22 to DB-24, DB-29, DB-65 | — | APP-20 to APP-22, APP-26, APP-28 | SEC-10, SEC-11, SEC-13 |
| Visibility, audiences and lists | Isaac | DES-03, DES-05 | DB-18, DB-21, DB-25 to DB-28 | — | APP-23 to APP-25, APP-29 | SEC-10, SEC-11, SEC-13 |
| Photos | Isaac | DES-03 | DB-50, DB-51 | BE-20, BE-21, BE-26, BE-16 | APP-27 | SEC-12, SEC-17, SPK-05 |
| Map and pins | Isaac | DES-03 | DB-55 | BE-23 | MAP-01 to MAP-16 | SPK-02, SEC-15 |
| Places, posts, ratings and totals | Tolu | DES-02 | DB-30 to DB-38, DB-47 to DB-49, DB-57, DB-58 | — | APP-30, APP-31, APP-33 to APP-35, APP-42, APP-43 | SEC-15, SPK-06, DB-70 |
| Likes, comments, feeds, saves | Tolu | DES-04 | DB-39 to DB-41 | — | APP-32, APP-36, APP-38, APP-45 | QA-02 |
| Search and AI search | Tolu | DES-04 | DB-42, DB-43, DB-45 | BE-08, BE-09 | APP-37, APP-39 | SEC-18 |
| Sharing (out and in) | Tolu (share pages Isaac) | DES-04 | — | BE-10, BE-24 (Isaac) | APP-40 | SPK-04 |
| Notifications | Tolu | DES-04 | DB-17, DB-44 | BE-07 | APP-41 | SPK-08 |
| Reports, moderation, rating integrity | Isaac | DES-05 | DB-60 to DB-64, DB-66 | BE-22, BE-27 | APP-50, APP-51 | SEC-22, SEC-25, SEC-30 |
| Settings, deletion and export | Tolu (web page Isaac) | DES-04 | DB-12 to DB-14 | BE-06, BE-25 (Isaac) | APP-13 to APP-15 | SEC-16 |
| Analytics and beta measures | Tolu | — | DB-46 | — | APP-06 | QA-06 |
| Monitoring and backups | Isaac | — | DB-06, DB-08 | BE-11, BE-14, BE-15 | — | SEC-20, SEC-22, SEC-31 |
| Builds and release | Tolu | DES-07 | — | — | APP-01 | QA-01 to QA-13 |

## 3. Milestones
Each milestone ends when everything in its "Done when" is true, not on a date.

| | Milestone | Done when |
|---|---|---|
| **M0** | **Foundations and spikes** | Branch protection on; CI runs on every pull request; staging Supabase and the AWS organisation exist with their guardrails; contracts agreed (CON-01); the design kit chosen; the device lab ready; spikes SPK-02, SPK-03, SPK-05 and SPK-10 answered in writing; the domain bought; the lawyer engaged; the PhotoDNA and Arachnid Shield applications sent. |
| **M1** | **Walking skeleton** (staging, on the low-end phone) | A tester on the tester list signs in by SMS, creates a profile, opens the map and sees seeded pins, posts with a photo; the post appears on its timer; a friend sees it in Following and on the place page; a follower who isn't a friend, a stranger and a guest don't see a Friends post. The access-control suite and the property test run green in CI. |
| **M2** | **Feature complete** (staging) | Every Must and Should requirement for the beta is built with its tests (section 9 lists what is left out); the admin console works end to end; AI search is built and switched off until its test set passes; the end-to-end smoke tests pass on the devices. |
| **M3** | **Hardening and go-live** | The red-team pass is done and its findings fixed (SEC-30); the security review is signed by both founders (SEC-33); speed and weak-network budgets met (QA-04, QA-05); the AI test set has passed or AI search stays off (BE-09); the lawyer's review is done and the notices are final (OPS-13); production is live (OPS-17); the first internal-testing build is out (QA-08). |
| **M4** | **Seeding window and beta day 1** | Founding posters have posted for at least 14 days and the map is seeded (OPS-09, OPS-10); testers are recruited (OPS-11); the beta entry check passes (QA-13); beta day 1 (OPS-18). |

## 4. What waits for what
The main chains. Each box is a group of tasks; the full dependencies are in each task's "Depends on" column.

```mermaid
flowchart TD
  FND[Foundations: FND-01 to FND-12] --> DBB[Database base: DB-01 to DB-05]
  CON[Contracts agreed: CON-01] --> DBB
  DBB --> ACC[Accounts tables: DB-10, DB-11, DB-16]
  ACC --> SMS[send-sms: BE-02] --> SIGNIN[Sign-in screens: APP-10, APP-11]
  SPK3[SMS spike: SPK-03] --> SMS
  ACC --> SOCIAL[Social tables: DB-20] --> VIS[Visibility rule: DB-21]
  DBB --> PLACES[Places and posts tables: DB-30, DB-31] --> VIS
  VIS --> PHOTOS[Photos: DB-50, BE-20, BE-21, APP-27]
  VIS --> POSTING[create_post, ratings, publish: DB-32 to DB-34]
  PHOTOS --> POSTING
  POSTING --> TOTALS[Totals: DB-37] --> PINS[Pins and place reads: DB-55, DB-38]
  POSTING --> FEED[Feeds: DB-41]
  SPK2[Map spike: SPK-02] --> BASEMAP[Base map and tiles: MAP-01 to MAP-04]
  BASEMAP --> MAPAPP[Map in the app: MAP-05 to MAP-09]
  PINS --> MAPAPP
  SIGNIN --> M1((M1 skeleton))
  MAPAPP --> M1
  FEED --> M1
  M1 --> M2((M2 feature complete))
  M2 --> RED[Red team and sign-off: SEC-30, SEC-33]
  LAWYER[Lawyer: OPS-02, OPS-13] --> LIVE[Production live: OPS-17]
  RED --> LIVE
  LIVE --> SEED[14-day founding-poster window: OPS-09, OPS-10] --> BETA((Beta day 1))
```

**The critical path** (the longest chain, so anything late on it moves the beta):
1. Foundations → database base → place and post tables → the visibility rule → `create_post` and the publish step → totals → pins → the map home. This chain is split between both founders, so their M1 work must interleave in the order of the diagram.
2. M2 feature work, then the red-team pass and the security sign-off.
3. **The lawyer:** real people's data can't go into production until the lawyer has reviewed where data goes (decision 0008 condition 3). Engage the lawyer in M0, not M3.
4. **The fixed 14-day window:** founding posters join at least 14 days before beta day 1 (decision 0007), so production must be live at least 14 days before the beta.

## 5. Spikes (answer these first)
A spike is a short, throwaway experiment that answers a question the build depends on. Each one ends with its answer written into the document it serves.

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| SPK-01 | **Week-1 device test** (decision 0008 condition 1, a gate on the stack): an Expo development build on the low-end phone scrolling compressed photos, opening place pages and moving between screens; the map part is SPK-02. Answer written into 0008. | Tolu | Isaac | APP-01, QA-03 | NFR-COMP-02 | M0 | M | Docs | ⬜ |
| SPK-02 | **Map spike** (0008 condition 4): tiles from a test PMTiles file through a `tiles` function and CloudFront; caching on Android and iOS (EC-123); what the flat-rate plan covers (EC-124); each carrier's CloudFront edge (EC-68); the tile-failure fallback; first look at OpenStreetMap coverage in Lagos. | Isaac | Tolu | FND-09, QA-03 | NFR-REL-06, NFR-PERF-06 | M0 | M | Docs | ⬜ |
| SPK-03 | **VerifyNow sign-in route and delivery spike** (decision 0012 conditions 1–9): verify the session flow in staging; confirm code timeout, NOW branding, price, sender ID, data location, retention and DPA in writing; test delivery on MTN, Airtel, Glo and 9mobile including DND numbers and each allowlisted country; set and record the delivery pass mark; verify the founder-run fallback, token refresh, kill switch, data map and all NFR-SEC-22 tests. No tester data until all conditions pass. | Tolu | Isaac | FND-08, QA-03 | NFR-REL-07, FR-AUTH-17, FR-AUTH-20, NFR-SEC-22, NFR-SEC-25 | M0 | M | Docs | ⬜ |
| SPK-04 | **Share-in spike** (0008 condition 9): receiving shares on Android and iOS with the app open and closed; short and redirected TikTok links; unsupported links refused; manual pick when lookup fails. | Tolu | Isaac | APP-01 | FR-SHR-02 | M1 | M | Docs | ⬜ |
| SPK-05 | **Photo upload spike:** computing SHA-256 of a 200 KB photo on the low-end phone (EC-128); location and time removed from real phone photos (EC-19); cost per processed photo. | Isaac | Tolu | FND-10, QA-03 | NFR-PRIV-08 | M0 | S | Docs | ⬜ |
| SPK-06 | **Photo location on both platforms** (decision 0011 point 8): whether Android's and iOS's photo pickers pass GPS through, with `ACCESS_MEDIA_LOCATION` on Android. | Tolu | Isaac | APP-01, QA-03 | FR-POST-20 | M1 | S | Docs | ⬜ |
| SPK-07 | **Client IP header** (EC-13): which address header the functions and database can trust behind Supabase and CloudFront. | Isaac | Tolu | FND-08, FND-10 | NFR-PRIV-09 | M1 | S | Docs | ⬜ |
| SPK-08 | **Push on low-end phones** (EC-17): visible notifications arrive on release builds with Tecno and Infinix battery savers on. | Tolu | Isaac | APP-41 | FR-NOT-01 | M2 | S | Docs | ⬜ |
| SPK-09 | **App attestation** (EC-127, EC-131): Play Integrity on Tecno and Infinix, App Attest on TestFlight, Play Integrity's daily quota. **Before public sign-ups.** | Tolu | Isaac | APP-01 | NFR-SEC-21 | Later | M | Docs | ⏸️ |
| SPK-10 | **Supabase checks:** the Pro spend cap off, the hook's payload, code expiry and attempt limits, how a successful verification can be counted (EC-130). **Done 2026-10-16:** [SPK-10 note](../research/2026-10-16-spk-10-supabase-checks.md); the production spend cap is switched off at FND-08. | Tolu | Isaac | FND-08 | NFR-SEC-14 | M0 | S | Docs | ✅ |

## 6. Contracts and design

### Contracts

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| CON-01 | **Agree the contracts** in [contracts.md](contracts.md): both founders read and adjust every row; the first migrations copy the exact types back. **Done 2026-10-15:** v1 agreed by both founders; P16 was resolved by both on 2026-10-17 and is reflected in its status line. `acting_member` decided by Isaac on 2026-10-21 (shared-phone guard only); Tolu to confirm. | Both | Both | — | NFR-SEC-01 | M0 | M | Docs | ✅ |
| CON-02 | **Freeze per milestone:** from the start of each milestone, its contracts change only to fix a bug, with both founders' approval. | Both | Both | CON-01 | NFR-MAINT-03 | M1 | S | Docs | ⬜ |

### Design
Neither founder is a designer, so design stays light: a ready-made component kit, simple screen designs one milestone ahead of the code, and plain words. Each founder designs the screens of the features they own.

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| DES-01 | **Design kit:** choose a maintained React Native component kit; NOW's colours, type, spacing and icons; category icons for pins. | Tolu | Isaac | — | NFR-USE-02 | M0 | M | — | ⬜ |
| DES-02 | **Tolu's M1 screens:** welcome, sign-in and sign-up, posting, place preview card, place page, Following feed. | Tolu | Isaac | DES-01 | NFR-USE-01 | M1 | M | — | ⬜ |
| DES-03 | **Isaac's M1 screens:** map home (pins, labels, filters, mode switch, list view), location explanation and area picker, audience picker, photo states, follow button. | Isaac | Tolu | DES-01 | FR-MAP-05 | M1 | M | — | ⬜ |
| DES-04 | **Tolu's M2 screens:** settings, saves and "Did you go?", search and AI search, sharing, notifications, comments, edit and delete, account deletion and export. | Tolu | Isaac | DES-02 | FR-SET-01 | M1 | M | — | ⬜ |
| DES-05 | **Isaac's M2 screens:** profile, followers and requests, saved lists, block and mute, reporting, the admin console. | Isaac | Tolu | DES-03 | FR-MOD-09 | M1 | M | — | ⬜ |
| DES-06 | **Words:** every user-facing line in plain English; the one message when no code arrives; "being checked"; the "Post now" warning; the list-deletion warning; public copy within decision 0005. | Tolu | Isaac | DES-02 | NFR-USE-02 | M1 | S | Docs | ⬜ |
| DES-07 | **App icon and store listing** images and text. | Tolu | Isaac | DES-01 | NFR-COMP-04 | M3 | S | — | ⬜ |

## 7. Beta operations and outside blockers
Things outside the code that the beta can't start without. Several take weeks from outside, so they start in M0 (the "Start by" column).

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| OPS-01 | **Domain:** choose and buy one that can survive a rename (NOW is a working name, decision 0005). Needed for share links, invites, email and app links. Start by: M0. **Done 2026-10-16 by Tolu:** undeify.com on Namecheap (registrar lock, domain privacy, auto-renew; registered to Tolu personally until Undeify Ltd exists); email on Zoho Mail Free (info@; SPF and DMARC set, DKIM to check). | Isaac | Tolu | — | FR-SHR-01 | M0 | S | — | ✅ |
| OPS-02 | **Engage the lawyer:** legal items 1, 2, 7, 12, 16, 17, 24 and 35, and the drafts (privacy notice, terms, DPIA). Production can't hold real people's data before this review (0008 condition 3). Start by: M0. | Isaac | Tolu | — | NFR-PRIV-05 | M0 | M | — | ⬜ |
| OPS-03 | **Apply for PhotoDNA and Arachnid Shield** (vetting takes weeks; needed before sign-ups open beyond invites). Start by: M0. | Isaac | Tolu | OPS-01 | FR-MOD-01 | M0 | S | — | ⬜ |
| OPS-04 | **SMS provider account:** sender ID registration and prices in writing, after SPK-03. | Tolu | Isaac | SPK-03 | NFR-REL-07 | M1 | S | — | ⬜ |
| OPS-05 | **Google Play personal developer account** (E11; check the current fee first). | Isaac | Tolu | — | NFR-COMP-01 | M1 | S | — | ⬜ |
| OPS-06 | **Support email** on our domain (open question O3). | Isaac | Tolu | FND-13 | FR-SET-03 | M2 | S | — | ⬜ |
| OPS-07 | **Data processing agreements** with every vendor (legal item 24, which names Tolu). | Tolu | Isaac | OPS-02 | NFR-PRIV-01 | M3 | M | — | ⬜ |
| OPS-08 | **Moderation rota and drill** (O1; Isaac leads, Tolu backs up): daily checks, the playbook, a timed drill on the console. | Isaac | Tolu | APP-51 | FR-MOD-03 | M3 | S | — | ⬜ |
| OPS-09 | **Founding posters:** recruit 5–10, give them the final participant notice, and onboard them at least 14 days before beta day 1. | Isaac | Tolu | OPS-17, OPS-13 | FR-TEAM-03 | M4 | M | — | ⬜ |
| OPS-10 | **Seeding:** 40–80 honest posts in production ([seeding guide](../operations/seeding-guide.md), decision 0007). | Both | Both | OPS-17 | FR-TEAM-01 | M4 | L | — | ⬜ |
| OPS-11 | **Recruit testers:** 8–12 friend groups, at least half beyond close friends; the participant sheet (T9); the tester list and invites. | Isaac | Tolu | OPS-13, OPS-17 | NFR-PRIV-05 | M4 | M | — | ⬜ |
| OPS-12 | **Interviews** with 20–30 people about how they picked their last outing. | Isaac | Tolu | — | FR-TEAM-02 | M2 | M | — | ⬜ |
| OPS-13 | **Final notices:** the participant notice, privacy notice and terms (beta versions) after the lawyer's answers. | Isaac | Tolu | OPS-19 | NFR-PRIV-05, NFR-LEG-03 | M3 | S | Docs | ⬜ |
| OPS-14 | **Start date** (T15) once M2 is nearly done. | Isaac | Tolu | — | FR-TEAM-02 | M2 | S | — | ⬜ |
| OPS-15 | **NDPC registration check** (legal item 15). | Isaac | Tolu | OPS-02 | NFR-PRIV-05 | M3 | S | — | ⬜ |
| OPS-16 | **Backups decision** (open question E16): a separate AWS account or not. | Both | Both | — | NFR-REL-02 | M0 | S | Docs | ⬜ |
| OPS-17 | **Production go-live:** production Supabase and AWS deployed from `main` with fresh keys; the beta switches set (invites required, flag mode, SMS and AI caps); only after the lawyer's answers (OPS-19), the vendor agreements (OPS-07), the final notices (OPS-13) and the security sign-off (SEC-33), because real people's data arrives with the founding posters (0008 condition 3, legal items 1, 12 and 24). | Isaac | Tolu | SEC-33, OPS-19, OPS-07, OPS-13, OPS-22, FND-08, FND-09 | NFR-SEC-20 | M3 | M | Code + Security | ⬜ |
| OPS-18 | **Beta day 1:** the entry check passed; the 14-day founding-poster window done; testers invited; both founders watching the alerts and the moderation queue daily; the week-4 survey (tester pack §5) scheduled. | Isaac | Tolu | QA-13, OPS-09, OPS-10, OPS-11 | FR-TEAM-02 | M4 | S | — | ⬜ |
| OPS-19 | **The lawyer's answers** on legal items 1, 2, 12, 24 and 35 and the drafts (privacy notice, terms, DPIA) received and written into the documents. | Isaac | Tolu | OPS-02 | NFR-PRIV-05 | M3 | S | Docs | ⬜ |
| OPS-20 | **Founder decisions on Musts the beta only partly delivers:** NFR-SEC-21's per-device and per-network limits come only with `sms-gate` (BE-12, before public sign-ups); iOS testers depend on TestFlight being affordable (QA-09, decision 0006 row 11, NFR-COMP-01); matching contacts (FR-SOC-09) is deferred. Either amend the SRS rows (and 0006 by decision) or bring the tasks into the beta. | Both | Both | — | NFR-MAINT-03 | M2 | S | Docs | ⬜ |
| OPS-21 | **Country allowlist** (open question E15, 0009 condition 7): agreed by both founders on 2026-10-15 (+234, UK, US and Canada, matched by country); set it in `app_config` once SPK-03 confirms delivery and a price for each country. | Both | Both | SPK-03, DB-05 | FR-AUTH-14 | M1 | S | Docs | ⬜ |
| OPS-22 | **Data map final check** against what production will actually hold and send (every vendor, every field; 0009 condition 6, legal item 19). | Isaac | Tolu | — | NFR-PRIV-01 | M3 | S | Docs | ⬜ |
| OPS-23 | **Beta cut line** (document register; risk R-30): after M1, with the real pace measured, mark which M2 tasks are cut or moved to Later, Shoulds and Coulds first. | Both | Both | — | NFR-MAINT-03 | M2 | S | Docs | ⬜ |

## 8. Review gates
Every task's Gate column says how it is reviewed. The full rules are in [security.md](workstreams/security.md) §1.
- **Code:** the other founder approves the pull request.
- **Code + Security:** the other founder approves, the `now-security-reviewer` agent runs on the diff, and Isaac does the security review (Tolu does it when Isaac is the author).
- **Docs:** the `docs-consistency-reviewer` agent runs before the change is locked.
- **Every milestone** ends with a short joint review: the "Done when" list checked, statuses updated, the next milestone's contracts frozen.

## 9. Not in this plan
- **Later, not the beta:** sign-in with Google, Apple or email (FR-AUTH-03 to 06); venue features (FR-VEN-01 to 06); rating influence that grows over time (FR-POST-18); backups tested by restore and availability targets (NFR-REL-02, NFR-REL-03, NFR-REL-05); the hosting record for launch (NFR-PRIV-06); the accessibility pass (NFR-USE-03, APP-44); `sms-gate` and the verify-rate cut-off (BE-12, BE-13, before public sign-ups); TestFlight until the Apple fee is affordable (QA-09).
- **Deferred:** matching phone contacts (FR-SOC-09, Could), because hashed phone numbers can be reversed (system architecture §14).
- **Dropped:** FR-AUTH-11 (replaced by FR-AUTH-19).
- **Partly delivered, founders to decide (OPS-20):** NFR-SEC-21 (device and network limits after the beta), NFR-COMP-01 (iOS testers only once TestFlight is affordable). The trace check counts a requirement as delivered when any beta task names it, so read these two with this note.

## 10. Load and estimates
Sizes are ideal working days: **S** up to 1, **M** about 2–3, **L** about 4–5. They are estimates for planning order and balance, not promises. Real dates follow once T1 and T15 are answered.

<!-- load-table: generated from the task tables (`check.py --load`); refresh when tasks change -->

| Owner | M0 | M1 | M2 | M3 | M4 | Later | Total to the beta (M0–M4) |
|---|---|---|---|---|---|---|---|
| Isaac | 39.75 | 92 | 103.5 | 34.5 | 8.25 | 8 | **278** |
| Tolu | 13.75 | 93.5 | 105.5 | 15 | 3.25 | 16.5 | **231** |

**What this says** (245 tasks, counted 2026-10-15, including the 🟡 tasks for Tolu's place-review proposals):
- **About 510 ideal working days to the beta: about 280 for Isaac and 230 for Tolu.** In hours (8 per ideal day) against the capacity in T1, that is roughly 35 weeks for Isaac at about 60 hours a week and 46 weeks for Tolu at 40. Claude-assisted coding should shorten this, but by how much is unknown until M1 is measured.
- **That is far more than a quick beta** (risk R-30). The beta cut line (OPS-23) is the most important decision after M1: cut or move to Later the Shoulds and Coulds first (for example FR-POST-10, FR-SOC-08, FR-SAVE-03, FR-MAP-08, FR-SHR-02, AI search, and the place-review proposals that aren't Musts).
- **Tolu is the bottleneck,** by about 10 weeks. Moving one or two whole features from Tolu to Isaac would even it out, for example notifications (DB-44, BE-07, APP-41, SPK-08) or sharing (BE-10, APP-40, SPK-04). Isaac's 10 hours a day run to the end of November, so any move should land in work he can finish by then.
- **Isaac's M0 is heavier** (foundations are his); both are heavy in M1 and M2. Measure the real pace in M1 and rebalance by moving whole features.

## 11. Risks to this plan
- **Capacity** (T1): Isaac about 10 hours a day with no end date (Isaac, 2026-10-21; it was recorded as "to the end of November"), Tolu 40 hours a week. Both founders code with AI, so the sizes may be too high; the pace is measured on Isaac's first tasks (decision 0013).
- **The lawyer** is outside our control and sits on the critical path (section 4).
- **The M1 chain crosses owners** (section 4): a slip in the visibility rule (Isaac) or the publish step (Tolu) holds up both. Stubs (DB-17, DB-18) and the contracts reduce this; the two should sync daily during M1.
- **Spikes can change the plan:** a failed device test, map spike or SMS spike sends that part back to its decision record (0008, 0009), not into a rushed fix.
- **Scope creep** (risk R-30): anything new goes to the founders first and then into this plan as a task; nothing is built without a task ID.
