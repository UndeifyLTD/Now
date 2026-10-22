# NOW

NOW is a social map of places, starting in Lagos. People post about places they've been (real photos, their own words, Worth it / Mid / No, and optionally what they spent per head), follow each other by username, and open a map of public pins showing where people actually go. Venues will pay for labelled visibility, never for the verdict.

**Status:** design, moving to the build of a private beta, as of 2026-10-14. No product code yet. Private repo.

## Start here
`docs/roadmap.md` is the master plan and progress tracker: what is happening now, what comes next and who owns it. Everything still undecided is in `docs/open-questions.md`, and every legal item is in `docs/legal/legal-action-list.md`. Every requirement is tracked in `docs/requirements/srs.md` and every risk in `docs/requirements/risk-register.md`. `docs/document-register.md` lists every project document, who may change it (Isaac, Tolu or Junior only) and when the planned ones are due. Engineering rules are in `CONTRIBUTING.md`.

## Read in this order
1. `docs/decisions/0006-now-as-a-social-map.md`: **what NOW is now.** Proposed by Tolu, accepted by Isaac on 2026-10-14. Where it conflicts with earlier decisions, it wins.
2. `docs/product/user-walkthrough.md`: the app from install to everyday use.
3. `docs/product/following-and-friends.md`: follows, friends, who sees what, and the tests the build must pass.
4. `docs/validation/beta-plan.md`: the 4-week private beta (accepted; pass marks locked 2026-10-15 by 0010).
5. `docs/decisions/0002-content-trust-rule-and-launch-zone.md`: the trust rule, one area first, safety and privacy rules. Accepted as amended by 0006.
6. `docs/decisions/0004-rating-rules-and-venue-complaints.md`: how raters stay safe; venue complaints with no opt-out. Accepted as amended by 0006.
7. `docs/decisions/0003-home-screen.md`: the home-screen options and anti-gaming rules. Decided by 0006.
8. `docs/decisions/0005-working-name-and-public-copy.md`: "NOW" is a working name; the public line.
9. `docs/decisions/0001-drop-life-focus-on-now.md`: why NOW and not LIFE.
10. `docs/decisions/0007-low-cost-seeding.md`: filling the map for little money. Proposed by Isaac, accepted by Tolu on 2026-10-14.
11. `docs/decisions/0008-tech-stack.md`: the tech stack for the beta. Proposed by Tolu, accepted with conditions by Isaac on 2026-10-15 (AWS hosting; AI search as a filter picker).
12. `docs/decisions/0009-phone-sign-in.md`: phone number and SMS code sign-in for the beta; exploring needs no account. Proposed by Tolu, accepted by Isaac on 2026-10-15 with foreign numbers from a founder-set allowlist; amends 0006 row 20.
13. `docs/decisions/0010-post-timer-seeding-and-spend-caps.md`: post timer, seeding without a focus area, spend caps only on SMS and AI, and Tolu's answers to shared questions. Proposed by Tolu, accepted by Isaac on 2026-10-15.
14. `docs/decisions/0011-adding-places-and-photo-location.md`: adding places (a same-place prompt), the photo-location check on the phone, fixed spots only in the beta, all-Lagos place data. Proposed by Tolu, accepted with conditions by Isaac on 2026-10-15.
15. `docs/decisions/0012-beta-sign-in-codes-through-verifynow.md`: beta sign-in codes through VerifyNow until Undeify Ltd is registered. Accepted by Isaac on 2026-10-17; its pre-tester conditions still apply.
16. `docs/decisions/0013-beta-cut-line-and-measure-first.md`: the beta cut line, the rebalance, and measure-first rules. Proposed by Isaac on 2026-10-21; waiting for Tolu.
17. `docs/decisions/0014-base-map-from-openfreemap.md`: base map tiles from OpenFreeMap through our own style file; Protomaps on AWS as the measured fallback. Proposed by Isaac on 2026-10-22; waiting for Tolu.
18. `docs/research/2026-10-13-concept-research.md`: the full background check.
19. `docs/research/2026-10-13-tolu-brief-review.md`: Junior's review of Tolu's brief (filed in `docs/research/external/`); its "Kona" screenshots are Corner's.
20. `docs/validation/test-plan.md`: the WhatsApp concierge test, superseded by the beta. History only.

## Code
The monorepo layout is in system architecture §12; each folder's README names the task that fills it. Built on 2026-10-16 (FND-06); only placeholders so far.
- **One-time setup:** Node 24 and pnpm. Install pnpm with `npm install -g pnpm@12.8.2`, or `corepack enable pnpm` from an administrator shell. The repo pins the exact pnpm version itself.
- **Install and check:** `pnpm install`, then `pnpm check` (lint, format and type checks across every workspace).
- **Supply-chain guards** (`pnpm-workspace.yaml`): no package version younger than 7 days; no dependency install scripts unless reviewed and listed; exact versions only.

## Data
`data/overture-lekki-vi-places-2026-09-23.1.csv` lists 8,679 places in VI, Oniru, Lekki Phase 1 and part of Ikoyi, about 691 of them food and drink. It comes from Overture Maps. Licence and attribution are in `data/NOTICE.md`.
- **Coverage:** 16 of 18 well-known venues are in it, but only 2 of the 14 new late-2025 openings.
- **Rebuild it:** `pip install duckdb`, then `python scripts/overture_places.py`.

## Open items
The full list is in `docs/open-questions.md` and the roadmap's "Start here". The top three:
- **Tolu:** the tech stack is accepted (decision 0008, 2026-10-15); next the week-1 spike and the review of the AWS parts (0008 conditions 1, 4, 9, 12).
- **Both founders:** backups in a separate AWS account (E16); the system architecture and the phone allowlist (E15) were agreed on 2026-10-15.
- **Isaac:** recruiting founding posters at least 14 days before the beta, then the start date once the build date is known.
