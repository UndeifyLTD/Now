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
