# 0007: Low-cost seeding

> **Amended by [0010](0010-post-timer-seeding-and-spend-caps.md)** (proposed by Tolu, accepted by Isaac on 2026-10-15): point 6 (a smaller area) is replaced by seeding wherever the founders and founding posters go, with no focus area; posts also use a member-set timer instead of a fixed hour (no live location). The other points stand.

**Status:** Accepted. Proposed by Isaac on 2026-10-14, with Junior; accepted by Tolu on 2026-10-14, with the T16 answer below. Answers open question T3 (seed budget).

## Decision
Fill the beta map with honest posts for little money, by combining:
1. **Option C:** the founders post places they visit in their normal social life, choosing new places where they can.
2. **Past visits:** posts about visits from the last 3 months are allowed. They show "visited [month]" instead of the posting date. Nobody pays again for a visit that already happened.
3. **Founding posters:** 5–10 friends of the founders join **at least 14 days before the beta opens** and each post 3–5 past visits. They are **left out of every beta measure**, like team accounts, so the testers' own posting stays a clean measure.
4. **One-drink visits:** visit a place for a drink or coffee (about ₦3–5k), post photos and the vibe; price per head is optional.
5. **Free or cheap outing spots:** beaches, parks, galleries, markets, football pitches, street food.
6. **A smaller area, packed densely:** for example Lekki Phase 1 only, so 20–40 posts feel full instead of thin.

Expected result: about **40–80 posts for roughly ₦30–80k**, mostly transport and drinks (Junior's estimate, not a quote).

## Context
Paying for 40 full visits was estimated at ₦600k–1M (open question T3). Money is tight, and an empty map is NOW's biggest risk (risk R-01). Isaac chose the low-cost route and asked for workarounds; he can ask friends to help but won't count on them.

## Options considered
- **A. 40 paid visits (₦600k–1M): rejected** on cost.
- **B. 20 paid visits plus free spots (₦300–500k): rejected** on cost.
- **C plus the workarounds above: chosen.**
- **Copying Google Maps photos or reviews: rejected:** against Google's terms and others' copyright.
- **Venues hosting the team: rejected:** free food breaks the trust rule (0002).
- **Reposting food bloggers' content: rejected:** many are paid by venues, and it needs their permission.

## Rules that come with it
- Past-visit posts: last 3 months only; "visited [month]" shown; the same writing, photo and no-freebies rules as the [seeding guide](../operations/seeding-guide.md).
- Founding posters agree to the community rules and the participant notice, post under their own usernames (not the "NOW team" label), and are excluded from the beta measures ([analytics plan](../engineering/analytics-plan.md) §4).
- Nobody is paid to post. Testers get no material reward either (T11, Isaac 2026-10-15).

## New-account weighting (T16, decided by Tolu 2026-10-14)
- Ratings from accounts under 14 days old count half (FR-POST-12). Founding posters join at least 14 days before the beta opens, so they pass that period before day 1 and their ratings count in full, with **no exemption in the code**. Rejected: exempting invited accounts, because a switch that bypasses anti-gaming is what a fake-rating ring or an insider would abuse. Fallback if recruiting runs late: accept the half weight.
- Ratings a founding poster made while under 14 days old count in full once the account passes (T17, FR-POST-12). In the private beta, rating-burst detection flags rather than hides, so recruited groups stay visible while moderators check them (FR-POST-17, FR-TEAM-04).

## Open
- The exact area (open question T2).

## Cost and risk
- Few friends may help; the founders' own outings and free spots still carry the plan.
- Past visits can be out of date; the 3-month limit and the visible "visited [month]" keep that honest.

## Revisit when
- Fewer than 30 seeded posts exist two weeks before the beta.
- Founding posters can't be recruited 14 days before the beta.
