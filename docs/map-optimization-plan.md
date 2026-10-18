# NOW Map and Search Optimization Plan

**Status:** Working plan based on discussion on 2026-10-18. This is not a replacement for the canonical system architecture or accepted decision records.

## Goal

Improve NOW by validating and strengthening the architecture already documented, not by adding algorithms or infrastructure without evidence. The work should establish what is implemented, what is missing, what needs improvement, and whether the system can meet expected scale.

## Already specified in the architecture

- Map pins are retrieved for relevant map tiles/visible areas rather than fetching every place in the city.
- PostgreSQL/PostGIS is the planned foundation for geographic queries.
- Suitable map responses are cached.
- Ordinary search uses PostgreSQL full-text search and trigram matching.
- AI-assisted search translates natural-language intent into approved filters; the database retrieves actual place records.
- Ordinary search remains a fallback if AI search fails.
- Privacy, visibility, and evidence rules govern public map results and summaries.
- The architecture describes future scaling options if benchmarks justify them.

**Important:** Documentation is not proof of implementation. The code and tests must be inspected before marking these capabilities as implemented.

## Work to do first

1. Audit the actual map, search, database, and caching code against the canonical architecture documents.
2. Classify each capability as:
   - Implemented and tested
   - Implemented but not adequately verified
   - Documented but not implemented
   - Missing or requiring a product/architecture decision
3. Benchmark:
   - Time until the map is usable and pins appear
   - Database and geographic query latency
   - Response size and network transfer
   - Client rendering during pan/zoom
   - Ordinary search latency and relevance
   - AI-assisted search latency, correctness, and fallback behaviour
4. Fix confirmed implementation gaps and inefficient queries before changing the architecture.
5. Define and test a transparent place-ranking method using query intent, area/distance, experience quality, evidence confidence, budget/vibe fit, freshness, and permitted social relevance.
6. Keep place verification separate from recommendation quality and public visibility. The proposed 24-hour period still needs a defined purpose and verification process; time passing alone is not verification.
7. Re-test after changes and record remaining bottlenecks.

## Do not add yet without evidence

- **H3:** defer unless a measured workload or required area-level aggregation shows a clear advantage over the existing tile/PostGIS approach.
- **pgvector or semantic search:** defer unless evaluation reveals meaningful search-quality gaps or latency that ordinary search cannot meet.
- **Complex machine-learning recommendations:** defer until reliable data and evaluation signals justify them.
- **A separate spatial aggregation service or replacement map architecture:** defer unless measured limitations justify the additional complexity.

## Can the existing architecture support one million people?

**Unknown until the load profile and tests are defined.** “One million people” could mean registered users, monthly active users, daily active users, or concurrent users. These are very different capacity requirements.

Capacity depends on concurrency, map/search requests per active user, place/post volume, query and index efficiency, cache hit rate, database and compute sizing, and read/write patterns. The documented architecture is a starting point, not proof of a million-user capacity.

To answer responsibly:
1. Define the target (including expected concurrent users and requests per second).
2. Model representative map, search, post, and place-submission workloads.
3. Review indexes, query plans, cache behaviour, and infrastructure limits.
4. Run load tests and observe latency, error rates, database load, and cost.
5. Identify and fix bottlenecks, then repeat the tests.

Do not promise a capacity figure until representative tests support it.

## Decision summary

- **Agreed direction:** validate and improve the existing architecture first.
- **Not approved as immediate additions:** H3, pgvector, complex ML ranking, or new aggregation infrastructure.
- **Next engineering step:** inspect the implementation and produce a gap analysis before selecting new technology.
- Keep canonical architecture and decision documents as the source of accepted technical decisions. This plan is a working companion, not a conflicting source of truth.

## Progressive map-loading flow

**Product goal:** Make NOW's map feel responsive like Google Maps, Uber, Bolt, or inDrive: open on a useful local area and load more as the user moves or zooms. Do not request or render every place pin across Nigeria at startup. Nigeria-wide map coverage is a source of available tiles, not a requirement to download all tiles or pins.

### Startup sequence

1. **Choose the starting viewport.** If available, show the last useful cached viewport while refreshing it. Otherwise use the user's current location only if location permission is available and the user has enabled it; if not, use the remembered or manually selected area, then the product's configured default area. The map must remain usable without GPS permission.
2. **Render the base map progressively.** Request only the vector tiles needed for the current viewport and zoom level. Reuse valid phone/CDN cache entries and request missing tiles through the existing tile-serving path. Do not download the full Nigeria PMTiles file to the phone.
3. **Load visible-area pins.** Request place pins for the map tiles covering the current viewport, using the existing get_pins_tile(z, x, y, category) path and its visibility rules. Keep the initial response bounded to the visible area and active filters; do not run a Nigeria-wide place query for map startup.
4. **Show clusters at low zoom.** Use MapLibre's existing clustering to summarize dense areas when zoomed out. As the user zooms in, update the visible tile set and show more granular pins where appropriate.
5. **Prefetch nearby tiles opportunistically.** Once the current viewport is usable, request a small ring of adjacent tiles in the direction the user is moving, subject to network and performance budgets. Prefetching is an optimization, not a prerequisite for showing the current view; avoid speculative requests across large areas.
6. **Handle pan and zoom safely.** On viewport changes, calculate the required tile set, reuse cached results, request missing tiles, and cancel or ignore obsolete requests where supported. Responses for an older viewport must not replace newer results. Deduplicate requests for tiles already loading, and debounce rapid camera movement so every intermediate gesture does not trigger a separate full query.
7. **Load details on demand.** Fetch a place's preview/details when a pin is selected, and load photos separately when needed. Do not fetch full place records or photo assets for every pin merely to draw the map.
8. **Refresh without blanking the map.** Keep valid cached content visible while fresh results load. Update changed tiles/pins in place; if a request fails, retain safe cached content and offer a retry or a clear empty/error state instead of treating failure as “no places here.”

