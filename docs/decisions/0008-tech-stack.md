# 0008: Tech stack for the private beta

> **Changed by [0009](0009-phone-sign-in.md)** (accepted by Isaac on 2026-10-15): "no SMS in the beta" is replaced by phone and SMS code sign-in through Supabase's Send SMS hook (+234 and a founder-set allowlist of countries); Resend is used only for optional recovery emails; conditions 6 and 11 are replaced by 0009's conditions. The text below is folded in when Isaac decides this record.

> **Changed by Isaac on 2026-10-15** (before accepting this record): all hosting outside Supabase moves to AWS. The base map is Protomaps hosted on AWS (S3 and CloudFront) instead of OpenFreeMap tiles, with no Mapbox fallback; public place pages move from Cloudflare Pages to AWS; photos, guest reads and backups are on AWS too ([system architecture](../engineering/system-architecture.md) v5, AD-30, section 15 A.9). MapLibre stays: it is the open-source code that draws the map in the app. Cloudflare Access for the admin console (FR-MOD-09) and Turnstile (a free bot check) stay on Cloudflare (Isaac, 2026-10-15). The text below is folded in when Isaac decides this record; the Jev question is settled by the AI search change below. **Tolu agreed to this change on 2026-10-15.**

> **AI search design changed by Isaac on 2026-10-15** (Tolu to agree): the AI picks filters from a fixed menu and Postgres finds the results ([system architecture](../engineering/system-architecture.md) AD-08, section 4.7). Anthropic receives the question only, never post text, so prompt injection from posts can't happen. This replaces "the model returns place and post IDs" in "Rules that come with it" and "public posts go to Anthropic" in "Cost and risk" (NFR-AI-04, NFR-SEC-15 reworded). Public posts only in the beta (NFR-AI-03) and the release gate are unchanged. The provider stays Claude Haiku 5.5; Jev is not used now (AD-09), which settles the Jev question.

**Status:** Proposed by Tolu on 2026-10-14, with Junior. Waiting for Isaac to accept or challenge it. Once Isaac accepts, the status becomes **Accepted with conditions**: the architectural direction below is settled, and each condition in "Conditions" must be met (tested, checked or reviewed) before the part it covers ships to testers. Nothing here has been built or measured yet.

## Decision
Build the beta as one Expo (React Native) app in TypeScript for Android and iOS, on Supabase (Postgres with PostGIS and Row Level Security) hosted in London, with MapLibre maps on OpenFreeMap tiles, Google, Apple and email sign-in with no SMS in the beta, Overture place data, small public place pages on Cloudflare Pages, share-in through Expo's share extension and TikTok's official oEmbed endpoint, and AI search on Claude Haiku 5.5 behind a hard release gate.

## Context
The beta is a real app (0006), so the stack comes first. It must enforce who sees what on the server (NFR-SEC-01), run on 3–4 GB Android phones (NFR-COMP-02), use little data (NFR-PERF-05) and stay cheap (NFR-COST-01, 02). Isaac and Tolu already ship TypeScript, Expo and Supabase on other projects. Research by Junior on 2026-10-14, reviewed by Tolu with an outside review; prices are from third-party 2026 guides unless marked official, and are planning figures, not quotes.
- Supabase has no Africa region; London (`eu-west-2`) is listed (official regions page, checked 2026-10-14).
- OpenFreeMap: commercial use allowed, no limit on map views, no SLA; bulk offline downloads capped at 3,000 tiles or 50 MB (openfreemap.org, checked 2026-10-14).
- Google's native mobile maps are free and unlimited (official billing docs), but its base map shows Google's own places and ratings under ours.
- Mapbox mobile: 25,000 monthly active users free, then about $4 per 1,000 (third-party, unverified).
- Claude Haiku 5.5: $0.10 per million input tokens, $0.50 per million output (Anthropic model table, cached 2026-10-06).
- Supabase Pro: about $25 a month with 100,000 monthly users and 100 GB file storage (third-party, unverified).
- Nigerian OTP texts: about ₦6.50–10 each (vendor pages, 2025; unverified for 2026).
- Apple requires apps built with Xcode 26 from 28 April 2026; Expo recommends SDK 54 or later (Expo blog, April 2026).

## Options considered
- **Expo (React Native) + TypeScript: chosen.** One codebase, skills the team already has. **Flutter: rejected** for now: slightly faster cold starts in vendor benchmarks and 4–8 MB bigger apps, no solid low-end-phone evidence; not worth relearning unless the week-1 device test shows a problem.
- **Supabase (Postgres, PostGIS, RLS, Auth, Storage): chosen.** Audiences, friends, saved lists, private accounts and blocks become database rules the app cannot bypass; PostGIS for nearby pins. **Firebase: rejected:** weaker fit for complex permission rules and location queries.
- **London region: chosen, provisional** until the lawyer answers legal item 12. Choosing a region is a data-location decision, not proof of NDPA compliance.
- **MapLibre + OpenFreeMap: chosen.** **Google Maps: rejected** as the map layer (its own places and ratings compete with ours on our home screen). **Mapbox: the paid fallback.** **A self-hosted map backup: deferred:** a map file is not a working backup without styles, fonts, icons and switch-over logic; revisit before a wider launch.
- **Sign-in by Google, Apple and email code, no SMS in the beta: chosen** (E13). Phone sign-in later through Supabase's Send SMS hook and a Nigerian provider such as Termii.
- **Email codes through Resend: chosen,** after the delivery checks below. Supabase's built-in email is not for real customers (the ShiftOS launch blocker).
- **Public place pages on Cloudflare Pages: chosen** (free for commercial use). **Vercel's free plan: rejected** (not for commercial use).
- **Share-in: Expo's share extension (`expo-sharing`, or `expo-share-intent`) and TikTok's official oEmbed endpoint: chosen,** after the spike below. If TikTok's lookup does not resolve a short link (`vm.tiktok.com`) itself, the link is rejected and the member picks the place; our server never resolves the redirect (NFR-SEC-05). Instagram: nothing is fetched; the member picks the place.
- **AI search on Claude Haiku 5.5: chosen,** behind the gate below. About 3,000 tokens in and 300 out per question is about $0.00045; 300 testers asking 3 a day is about $12–15 a month (estimate).

