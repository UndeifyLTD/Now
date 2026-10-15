# Map (MAP)

**Owner:** Isaac, end to end. Reviewer: Tolu. **Status:** Draft v1 by Junior for Isaac, 2026-10-15. **Change control:** Isaac, Tolu or Junior on their instruction ([CONTRIBUTING](../../../CONTRIBUTING.md) §2).

The map is NOW's home screen (decision 0006), so it is the first thing every member and guest sees. It has four layers, all Isaac's:
1. **The base map:** our own Protomaps map of Nigeria in S3, served as tiles by the `tiles` function through CloudFront (system architecture §4.15, AD-30). No map company sees where members look.
2. **The pins:** places with public posts, one shared GeoJSON tile per map tile from `get_pins_tile` through the `edge` function (DB-55, BE-23); a per-viewer "People I follow" layer.
3. **The map in the app:** MapLibre React Native, location handling, filters, the list view.
4. **The map home screen:** the map plus Tolu's preview card (APP-30) and "This weekend" strip (APP-37), joined through the contracts in [contracts.md](../contracts.md) §5.

**Design source:** [system architecture](../../engineering/system-architecture.md) §4.1 (map in the app), §4.15 (base map), AD-11 (pins), AD-30 (AWS), F-01 (first open); [decision 0008](../../decisions/0008-tech-stack.md) condition 4 (tile-failure test and coverage check).

**Waits on:** FND-09 and FND-10 (AWS accounts and deploys), APP-01 (the Expo project), DB-55 (pins), BE-23 (the `edge` function), SPK-02 (the map spike), DES-01 (the design kit, for the style).
**Waited on by:** the map home screen everyone uses, and the profile map tab (APP-20).

## 1. Step by step

### Base map (MAP-01 to MAP-04)
1. **Build the map file.** Use Protomaps' build tooling to cut Nigeria from a recent OpenStreetMap planet extract into one PMTiles file, zoom 0–15 (about 400 MB). MapLibre zooms past 15 without new detail. Keep the build script and its pinned versions in `scripts/basemap/`, so the build is repeatable.
2. **Store it** in a private S3 bucket in London (SSE-S3, Block Public Access), with the version in the key (`basemap/v2026-10/nigeria.pmtiles`).
3. **Style, fonts and icons** sit beside it in the same bucket: a style based on Protomaps' open style, shop and business labels hidden (our pins are the places), NOW's colours from the design kit, category icons, fonts as glyph ranges. Nothing is loaded from an outside service.
4. **Serve tiles:** the `tiles` Lambda function reads only the byte range it needs from the PMTiles file and returns a standard `z/x/y` vector tile, gzip-compressed. It refuses anything outside zoom 0–15 or outside the tile grid. Reserved concurrency caps it.
5. **Cache:** CloudFront caches tiles for a long time, with the map version in the address (`/v2026-10/{z}/{x}/{y}.mvt`), so a new build never mixes with old tiles. WAF rate rules sit in front. Access logs stay off.
6. **Rebuild** at most monthly from a fresh OpenStreetMap extract, as a manual run of the script until it is needed more often.

### The map in the app (MAP-05 to MAP-13)
1. **MapLibre React Native** in an Expo development build (it needs native code), drawing our style URL. The attribution "© OpenStreetMap contributors", Protomaps and Overture is always visible (NFR-LEG-01, RV4-04).
2. **Pins:** one GeoJSON source per visible tile from `get_pins_tile` through the `edge` function, cached 60 seconds; a symbol layer with built-in clustering; the category icon and the line "₦15–25k · 8 of 10 worth it" only from values past their threshold (the tile carries them that way).
3. **Filters** (All, Eat, Drinks, Cafés, Go out, Outdoors, Free or cheap) and the **Everyone / People I follow** switch (members only, `get_follow_pins` per viewer, never cached across members).
4. **Location:** an explanation first, then the phone's prompt; "no" opens the area picker. Location is rounded to about 100 m on the phone and travels only in request bodies, never in addresses.
5. **Tapping a pin** hands the pin's data to Tolu's preview card, which shows at once; the photo arrives through `get_place_preview`.
6. **List view** of the same results, and the automatic switch to it when tiles fail.
7. **Caching:** tiles cached on the phone the normal way; the last session's map and pins shown first, then refreshed. Pins from "People I follow" are held in memory only, never on disk, because they may come from non-public posts (EC-100).