### Cache and correctness rules

- Keep the existing base-map tile caching and versioned tile URLs; cache lifetimes for pins must follow the documented short freshness window and visibility requirements.
- Shared/public pin data may use the documented short CDN cache only when the response is safe to share. Viewer-specific or permission-sensitive data must be fetched and cached separately according to its access rules.
- Key pin results by the relevant tile/viewport, zoom, and active filters; do not reuse results when a filter or visibility context makes them incorrect.
- When the user moves away and later returns, reuse still-valid cached tiles and pins where possible, then revalidate according to their cache policy.
- A denied or unavailable GPS reading must not block map startup. Never imply the app knows the user's precise location unless it has permission and a successful location result.

### Required states

- **Cached/loading:** show the last valid viewport immediately when available, with unobtrusive loading for missing tiles or pins.
- **No results:** show the map and a clear empty-state message for the selected area/filter; do not confuse an empty response with a failed request.
- **Network/server error:** preserve valid cached content and provide a retry path.
- **Offline:** show available cached map content and explain that uncached areas or fresh pins may not load.
- **Location unavailable/denied:** use the remembered, selected, or default area and allow manual map movement/search.

### Acceptance checks

- Cold start requests only tiles for the initial viewport (plus any deliberately small, bounded prefetch), never all Nigeria map tiles or all Nigeria pins.
- On a 3–4 GB phone over 4G, measure time until the map is usable and time until the first eligible pins appear against the existing 3-second usability target; report results rather than assuming the target is met.
- Panning to a new area requests missing tiles/pins for that area, while returning to a recently visited area reuses valid cache.
- Zooming changes clustering/detail appropriately without a country-wide pin fetch.
- Rapid pan/zoom does not let stale responses overwrite the latest viewport and does not create duplicate requests for the same tile.
- Selecting one pin fetches its detail/photo requests on demand rather than loading details/photos for all visible pins.
- GPS denied, empty results, request failure, and offline mode each have distinct, testable behavior.
- Verify the implementation and tests before marking any behavior as implemented; this section is a specification, not proof that the app already behaves this way.

## Design guidance for Nigerian Gen Z

**Purpose:** Guide the next NOW design mockups toward an experience that feels effortless, useful, and trustworthy. These are product/design requirements to validate—not claims that the current app already implements them.

### Core principle

Minimize the effort needed to discover a place, judge whether it suits the user, and share an honest experience. Optimize for confidence and clarity, not visual polish alone.

### 1. First-use experience
- Explain NOW's value within the first few seconds through the interface itself; avoid a long tutorial.
- Let people explore useful content before asking them to create an account, wherever the product's access and safety rules allow.
- Make location permission optional. If permission is denied or unavailable, keep the map usable with a remembered, manually selected, or default area.
- Make the next useful action obvious without filling the screen with competing prompts.

### 2. Map and discovery
- Prioritize a useful initial viewport and progressive loading; never make the user wait for all of Lagos or Nigeria to load.
- Keep pan and zoom responsive, use clustering at low zoom, and make category/filter controls understandable.
- Provide distinct, helpful loading, empty, offline, and network-error states. Do not make a failed request look like an area with no places.
- Make it easy to change the search area and recover the last useful view.

### 3. Place preview and decision-making
- At a glance, show the place name, authentic visitor photos when available, the community verdict (Worth it / Mid / No), rough spend per person, and location or distance when available.
- Surface recency and the strength of available evidence so a user can judge how much to trust a verdict.
- Keep the preview scannable; put secondary details behind a clear tap rather than crowding the card.
- Never imply certainty or invent photos, prices, visits, or opinions when evidence is missing.

### 4. Posting an experience
- Make posting feel closer to sharing a moment than completing a form.
- Use a short, guided flow: choose/confirm the place, give a one-tap verdict, then optionally add spending, photos, tags, or a comment.
- Keep optional fields genuinely optional and preserve a draft or provide clear retry feedback if a submission fails.
- Explain photo/location use clearly and avoid exposing a person's live whereabouts unintentionally.
- Use appropriate review and abuse controls without making ordinary honest contributions unnecessarily difficult.

### 5. Trust and safety
- Distinguish community opinions from verified facts; show when information is limited or stale.
- Keep the rule that venues cannot pay to change users' opinions clear and credible.
- Provide an easy way to report a misleading place, photo, review, or safety concern.
- Do not use GPS or photo metadata alone as proof that a visit happened; follow the documented privacy and moderation rules.

### 6. Performance and accessibility
- Design and test for typical Android phones, including devices with limited memory, and realistic mobile-network conditions in Nigeria.
- Load map tiles, place details, and photos progressively; resize/compress imagery and reuse valid cached content.
- Use readable text, clear contrast, and comfortable tap targets; avoid interactions that depend on precise gestures alone.
- Measure time to the first useful map and first useful place decision, not just animation smoothness or appearance.

### Design review checks

For each key flow, ask:
1. **Time:** How long until the user gets something useful?
2. **Effort:** How many taps, fields, permissions, or decisions are required?
3. **Confidence:** Does the user understand what the result means and how reliable it is?

Test these flows with Nigerian Gen Z participants on ordinary Android devices and representative network conditions. Record observed friction and evidence before claiming the requirements have been met.

