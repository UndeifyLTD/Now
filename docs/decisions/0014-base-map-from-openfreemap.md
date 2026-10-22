# 0014: Base map tiles from OpenFreeMap

**Status:** Proposed by Isaac on 2026-10-22, with Junior. Waiting for Tolu to accept or challenge it. **Not in force until Tolu accepts.** It changes part of [decision 0008](0008-tech-stack.md) (the base map), which both founders accepted. Until then 0008 stands: Protomaps on AWS. Nothing in the system architecture, the task tables or the legal list has been changed yet (see "If accepted").

## Decision
For the beta, the base map tiles (streets, buildings, water) come from OpenFreeMap's free public service, drawn by MapLibre. **The style file is ours.** It is served from NOW's own host, and only its tile source points at OpenFreeMap. If OpenFreeMap fails us, we change that one file and the app follows, with no app release. Protomaps on AWS stays written down as the fallback. We switch to it only when a measured trigger below fires.

Places, pins, search and the list view do not change. They never depended on the map provider (NFR-REL-06).

## Context
Isaac compared the free map stacks on 2026-10-22, using Snap Map as the model. What OpenFreeMap is today (checked 2026-10-22 at openfreemap.org, openfreemap.org/privacy and openfreemap.org/quick_start):
- Commercial use is allowed. There is no limit on map views, no API key and no cookies.
- There is no SLA (no uptime promise) and no personal support. It is funded by donations and run by Hyperknot Software Kft., a company in Hungary.
- Its access logs hold no IP addresses. Error logs may hold an IP and the requested address. All logs are deleted after 7 days, or after up to 30 days during a security incident. It "may use Cloudflare as a CDN", and Cloudflare may collect data under its own policy.
- The map data is rebuilt weekly from OpenStreetMap. Offline bulk downloads are limited to 3,000 tiles or 50 MB each.

What Protomaps on AWS costs us (0008, system architecture §4.15):
- **Money:** CloudFront's flat-rate plans have no overage charges, even under an attack. Going over the allowance can slow delivery, but it never sends a bill (AWS docs, checked 2026-10-22). The Free plan covers 1M requests and 100 GB a month, but tiles would share it with photos and guest reads on the same distribution.
- **Rough tile volume:** about 100 tiles a session and 3 sessions a day. That is about 0.5M requests a month for 60 testers and about 9M for 1,000 daily users. *Estimate, not measured.* It is higher than EC-124's estimate (about 200,000 a month for tiles, photos and pins together) because it assumes more tiles per session; the spike measures the real number.
- **The real cost is time.** MAP-01 (the map build), MAP-03 (the `tiles` function) and MAP-04 (tile delivery) sit with Isaac. Today all map work waits on SPK-02, FND-09 and FND-10, and the beta cut line is under pressure ([0013](0013-beta-cut-line-and-measure-first.md)).
- **Update frequency does not decide this.** Protomaps publishes a daily build, so a weekly Nigeria cut-out would also be a cheap scheduled job (docs.protomaps.com, checked 2026-10-22). NOW's places are our pins, which change the moment someone posts.

## Options considered
- **OpenFreeMap direct, through our own style file: chosen.** No tile server to build, and $0. The map work in the app (MAP-05 to MAP-09) stops waiting on the tile server, as long as our style file is hosted somewhere that is ready before the AWS set-up (see Open). Its privacy terms are better than a plain outside host: no IP addresses in access logs and a 7-day log limit. 0008 replaced it for "no SLA, someone else's servers" and kept AWS so that no outside map company sees where members look (system architecture, section 1 point 5).
- **Protomaps on AWS (0008 as accepted): kept as the fallback.** We control it and no outside company sees where members look. It costs Isaac three tasks plus the upkeep of the rebuild. It is not built until a switch trigger fires.
- **OpenFreeMap passed through our own CloudFront: deferred.** OpenFreeMap would then see AWS's addresses, not members'. It needs the AWS set-up first, and OpenFreeMap's pages say nothing about this kind of use. It becomes the next step if the lawyer objects to the direct data flow.
- **Mapbox and Google Maps: still rejected,** for the reasons in 0008.

