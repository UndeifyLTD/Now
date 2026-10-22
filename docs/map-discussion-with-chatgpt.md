# Map Discussion with ChatGPT

> Living record of discussions about NOW's map, place discovery, AI search, recommendations, verification, and performance. Keep this document updated as we discuss the product so decisions and open questions are not lost.
>
> **Status:** Working notes. Proposals are not final decisions unless explicitly accepted. When a proposal becomes a formal decision, update the relevant canonical decision/workstream document too.

## 1. Product goal

NOW is more than a map with pins: the map is the main interface to a trustworthy, personalized place-discovery engine. Users should discover real places that fit their location or selected area, budget, vibe, previous experiences, and social preferences. Recommendations must be grounded in actual NOW data and member experiences; AI must not invent venues, reviews, prices, opening hours, or availability.

Three connected goals:
1. **Fast map loading:** retrieve only relevant geographic data and keep the map responsive.
2. **Useful discovery:** rank places according to the current search intent and relevant evidence.
3. **Trustworthy data:** reduce duplicates and misleading pins; distinguish place verification from experience quality.

## 2. Existing repository direction reviewed

The map/product documents reviewed during this discussion describe the following direction. These notes do not claim every feature is implemented.

- The map is intended as NOW's home screen, with a “This weekend near you” discovery strip.
- The planned map stack includes MapLibre React Native in an Expo development build, self-hosted Protomaps/PMTiles map tiles, CloudFront delivery, and a backend endpoint for place pins.
- Place pins are planned to be fetched for the relevant map tile/visible area rather than loading every place at once.
- Planned features include map clustering, category filters, an Everyone / People I follow switch, list view, and place preview cards.
- Public place summaries should require evidence thresholds; the reviewed document gives three eligible public posts as an example, and price summaries require three distinct price-givers.
- Public ranking should use eligible public-post ratings over a recent window. Saves and private “Been here” records should not affect public ranking or public summaries.
- Trust rules include Worth it / Mid / No ratings, safeguards against rating manipulation, and separation of public, friends-only, selected-audience, and private content.
- New-place submission should check for likely duplicates. Photo-location checks, where available, are intended to happen on-device; raw photo metadata should be stripped and private exact locations should not be exposed.
- The map workstream contains planned performance/fallback tasks, with some marked not started in the document reviewed.

### Canonical documents to keep in sync
- `docs/implementation/workstreams/map.md`
- `docs/decisions/0006-now-as-a-social-map.md`
- `docs/decisions/0003-home-screen.md`
- `docs/decisions/0002-content-trust-rule-and-launch-zone.md`
- `docs/decisions/0011-adding-places-and-photo-location.md`
- `docs/product/user-walkthrough.md`
- `docs/screen-design-specifications/decisions-and-open-questions.md`

## 3. Optimization and algorithm discussion

### 3.1 Geographic retrieval and map performance

Avoid fetching all places in Lagos whenever a user opens or moves the map.

Proposed flow:
1. Read the visible map bounds and zoom level.
2. Fetch eligible pins for the relevant tile/geographic area.
3. Return only fields needed for that map view.
4. Cache safe public map data where appropriate.
5. Fetch additional data when the user pans or zooms, avoiding duplicate requests.
6. Measure database query time, network transfer, and client rendering separately.

The repository already describes tile-based retrieval and clustering. Inspect and benchmark the existing implementation before adding another spatial system.

### 3.2 H3 and spatial aggregation

H3 is a possible option for hierarchical geographic cells, place counts, area summaries, and geographic analytics. It does not replace individual place pins.

**Provisional recommendation:** Do not add H3 just because another company uses it. Compare it with the existing tile and spatial-query strategy, and introduce it only if measured workloads or required aggregations show a clear benefit.

### 3.3 Discovery ranking

A first version can use an understandable, rule-based ranking system. Candidate signals:
- Match to search intent/category.
- Distance from the user's location or selected area.
- Quality and consistency of eligible visitor experiences.
- Evidence confidence and number of independent contributors.
- Budget fit and estimated spend.
- Atmosphere/vibe fit.
- Freshness of useful information.
- Social relevance, such as experiences from people followed, where privacy rules permit it.

These factors should not automatically receive equal weights. Test ranking against user feedback. Do not let one review, raw popularity, or paid venue promotion dominate. Promotion must not change ratings or imply that a venue is objectively better.

### 3.4 AI search

AI should interpret natural language into structured constraints, then retrieve and rank real NOW place records.

Example: “Find somewhere affordable for a date tonight around Lekki, beautiful but not too noisy.”

Potential extracted fields: location/area, occasion, budget, time intent, atmosphere, category, and exclusions.

AI should not invent venues, opening hours, prices, reviews, or availability. It should state when NOW lacks evidence. A first version can use AI for query interpretation and ordinary, testable database retrieval/ranking for results.

### 3.5 New-place verification

A newly submitted place and a highly recommended place are different things.

Suggested distinctions:
- **Submitted:** awaiting review.
- **Verified/approved:** identity and location passed the defined checks.
- **Discoverable:** eligible to appear in public results under product rules.
- **Well evidenced:** enough independent experiences exist to support stronger summaries or recommendations.

The user described a proposed 24-hour confirmation period before a newly pinned place becomes public. This still needs definition; waiting 24 hours alone is not verification. The process should address duplicates, incorrect coordinates, misleading submissions, and abuse. A new approved place should not be unfairly hidden just because it has few reviews; its evidence confidence should be represented honestly.