## 2. Tasks

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| MAP-01 | **Base map build:** the repeatable Protomaps build of Nigeria (zoom 0–15) from an OpenStreetMap extract; versioned upload to the private London bucket. **Done when:** the file for the current month is in S3 and a second run gives the same result. | Isaac | Tolu | FND-10, SPK-02 | NFR-LEG-01 | M1 | M | Code | ⬜ |
| MAP-02 | **Map style:** based on Protomaps' open style; shop labels hidden; NOW's colours; category icons; fonts and sprites self-hosted beside the map file. | Isaac | Tolu | MAP-01, DES-01 | FR-MAP-05 | M1 | M | Code | ⬜ |
| MAP-03 | **`tiles` function:** byte-range reads from the PMTiles file; standard `z/x/y` vector tiles; zoom and grid checked; reserved concurrency; its own least-privilege role that can read only the map bucket. | Isaac | Tolu | MAP-01, FND-10 | NFR-REL-06 | M1 | M | Code + Security | ⬜ |
| MAP-04 | **Tile delivery:** CloudFront behaviour with the version in the path and long caching; WAF rate rules; access logs off; what the flat-rate plan covers checked (EC-124). | Isaac | Tolu | MAP-03 | NFR-COST-02 | M1 | S | Code + Security | ⬜ |
| MAP-05 | **MapLibre in the app:** the development build, our style, attribution always visible, the map as the home screen. | Isaac | Tolu | APP-01, MAP-04 | FR-MAP-01, NFR-LEG-01 | M1 | M | Code | ⬜ |
| MAP-06 | **Pins layer:** tiles from the `edge` function, clustering, category icons, pin labels, category filters, the Everyone / People I follow switch; nothing on a pin from a private account. | Isaac | Tolu | MAP-05, DB-55, BE-23 | FR-MAP-03, FR-MAP-05, FR-MAP-06, FR-MAP-07, FR-MAP-10 | M1 | L | Code + Security | ⬜ |
| MAP-07 | **Location:** explanation before the prompt; rounded to about 100 m on the phone; the area picker on refusal; location only in request bodies; never live, never stored. | Isaac | Tolu | MAP-05 | FR-MAP-02, NFR-PRIV-02, NFR-SAFE-01 | M1 | M | Code + Security | ⬜ |
| MAP-08 | **Map home screen:** the map, filter chips, the mode switch, the list toggle, and Tolu's preview card on tap (APP-30). The "This weekend" strip is MAP-16. | Isaac | Tolu | MAP-06, APP-30 | FR-MAP-01 | M1 | M | Code | ⬜ |
| MAP-09 | **List view and tile-failure fallback:** the same results as a list; when tiles fail, the list opens and search keeps working. **Done when:** blocking the tile host on a test phone leaves discovery working (0008 condition 4). | Isaac | Tolu | MAP-06 | FR-MAP-09, NFR-REL-06 | M1 | M | Code | ⬜ |
| MAP-10 | **Directions:** hand off to Google Maps or Apple Maps from the place page and the preview card. | Isaac | Tolu | MAP-08 | FR-MAP-11 | M2 | S | Code | ⬜ |
| MAP-11 | **Caching on the phone:** tiles cached on Android and iOS (EC-123); the last session's map and public pins shown first; "People I follow" pins held in memory only, never on disk, because they may come from non-public posts (EC-100). | Isaac | Tolu | MAP-06, APP-04 | NFR-PERF-01, NFR-PERF-06 | M2 | M | Code + Security | ⬜ |
| MAP-12 | **Profile map tab:** a small map of the places a member has posted about, from posts the viewer may see (used by APP-20). | Isaac | Tolu | MAP-05, DB-24 | FR-PROF-06 | M2 | S | Code + Security | ⬜ |
| MAP-13 | **Pin tap hand-off:** the map passes the tapped pin's data to Tolu's preview card at once, so the card can show before the network answers (the card's own speed is APP-30). | Isaac | Tolu | MAP-08, DB-38 | NFR-PERF-02 | M1 | S | Code | ⬜ |
| MAP-14 | **Map speed on the low-end phone:** map usable within 3 seconds; pin rendering at zoom 11–18 in central Lagos; map data within the session budget. | Isaac | Tolu | MAP-11, QA-03 | NFR-PERF-01, NFR-PERF-05, NFR-COMP-02 | M3 | M | Code | ⬜ |
| MAP-15 | **Coverage check and fixes** (0008 condition 4, added by Isaac): compare our map with Google Maps at zoom 14–18 in 3–4 Lagos streets the team knows; log each gap by type; fix only "hidden by the style"; test Overture's building outlines if buildings are thin. OpenStreetMap features never go into `places`. | Isaac | Tolu | SPK-02, MAP-02 | FR-MAP-01 | M2 | M | Docs | ⬜ |
| MAP-16 | **"Tonight / This weekend near you" strip** on the map home, using Tolu's component (APP-37). | Isaac | Tolu | MAP-08, APP-37 | FR-MAP-08 | M2 | S | Code | ⬜ |
