# NOW

NOW is a place-discovery app for Gen Z in Lagos: "the influencer that doesn't lie". It shows real photos, real prices per head and honest verdicts from real visitors. Friends can see where each other went. Vendors pay for labelled visibility, never for the verdict.

**Status:** research and design, as of 2026-10-13. No product code yet. Private repo.

## Start here
`docs/roadmap.md` is the master plan and progress tracker: what is happening now, what comes next and who owns it. Everything still undecided is in `docs/open-questions.md`, and every legal item is in `docs/legal/legal-action-list.md`.

## Read in this order
1. `docs/decisions/0001-drop-life-focus-on-now.md`: why NOW and not LIFE. Proposed, waiting for Tolu.
2. `docs/decisions/0002-content-trust-rule-and-launch-zone.md`: how content is made, the trust rule, Lekki/VI first, and safety defaults. Proposed, waiting for Tolu.
3. `docs/decisions/0003-home-screen.md`: **open, for Tolu to decide.** Options A–D and the Lagos Gen Z brainstorm. Junior recommends D, the "Tonight / This weekend" deck.
4. `docs/decisions/0004-rating-rules-and-venue-complaints.md`: how ratings stay public while raters stay safe; venue complaints with no opt-out. Proposed, waiting for Tolu.
5. `docs/decisions/0005-working-name-and-public-copy.md`: "NOW" is a working name; the public line. Proposed, waiting for Tolu.
6. `docs/decisions/0006-now-as-a-social-map.md`: **Tolu's proposal**: NOW as a social map (posts, follows, public pins), with the first-open walkthrough. Waiting for Isaac.
7. `docs/validation/beta-plan.md`: the private beta Tolu proposes instead of the concierge test.
8. `docs/validation/test-plan.md`: the 2-week concierge test, then 2 weeks on a prototype, with six measures, pass marks and 10 venue interviews.
9. `docs/research/2026-10-13-concept-research.md`: the full background check. It covers competitors, demand, Nigeria, failed products, open source, security and law, scoring, validation tests, and what we didn't verify.
10. `docs/research/2026-10-13-tolu-brief-review.md`: Junior's review of Tolu's social discovery brief (filed in `docs/research/external/2026-10-13-tolu-social-discovery-brief/`): what we adopt, what conflicts with 0002 and 0003, and why its "Kona" screenshots are Corner's.

## Data
`data/overture-lekki-vi-places-2026-09-23.1.csv` lists 8,679 places in VI, Oniru, Lekki Phase 1 and part of Ikoyi, about 691 of them food and drink. It comes from Overture Maps. Licence and attribution are in `data/NOTICE.md`.
- **Coverage:** 16 of 18 well-known venues are in it, but only 2 of the 14 new late-2025 openings.
- **Rebuild it:** `pip install duckdb`, then `python scripts/overture_places.py`.

## Open items
The full list is in `docs/open-questions.md` and the roadmap's "Start here". The top three:
- **Tolu:** accept or challenge 0001, 0002 (including section 6), 0004, 0005 and the changed pass marks, and decide 0003, saying whether your social discovery brief is your answer.
- **Isaac:** answer the "before day 1" questions T1–T3 (capacity, zone, seed budget), then set the start date for the concierge test. Junior recommends after the DPCO gate on 30 Nov.
- **Before any code:** the test must say "continue"; then the stack, SMS costs, the DPIA and open-sourcing (roadmap Track D).
