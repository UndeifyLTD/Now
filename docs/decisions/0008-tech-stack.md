# 0008: Tech stack for the private beta

> **Amended by [0014](0014-base-map-from-openfreemap.md)** (proposed by Isaac on 2026-10-22, **not in force until Tolu accepts**): base map tiles from OpenFreeMap through our own style file, with Protomaps on AWS kept as a measured fallback. Until Tolu accepts, the base map below stands.

**Status:** Accepted with conditions. Proposed by Tolu on 2026-10-14, with Junior; **accepted by Isaac on 2026-10-15** with three changes folded into the text below:
- **Decision [0009](0009-phone-sign-in.md)** (accepted 2026-10-15): phone and SMS code sign-in through Supabase's Send SMS hook replaces "Google, Apple and email sign-in, no SMS in the beta"; Resend sends only optional recovery emails; 0009's conditions replace conditions 6 and 11 below.
- **AWS for all hosting outside Supabase** (Isaac, 2026-10-15; **Tolu agreed on 2026-10-15**): the base map is Protomaps hosted on AWS instead of OpenFreeMap tiles, with no Mapbox fallback; photos, guest reads, public place pages and backups are on AWS instead of Cloudflare ([system architecture](../engineering/system-architecture.md) AD-30, section 15 A.9). Cloudflare Access (admin console, FR-MOD-09) and Turnstile (a free bot check) stay on Cloudflare.
- **AI search as a filter picker** (Isaac, 2026-10-15; **Tolu agreed on 2026-10-15**): the AI picks filters from a fixed menu and the database finds the results; Anthropic receives the question only, never post text (system architecture AD-08). Claude Haiku 5.5 stays; Jev is not used now (AD-09).

The architectural direction below is settled. Each condition in "Conditions" must be met (tested, checked or reviewed) before the part it covers ships to testers. Nothing here has been built or measured yet. The [system architecture](../engineering/system-architecture.md) is a separate document and is not accepted by this record.

## Decision
Build the beta as one Expo (React Native) app in TypeScript for Android and iOS, on Supabase (Postgres with PostGIS and Row Level Security) hosted in London, with MapLibre drawing a Protomaps base map hosted on AWS (stored in S3 in London; CloudFront serves it from edge sites worldwide), phone and SMS code sign-in (0009), Overture place data, photos, guest reads, public place pages and backups on AWS, share-in through Expo's share extension and TikTok's official oEmbed endpoint, and AI search on Claude Haiku 5.5 as a filter picker behind a hard release gate.

## Context
The beta is a real app (0006), so the stack comes first. It must enforce who sees what on the server (NFR-SEC-01), run on 3–4 GB Android phones (NFR-COMP-02), use little data (NFR-PERF-05) and stay cheap (NFR-COST-01, 02). Isaac and Tolu already ship TypeScript, Expo and Supabase on other projects. Research by Junior on 2026-10-14, reviewed by Tolu with an outside review; prices are from third-party 2026 guides unless marked official, and are planning figures, not quotes.
- Supabase has no Africa region; London (`eu-west-2`) is listed (official regions page, checked 2026-10-14).
- OpenFreeMap (the original proposal): commercial use allowed, no limit on map views, no SLA (openfreemap.org, checked 2026-10-14). Replaced by Protomaps on AWS so the map runs on infrastructure we control.
- Google's native mobile maps are free and unlimited (official billing docs), but its base map shows Google's own places and ratings under ours.
- Claude Haiku 5.5: $0.10 per million input tokens, $0.50 per million output (Anthropic model table, cached 2026-10-06).
- Supabase Pro: about $25 a month with 100,000 monthly users and 100 GB file storage (third-party, unverified).
- Nigerian OTP texts: about ₦6.50–10 each (vendor pages, 2025; unverified for 2026).
- Apple requires apps built with Xcode 26 from 28 April 2026; Expo recommends SDK 54 or later (Expo blog, April 2026).