## 4. Proposed user flow

This is a working proposal for discussion, not yet a finalized specification.

### A. Discover a place
1. User opens NOW.
2. NOW displays the map around the user's permitted location or a manually selected area.
3. NOW loads relevant pins and clusters for the visible area.
4. User browses categories, switches between Everyone and People I follow, or opens list view.
5. User types a natural-language query or chooses a vibe/category.
6. Search interprets intent and extracts relevant constraints such as area, budget, category, occasion, and atmosphere.
7. The system retrieves eligible places and ranks them using relevance, evidence quality, distance, freshness, and permitted personal/social preferences.
8. Matching places appear as pins; selecting one opens a preview with available photos, key details, and an evidence-backed summary.
9. User opens the place page to inspect posts, photos, ratings, tags, and directions.
10. User can save the place, follow contributors, and later share their own experience.

### B. Add a new place
1. User submits a missing place and its location.
2. NOW checks likely duplicates and offers existing matches if appropriate.
3. The submission enters the review/verification flow.
4. Checks cover place identity, location, and relevant abuse signals.
5. After approval under the agreed policy, the place becomes eligible for public discovery.
6. Public summaries and recommendation confidence grow only as qualifying independent experiences accumulate.

### C. Learn from feedback
1. NOW records permitted interactions (such as searches, place opens, saves, and explicit feedback) under clear privacy rules and consent.
2. Private actions must not leak into public map summaries.
3. Feedback helps evaluate recommendation usefulness and improve ranking.
4. Changes are measured against clear metrics rather than assumed to be improvements.

## 5. Principles to preserve

- **Trust before cleverness:** ranking cannot compensate for false or poor-quality place data.
- **Pins represent places:** clustering and aggregation organize map display; they do not replace place records.
- **Separate retrieval from ranking:** first find eligible places, then order them for the current query/user.
- **Separate verification from quality:** verification means the place meets listing requirements, not that it is excellent.
- **Privacy by design:** private posts, saves, and visits must not leak into public endpoints or summaries. Do not expose live visit activity or exact private locations.
- **Measure before adding infrastructure:** benchmark tile retrieval, spatial queries, caching, network transfer, and rendering before introducing H3 or more complexity.
- **Ground AI in real data:** acknowledge missing evidence rather than hallucinating.
- **No pay-to-change-opinions:** venue promotion must not affect ratings or trust summaries.

## 6. Open questions

1. What must be confirmed before a new place becomes public, and who/what performs the confirmation?
2. Does the 24-hour period mean a minimum review delay, target review SLA, or delay after approval?
3. What should happen when a user does not grant location permission?
4. Which ranking factors belong in the first release, and how should weights be evaluated?
5. How should NOW handle newly approved places with little review history?
6. Which user actions may inform personalization, and what privacy/consent controls are required?
7. What performance and recommendation-quality metrics define success?
8. Does the current backend already provide the spatial indexes, query limits, caching, and ranking inputs needed?
9. Is H3 justified by measured need, or is tile-based retrieval plus database spatial queries sufficient?
10. Which exact app called “Corner/CONER” is being compared, so its public features can be reviewed accurately?

## 7. Candidate metrics

Agree on targets after measuring the baseline:
- Time until the first usable map appears.
- Time until relevant pins appear.
- Backend/database query latency.
- Data transferred per viewport.
- Client rendering/frame performance while panning and zooming.
- Search response latency.
- Usefulness signals such as saves, place opens, and explicit feedback.
- Duplicate or incorrectly located submission rate.
- Percentage of recommendations supported by enough evidence to explain why they were surfaced.

Do not invent numerical service-level targets before measuring the current implementation and representative devices.

## 8. Discussion log

### 2026-10-18 — Initial optimization discussion
- User wants better optimization, especially fast map loading and intelligent recommendations.
- Discovery should reflect area, vibe, and prior experiences/preferences.
- AI search should return genuinely useful places, not only keyword matches.
- User described a flow where members can pin new places and other users may see them after a proposed 24-hour confirmation period.
- Recommendation: keep map retrieval/performance, place verification/data quality, AI query interpretation, and personalized ranking as connected but distinct components.
- Recommendation: begin by testing the current tile/spatial approach and a rule-based ranking system; evaluate H3 using benchmarks rather than adopting it automatically.
- Next step: refine the user journey in plain language, clarify new-place verification, and distinguish existing repository decisions from new proposals before changing formal decision documents.

### 2026-10-22 — Free map stack and Snap Map (Isaac, with Junior)
- Isaac brought research proposing MapLibre, OpenStreetMap, OpenFreeMap tiles and NOW's own backend, modelled on Snap Map (Mapbox styling, plus OSM, Maxar and other data credits; Snapchat's current setup is not public).
- Most of it was already NOW's design: own places, search on our data first, directions handed to Google or Apple Maps (MAP-10), no satellite, no live location.
- The new part was OpenFreeMap for tiles, which 0008 had replaced with Protomaps on AWS. Isaac chose to reopen it: proposed as [decision 0014](decisions/0014-base-map-from-openfreemap.md), waiting for Tolu.
- Snap-Map-style polish (custom style, 3D buildings at street zoom, smooth camera moves) fits inside MAP-02. A "what's busy" heat layer was raised and not proposed.

---

**Maintenance rule:** Append new outcomes under the discussion log and update open questions when resolved. Only mark a proposal as accepted when the user explicitly agrees. If a decision changes existing repository documentation, update the relevant canonical document too so this log does not become a conflicting source of truth.
