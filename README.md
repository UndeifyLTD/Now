# NOW

NOW is a place-discovery app for Gen Z in Lagos: "the influencer that doesn't lie". It shows real photos, real prices per head and honest verdicts from real visitors. Friends can see where each other went. Vendors pay for labelled visibility, never for the verdict.

**Status:** research and design, as of 2026-10-13. No product code yet. Private repo.

## Read in this order
1. `docs/decisions/0001-drop-life-focus-on-now.md`: why NOW and not LIFE. Proposed, waiting for Tolu.
2. `docs/decisions/0002-content-trust-rule-and-launch-zone.md`: how content is made, the trust rule, Lekki/VI first, and safety defaults. Proposed, waiting for Tolu.
3. `docs/decisions/0003-home-screen.md`: **open, for Tolu to decide.** Options A–D and the Lagos Gen Z brainstorm. Junior recommends D, the "Tonight / This weekend" deck.
4. `docs/validation/test-plan.md`: the 2-week concierge test, then WhatsApp vs prototype, with six measures and pass marks to lock before starting.
5. `docs/research/2026-10-13-concept-research.md`: the full background check. It covers competitors, demand, Nigeria, failed products, open source, security and law, scoring, validation tests, and what we didn't verify.
6. `docs/research/2026-10-13-tolu-brief-review.md`: Junior's review of Tolu's social discovery brief (filed in `docs/research/external/2026-10-13-tolu-social-discovery-brief/`): what we adopt, what conflicts with 0002 and 0003, and why its "Kona" screenshots are Corner's.

## Data
`data/overture-lekki-vi-places-2026-09-23.1.csv` lists 8,679 places in VI, Oniru, Lekki Phase 1 and part of Ikoyi, about 691 of them food and drink. It comes from Overture Maps. Licence and attribution are in `data/NOTICE.md`.
- **Coverage:** 16 of 18 well-known venues are in it, but only 2 of the 14 new late-2025 openings.
- **Rebuild it:** `pip install duckdb`, then `python scripts/overture_places.py`.

## Open items
- **Tolu:** accept or challenge 0001 and 0002 (including the new section 6), and decide 0003, saying whether your social discovery brief is your answer.
- **Isaac:** set the start date for the 2-week concierge test in Lekki/VI (research report, section 7). Junior recommends after the DPCO gate on 30 Nov.
- **Before any code:**
  - Choose the tech stack.
  - Price SMS sign-in codes.
  - Do a data protection impact assessment (DPIA), required for location data under Nigeria's data protection law (NDPA).
  - Revisit open-sourcing (see 0002, "Parked").