## Options considered
- **Expo (React Native) + TypeScript: chosen.** One codebase, skills the team already has. **Flutter: rejected** for now: slightly faster cold starts in vendor benchmarks and 4–8 MB bigger apps, no solid low-end-phone evidence; not worth relearning unless the week-1 device test shows a problem.
- **Supabase (Postgres, PostGIS, RLS, Auth): chosen.** Audiences, friends, saved lists, private accounts and blocks become database rules the app cannot bypass; PostGIS for nearby pins. **Firebase: rejected:** weaker fit for complex permission rules and location queries.
- **London region: chosen, provisional** until the lawyer answers legal item 12. Choosing a region is a data-location decision, not proof of NDPA compliance.
- **MapLibre + Protomaps on AWS: chosen** (Isaac's change). **OpenFreeMap: replaced** (no SLA, someone else's servers). **Google Maps: rejected** as the map layer (its own places and ratings compete with ours on our home screen). **Mapbox: dropped** as a fallback; the list view is the fallback (NFR-REL-06).
- **Phone and SMS code sign-in: chosen by 0009**, replacing Google, Apple and email codes for the beta.
- **Resend for optional recovery emails only** (0009).
- **AWS for photos, guest reads, public pages and backups: chosen** (Isaac's change), replacing Cloudflare R2, Images and Pages. **Vercel's free plan: rejected** (not for commercial use).
- **Share-in: Expo's share extension (`expo-sharing`, or `expo-share-intent`) and TikTok's official oEmbed endpoint: chosen,** after the spike below. If TikTok's lookup does not resolve a short link (`vm.tiktok.com`) itself, the link is rejected and the member picks the place; our server never resolves the redirect (NFR-SEC-05). Instagram: nothing is fetched; the member picks the place.
- **AI search on Claude Haiku 5.5 as a filter picker: chosen,** behind the gate below. **The AI reading candidate posts and picking IDs** (the original proposal): replaced (Isaac's change), because post text would go to a US vendor and posts could inject instructions. **Jev: not now;** revisit when generally available with a data processing agreement (AD-09). A new question costs about $0.00015; under $1 a month for 60 testers (estimate).

## Rules that come with it
- **AI search release gate (keeps decision 0006 as agreed).** Build filters and full-text search first. AI search stays switched off until the NFR-AI-01 test set passes; if it fails, the beta launches without AI search. The test is never weakened to meet a date (NFR-AI-05).
- **AI search design.** In the beta it searches public posts only (NFR-AI-03). The AI receives the question only and returns filters from a fixed menu; the server drops anything off the menu, runs the search in the database as the member, and shows names, prices, links and other facts from the database, never the model's text (NFR-AI-04, NFR-SEC-15). The Anthropic key stays on the server.
- **Map outage must not break discovery.** NOW's places and coordinates stay independent of the map; when tiles fail, the list view (FR-MAP-09) still works (NFR-REL-06).
- **Separate environments.** Separate staging and production Supabase projects and AWS accounts; production credentials never in test or development configuration; automated access-control tests written with each RLS rule (NFR-SEC-20, NFR-SEC-02).
- **Data flows are documented.** Amazon Web Services (map, photos, public pages, backups), Cloudflare (Access and Turnstile), Anthropic (AI search), Resend (recovery emails) and the SMS provider (0009) are recorded in the data map with what each receives, and in legal items 12 and 24.
- **Planning budget about $50 a month** with spending alerts on every paid service from day 1, and hard caps on SMS codes and AI search (0010, NFR-COST-02). Actual costs may differ.
- **Minimum OS versions** are set at project setup from the chosen Expo SDK and MapLibre (MapLibre React Native needs Android 6.0 or later; the Expo SDK default may be higher), never from this record alone (NFR-COMP-03).

## Conditions (to be met before the part ships to testers)
| # | Part | Condition | Owner |
|---|---|---|---|
| 1 | Expo + TypeScript | Week-1 test on a real Tecno or Infinix phone: map, scrolling compressed photos, opening place pages, navigation | Tolu |
| 2 | Supabase + PostGIS + RLS | Access-control tests call the API directly as other users and fail to read what they shouldn't (NFR-SEC-02) | Tolu |
| 3 | London region (Supabase and AWS) | Lawyer reviews the data flows and transfer basis before real tester data (legal items 12, 24) | Isaac |
| 4 | MapLibre + Protomaps on AWS | Tile-failure test: the app stays usable through the list view. Spike checks: tile caching on Android and iOS through the `tiles` function (EC-123), what the CloudFront flat-rate plan covers (EC-124), Nigerian carriers reaching the nearest edge (EC-68). **Coverage check** (added by Isaac, 2026-10-15): in 3–4 Lagos streets the team knows, compare the base map with Google Maps at zoom 14–18 on the week-1 phone, and log each gap as one of: missing from the data, in the data but hidden by the style, wrong or outdated shape, missing NOW place information, or slow drawing. Style fixes only for "hidden by the style". If building outlines are thin, test Overture's building data (OpenStreetMap plus machine-traced outlines) on the same streets before deciding to build our own map file. OpenStreetMap features never go into the `places` table (share-alike licence). | Tolu |
| 5 | ~~Self-hosted map backup~~ | Dropped: the base map is now self-hosted on AWS (condition 4); the list view is the fallback | — |
| 6 | ~~Google, Apple, email sign-in; no SMS~~ | Replaced by 0009's conditions | — |
| 7 | Overture data + duplicates | Duplicate-merge checked on the imported area; attribution shown (NFR-LEG-01) | Tolu |
| 8 | Public place pages on AWS | Nothing about the sharer or private posts leaks (E6) | Tolu |
| 9 | Share-in | Spike on Android and iOS: app open and closed, shortened or redirected links, unsupported links rejected safely, manual place pick when extraction fails; the server never follows a member's URL (NFR-SEC-05) | Tolu |
| 10 | AI search | The release gate above, including a test that output off the filter menu is dropped | Tolu |
| 11 | ~~Resend~~ | Replaced by 0009's conditions | — |
| 12 | AWS parts (added by Isaac on acceptance, 2026-10-15) | One review pass of the AWS parts of the system architecture (v5: photos, map tiles, guest reads, public pages, backups) before they are built; the earlier three passes covered the Cloudflare version only. **Done 2026-10-15** (pass 4, by Junior, not independent: 7 findings, all fixed in the text; system architecture Appendix C). The spike checks in condition 4 remain | Tolu, with Junior |

## Open
- Minimum Android and iOS versions (NFR-COMP-03), at project setup. Owner: Tolu.
- Exact current prices for Supabase, AWS, Resend and the Apple and Google developer accounts (E11, Isaac), checked before paying.
- ~~The known-image (CSAM) check lost with Cloudflare.~~ **Decided by both founders on 2026-10-15:** reports in the invite-only beta; a hash-matching service (PhotoDNA or Arachnid Shield) checks every upload before sign-ups open beyond invites; apply now, since vetting can take weeks (system architecture EC-49, section 15 A.9). Owner: Isaac, Tolu.

## Cost and risk
- About $50 a month planning budget, plus app store fees; the system architecture estimates about $26–41 a month for the beta before SMS (section 10). Images may cost more than AI search: compress on the phone (NFR-PERF-03), small thumbnails, lazy loading, no autoplay.
- The map has no outside SLA now; we run it. The list view is the fallback.
- Every map load, photo and public page view sends the viewer's IP address and what they viewed to AWS CloudFront; AI questions go to Anthropic (no posts); phone numbers and codes go to the SMS provider; recovery email addresses and codes go to Resend. All are recorded in the data map.
- Lock-in: Supabase is Postgres underneath, so data and SQL can move. Risks: R-04 (access-control leaks), R-18 (dollar-billed services).

## Revisit when
- The week-1 device test fails on a low-end Android phone.
- The Protomaps map on AWS proves unreliable, slow in Lagos or too costly.
- The lawyer advises against hosting outside Nigeria.
- AI search fails its test set (it is then switched off, not rewritten in a hurry).