## Rules that come with it
- **The style file is ours,** never OpenFreeMap's hosted style URL. It is based on their open Liberty or Positron style, with shop and business labels hidden (our pins are the places) and NOW's colours. That way an outside service cannot change what the app loads.
- **The list view stays the fallback** when tiles fail (NFR-REL-06, 0008 condition 4).
- **Attribution:** the credit OpenFreeMap's style requires, plus "© OpenStreetMap contributors", on the map at all times (NFR-LEG-01). The exact text is checked in the spike.
- **OpenStreetMap features never go into `places`** (share-alike licence, 0008 condition 4).
- **No bulk downloads.** The app loads tiles only for what is on screen; it never pre-downloads areas.
- **The data flow is recorded.** OpenFreeMap (and possibly Cloudflare) receives each viewer's IP address and the map area viewed. This goes in the data map, legal items 12 and 24, and the privacy notice before real testers.

## Conditions (before testers)
| # | Condition | Owner |
|---|---|---|
| 1 | **Spike (SPK-02, reworked):** OpenFreeMap tile speed on MTN, Airtel, Glo and 9mobile on the week-1 phone; tile caching on Android and iOS; the tile-failure test with the list view; the Lagos coverage check from 0008 condition 4. | Isaac (SPK-02 and MAP-15 are Isaac's in the plan; 0008 condition 4 names Tolu) |
| 2 | **Speed target** (proposed; both founders confirm the numbers): the first map tiles in 1 second or less for 95 of 100 loads on 4G, and the map usable within 3 seconds on the Tecno or Infinix phone (NFR-PERF-01). | Isaac, Tolu |
| 3 | **Exit drill:** before the beta, switch the app once to a self-hosted Nigeria map file and show it follows with no release. Until this has run, the fallback exists only on paper. Note: OpenFreeMap tiles use the OpenMapTiles layer names and Protomaps uses its own, so the fallback needs either a second style file or a map file built in the OpenMapTiles layout (for example with Planetiler, an open-source map builder) so the same style works. The drill picks one. | Isaac |
| 4 | **Lawyer** reviews the OpenFreeMap data flow with the others (legal items 12, 24). | Isaac |

## Switch triggers
Any one of these moves the base map to Protomaps on AWS (the 0008 design: MAP-01, MAP-03, MAP-04):
- The speed target is missed on two or more networks.
- Testers see an outage of more than 1 hour, or two outages in a month.
- OpenFreeMap shuts down or changes its terms.
- The lawyer objects to the data flow and the CloudFront pass-through does not answer it.

If the spike shows that MapLibre on the phone caches PMTiles range requests through CloudFront well, the fallback may not need the `tiles` function (EC-123).

## If accepted (follow-ups, not done yet)
- System architecture: §4.15, AD-30, the data map row for AWS, EC-123 and EC-124, and the diagram.
- Map workstream: MAP-01 cut down to a one-off Nigeria map file for the exit drill (condition 3), with no monthly rebuild; MAP-03 and MAP-04 marked Dropped (never deleted); MAP-02 rewritten for our style file on OpenFreeMap tiles; MAP-05 depends on the style file instead of MAP-04.
- Plan: SPK-02 as in condition 1, plus the exit drill; the tiles behaviour removed from FND-10; the `tiles.` hostname in FND-13; the plan diagram.
- Contracts: the tiles contract (MAP-03) in contracts.md.
- SRS: new requirements for the first-tile speed target, "the style file is ours" and "no bulk downloads", which today live only in this record.
- Threat model: a new outside party that sees which areas members view.
- System architecture: also the alternatives column of AD-30.
- Legal list: items 12, 23 and 24.
- Decision 0008: its "Revisit when" and "Cost and risk" lines point here.

## Open
- Where our style file is hosted before the AWS set-up exists (the app's own config or a static file). Owner: Isaac.
- Whether to sponsor OpenFreeMap (GitHub Sponsors, a few dollars a month) to support the service we rely on. Owner: Isaac, Tolu.

## Cost and risk
- Tiles: $0. No change to the about $50 a month planning budget in 0008.
- Reliability: no SLA, and one small donation-funded company. Covered by the list view, our own style file and the switch triggers ([R-35](../requirements/risk-register.md)).
- Privacy: each viewer's IP address and viewed area goes to OpenFreeMap, and possibly Cloudflare, instead of only AWS. OpenFreeMap says it keeps no IPs in access logs and deletes logs after 7 days. We have no data agreement with it.
- Lock-in: low. The tiles use the open OpenMapTiles layout (unverified on OpenFreeMap's pages; checked in the spike), and the style file is ours. Moving away means one style change (condition 3).

## Revisit when
- Any switch trigger above fires.
- NOW grows past the beta and needs an uptime promise: compare OpenFreeMap's paid support (if it exists by then) with Protomaps on AWS at the CloudFront Pro plan.