## Rules that come with it
- **AI search release gate (keeps decision 0006 as agreed).** Build filters and full-text search first. AI search stays switched off until the NFR-AI-01 test set passes; if it fails, the beta launches without AI search. The test is never weakened to meet a date (NFR-AI-05).
- **AI search design.** In the beta it searches public posts only (NFR-AI-03). The model returns place and post IDs only; the server checks every ID against what was retrieved and shows names, prices, links and other facts from the database, never from the model's text (NFR-AI-04). The Anthropic key stays on the server.
- **Map outage must not break discovery.** NOW's places and coordinates stay independent of the map provider; when tiles fail, the list view (FR-MAP-09) still works (NFR-REL-06).
- **Separate environments.** Separate staging and production Supabase projects; production credentials never in test or development configuration; automated access-control tests written with each RLS rule (NFR-SEC-20, NFR-SEC-02).
- **Data flows are documented.** OpenFreeMap (map tiles), Cloudflare (public pages), Anthropic (AI search) and Resend (sign-in emails) are recorded in the data map with what each receives, and in legal items 12 and 24.
- **Planning budget about $50 a month** with spending alerts on every paid service from day 1 (NFR-COST-02). Actual costs may differ.
- **Minimum OS versions** are set at project setup from the chosen Expo SDK and MapLibre (MapLibre React Native needs Android 6.0 or later; the Expo SDK default may be higher), never from this record alone (NFR-COMP-03).

## Conditions (to be met before the part ships to testers)
| # | Part | Condition | Owner |
|---|---|---|---|
| 1 | Expo + TypeScript | Week-1 test on a real Tecno or Infinix phone: map, scrolling compressed photos, opening place pages, navigation | Tolu |
| 2 | Supabase + PostGIS + RLS | Access-control tests call the API directly as other users and fail to read what they shouldn't (NFR-SEC-02) | Tolu |
| 3 | London region | Lawyer reviews the data flows and transfer basis before real tester data (legal items 12, 24) | Isaac |
| 4 | MapLibre + OpenFreeMap | Tile-failure test: the app stays usable through the list view. **Coverage check** (added by Isaac, 2026-10-15): in 3–4 Lagos streets the team knows, compare the base map with Google Maps at zoom 14–18 on the week-1 phone, and log each gap as one of: missing from the data, in the data but hidden by the style, wrong or outdated shape, missing NOW place information, or slow drawing. Style fixes only for "hidden by the style". If building outlines are thin, test Overture's building data (OpenStreetMap plus machine-traced outlines) on the same streets before deciding to build our own map file. OpenStreetMap features never go into the `places` table (share-alike licence). | Tolu |
| 5 | Self-hosted map backup | Deferred; revisit before a wider launch | Tolu |
| 6 | Google, Apple, email sign-in; no SMS | Rate limits on email codes (NFR-SEC-06); account recovery without a phone works | Tolu |
| 7 | Overture data + duplicates | Duplicate-merge checked on the chosen area; attribution shown (NFR-LEG-01) | Tolu |
| 8 | Public place pages | Nothing about the sharer or private posts leaks (E6) | Tolu |
| 9 | Share-in | Spike on Android and iOS: app open and closed, shortened or redirected links, unsupported links rejected safely, manual place pick when extraction fails; the server never follows a member's URL (NFR-SEC-05) | Tolu |
| 10 | AI search | The release gate above | Tolu |
| 11 | Resend | Free-tier limits and price confirmed; sender domain set up; real sign-ups delivered to the email providers Nigerian testers use | Tolu |

## Open
- Minimum Android and iOS versions (NFR-COMP-03), at project setup. Owner: Tolu.
- Exact current prices for Supabase, Resend and the Apple and Google developer accounts (E11, Isaac), checked before paying.
- Retention for abuse-detection signals (NFR-PRIV-09). Owner: Isaac, Tolu.

## Cost and risk
- About $50 a month planning budget, plus app store fees. Images may cost more than AI search: compress on the phone (NFR-PERF-03), small thumbnails, lazy loading, no autoplay.
- OpenFreeMap has no SLA; the list view and Mapbox are the fallbacks.
- Every map load sends the member's IP address and the area viewed to OpenFreeMap; public page views do the same to Cloudflare; AI questions and public posts go to Anthropic; members' email addresses and sign-in codes go to Resend. All four are recorded in the data map.
- Lock-in: Supabase is Postgres underneath, so data and SQL can move. Risks: R-04 (access-control leaks), R-18 (dollar-billed services).

## Revisit when
- The week-1 device test fails on a low-end Android phone.
- OpenFreeMap becomes unreliable or changes its terms.
- The lawyer advises against hosting outside Nigeria.
- AI search fails its test set (it is then switched off, not rewritten in a hurry).
