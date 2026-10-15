# Open questions

The queue of NOW questions not yet decided, mapped on 2026-10-13 and updated on 2026-10-14 after Isaac accepted decision 0006. Each has an ID, an owner and what it blocks. When one is answered, write a decision record in [decisions/](decisions/) or update the relevant document, then delete it here (keep the ID unused). Legal questions live in the [legal action list](legal/legal-action-list.md). The plan they feed is the [roadmap](roadmap.md).

**Answered and removed:**
- 2026-10-13: T6, T7 (no groups or voting, 0003), T12 (venue interviews; then money deferred, 0006), P1 (rating in two steps, 0003), P11 (share-in, cheap version, 0006), B4, B5 (0005).
- 2026-10-14 (0006 accepted): T5 (adults only), T8 (no WhatsApp concierge test any more), T10 (the beta build replaces the prototype), P2 (keep the buckets), P3 (follow; friends = both follow each other), P4 (contacts only if the user chooses), P5 (no events), P8 (Android and iOS), P9 (English), P10 (faces not hidden), B6 (NOW first, Lingora on hold). B1–B3 moved to "Later".
- 2026-10-14 (Tolu): T3 (0007 accepted), T16 (founding posters join 14 days before the beta, so no exemption from new-account half weight; 0007), E13 (Google, Apple or email one-time code, phone optional; 0006 row 20), T17 (earlier half-weight ratings count in full once the account passes, FR-POST-12; rating-burst detection flags rather than holds in the private beta, hold mode before public launch, FR-POST-17; invite groups recorded for moderators, FR-TEAM-04), P13 (one welcome screen, no slideshow; FR-AUTH-12).
- 2026-10-15 (Isaac accepted Tolu's 0010): T2 (no fixed area; seed wherever the founders and founding posters go), T4 (no freebies, a written rule: decline or pay), T13 (both founders decide the week after week 4; if they disagree, the pass marks decide), T14 (the draft pass marks are locked, with "active" defined and at least half the testers from beyond close friends; beta plan), P14 (following venues after the beta; later "follow a place"). Abuse-signal retention (NFR-PRIV-09) set to 90 days rolling under a keyed hash.
- 2026-10-15 (Isaac): E13 changed for the beta by decision 0009 (phone and SMS code only; +234 plus a founder-set allowlist of countries, Isaac's change); E3 and E4 move into the beta; E15 added.
- 2026-10-15 (Tolu): E7 (web-only staff console behind Cloudflare Access, one queue sorted by deadline, every action logged; FR-MOD-09), E12 (smoothed worth-it rate, people not posts, 90 days, saves break ties, money never moves ranking; FR-MAP-04).
- 2026-10-15 (Isaac): E2 and E6 changed: all hosting outside Supabase on AWS, the base map Protomaps on AWS instead of OpenFreeMap (a change to 0008, which is still waiting for Isaac).

## 1. Before the beta starts

- **T1. Who does what, and how many hours a week?** Building the beta (Tolu), seeding about 40 places, 20–30 interviews, recruiting, and daily moderation once it runs. Lingora is on hold, which frees time; the DPCO calls (to the 30 Nov gate) and the open ShiftOS findings still run. Owner: Isaac, Tolu. Blocks: the start date.
- **T9. Where does the participant sheet live, and who can open it?** Founders only, two-factor sign-in, a fixed deletion date (legal item 2). Owner: Isaac. Blocks: recruiting.
- **T11. Do beta testers get anything for taking part?** Paying people distorts posting and referral. Junior recommends a small thank-you only after the beta ends. Owner: Isaac. Blocks: recruiting.
- **T15. The start date.** Set once Tolu can give a build-ready date. Owner: Isaac.

## 2. Product

- **P6. Team and tastemaker posts.** Beyond the "NOW team" label: will there be ambassadors or tastemakers, are they paid, and what are their rules under the trust rule? Owner: Isaac.
- **P12. Do we use Lingora's review loop for NOW decisions** (at least three independent edge-case passes before a decision is locked)? Owner: Isaac.

## 3. Platform and engineering (before the beta)

- **E1. Tech stack and hosting region.** Proposed answer in [0008](decisions/0008-tech-stack.md) (Tolu, waiting for Isaac): Expo + Supabase in London, provisional until legal item 12. One codebase for Android and iOS, or two? Hosting outside Nigeria is a cross-border transfer under the NDPA (legal item 12). Owner: Tolu.
- **E2. Map provider and cost.** Proposed answer in [0008](decisions/0008-tech-stack.md), as changed by Isaac on 2026-10-15: MapLibre drawing a Protomaps base map hosted on AWS (S3 and CloudFront), replacing OpenFreeMap and the Mapbox fallback; not accepted until Isaac accepts 0008. The map is now the home screen (0006), so map loads happen on every open. Compare Google Maps Platform, Mapbox and self-hosted open tiles on cost per user and data use. Owner: Tolu.
- **E3. SMS sign-in provider and cost per code.** **Needed for the beta ([0009](decisions/0009-phone-sign-in.md), accepted 2026-10-15):** the provider, price per code (per country for the allowlist), sender ID, data location, delivery to every allowlisted country, and a WhatsApp or voice fallback, checked in a spike (0009 conditions 1 to 3). Owner: Tolu.
- **E4. Account recovery that survives a SIM swap.** **Needed for the beta ([0009](decisions/0009-phone-sign-in.md), accepted 2026-10-15):** FR-AUTH-18 and FR-AUTH-19 (new-device notice, fresh code before sensitive changes, recovery email or logged support check), tested with a simulated SIM swap (0009 condition 5). Owner: Tolu.
- **E15. Which countries are on the phone sign-in allowlist?** Isaac's change to [0009](decisions/0009-phone-sign-in.md): the beta accepts +234 plus a short list of countries where Nigerians commonly hold numbers (for example the UK, the US and Canada, Ghana, the UAE; to decide). Each country must be one the SMS provider delivers to at a confirmed price. **Isaac's answer (2026-10-15), waiting for Tolu:** +234, the UK (+44), and the US and Canada (+1, matched by country, never by the +1 prefix, because +1 also covers Caribbean countries often used for SMS pumping; system architecture EC-132). Ghana (+233) only if an invited tester needs it; the UAE (+971) not for now (its sender-ID rules are unchecked). More countries are added later in server settings when a real tester needs one, each after its price and delivery are confirmed (0009 conditions 1 and 2). Owner: Isaac, Tolu. Blocks: the beta (0009 condition 7).
- **E14. Recycled phone numbers.** Nigerian networks reissue numbers that go dormant, so a new holder could receive an old member's codes. How do we stop that, for example by asking for the recovery email when a long-dormant account signs in on a new device? Owner: Tolu. Blocks: phone sign-in ([0009](decisions/0009-phone-sign-in.md)). **Tolu, 2026-10-15:** after the beta, before public launch (beta accounts are new, so none can be dormant). Junior's proposal for then: a 90-day dormancy check on a new device, with the recovery email or a support check, otherwise a fresh account.
- **E5. Place data pipeline.** Proposed answer in [0008](decisions/0008-tech-stack.md): the Overture script into PostGIS, duplicates merged by name similarity and distance. Import Overture for the chosen area, merge duplicates, attribute per `data/NOTICE.md`, re-check the licence each release, and handle places users add (private until checked, 0006). Owner: Tolu. **Tolu, 2026-10-15 (in [0011](decisions/0011-adding-places-and-photo-location.md), Isaac to agree):** import Overture for all of Lagos, since 0010 seeds anywhere; a same-place prompt before a member adds a place.
- **E6. Public place pages and share previews.** Proposed host in [0008](decisions/0008-tech-stack.md), as changed by Isaac on 2026-10-15: AWS (CloudFront, with S3 and the `edge` function); the leak check stays open. What the page and the WhatsApp preview show, caching, and that nothing about the sharer or any poster's private details leaks. Owner: Tolu.
- **E8. Open source.** Parked (0002). Revisit before public release. Owner: Isaac, Tolu.
- **E9. Share-in from TikTok and Instagram.** Proposed in [0008](decisions/0008-tech-stack.md); decided only after the Android and iOS spike (condition 9). Receiving shares on Android and iOS, TikTok's official lookup only, never fetching the user's link directly (0006). Owner: Tolu.
- **E10. AI search provider and cost.** Proposed in [0008](decisions/0008-tech-stack.md): Claude Haiku 5.5, public posts only in the beta, off until the NFR-AI-01 test set passes. Billed in dollars per question. Searches only real posts on NOW; never invents a place, hours or a price (0006). Junior proposes AI search needs an account, to control cost and abuse. Owner: Tolu.
- **E11. App store accounts.** Google Play and Apple developer accounts as an organisation (needs a D-U-N-S number), and private test distribution (Play internal testing, TestFlight). Owner: Isaac. Blocks: the beta.

## 4. Operations

- **O1. Who handles held posts, reports, photo complaints and new places, and how fast?** Daily from beta day 1. Owner: Isaac, Tolu.
- **O3. Support channel** for users (an email address on a domain we control). Owner: Isaac.

## 5. Later (after the beta proves users and interactions)

- **B1. What venues pay for, and how much** (a Promoted pin or card that still shows its real rating). Owner: Isaac.
- **B2. When venue sales start.** Owner: Isaac, Tolu.
- **B3. How venues pay us** (Paystack, Flutterwave; VAT, legal item 18). Owner: Isaac.
- **P7. How a venue proves it owns its page** before it can reply. Owner: Tolu. **Tolu, 2026-10-15:** deferred until venue sales (B2).
- **P15. Mobile sellers.** A suya seller or food cart that moves around shouldn't get a permanent pin wherever someone posted (it would be wrong and would track the seller). The beta allows fixed spots only ([0011](decisions/0011-adding-places-and-photo-location.md)). How should mobile sellers work after the beta? Owner: Isaac, Tolu.
- **O2. Weekly new-openings source** for team posts (curator lists as leads only). Owner: Isaac.
