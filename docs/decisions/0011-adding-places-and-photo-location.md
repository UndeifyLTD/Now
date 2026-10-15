# 0011: Adding places and the photo-location check

**Status:** Accepted with conditions. Proposed by Tolu on 2026-10-15, with Junior; **accepted by Isaac on 2026-10-15** after an edge-case review, with four additions (points 7 to 10). It keeps 0006 row 14 and FR-PLC-07 (a new place is visible only to the person who added it and their friends until the team checks it) and adds to them. **It amends one accepted requirement, NFR-PRIV-02** (point 6).

## Decision
1. **"Is this the same place?" before adding one** (FR-PLC-11). When a member adds a place, NOW first shows existing places with a similar name within about 100 m ("Shawarma Corner, 40 m away. Is this it?"); a new place is created only if they say no. The later merge procedure (system architecture §4.14) stays for what slips through.
2. **The photo-location check, on the phone only** (FR-POST-20). Before a photo is uploaded, the app reads the photo's own GPS and date (when present), compares them with the chosen place and the allowed date range, then strips them as NFR-PRIV-08 requires. Only one result leaves the phone: **matches**, **far away** or **unknown**. No coordinates or time are ever sent or stored.
   - **Far away** is a quiet note for moderators beside rating bursts; it never blocks or rejects a post.
   - **Matches** gets no public badge: we can't prove visits (0005), and a badge would reward faking photo data.
   - **Unknown** (no location, screenshots, WhatsApp images, camera location off) is normal and changes nothing.
   - In the beta it is measured, not weighted: we track how many photos carry usable location, then decide after the beta whether "matches" earns any weight in ranking.
3. **Suggestions from the photo's location** (FR-POST-20). If a photo has location data, place suggestions come from where the photo was taken, on the phone, instead of where the member is now. Without it, suggestions use the member's current area or search.
4. **Fixed spots only in the beta** (FR-PLC-07). A seller who is usually at the same corner counts as a fixed spot. Truly mobile sellers wait until after the beta (open question P15), because a pin wherever someone posted would be wrong and would track the seller.
5. **Overture place data for all of Lagos** (FR-PLC-01), because 0010 seeds anywhere: the current extract covers only VI, Oniru, Lekki Phase 1 and part of Ikoyi.
6. **Where location may be used (amends NFR-PRIV-02).** NFR-PRIV-02 says location is used only to centre the map, but place suggestions when posting and adding a place already use it for more. The rule is rewritten to allow exactly three uses, and to separate a **member's** location (sensitive) from a **place's** location (map data):
   - **A. Centring the map, Near you and This weekend:** rounded to about 100 m on the phone; nothing stored (as now).
   - **B. Place suggestions when posting:** the same rounded location, or the photo's own location read on the phone (point 2); nothing stored.
   - **C. Adding a new place:** one exact reading, once, only to place the starting pin; the member confirms or drags it to the entrance. Only the confirmed pin is saved, as the **place's** location, never as where the member was, and without a time. The link to the member who added it exists only while the place is pending, for moderators; once approved, nothing public shows who added it.
   - **Added by Claude on 2026-10-15, accepted by Tolu on 2026-10-15; waiting for Isaac to confirm it (it was in the text, marked proposed, when he accepted 0011): "Are you there now?" first.** Before reading location, the app asks whether the member is at the place. Only if they answer yes does the pin start from their location. If no (adding it later from home, or no GPS signal), the pin starts from a search or an area on the map, and location is not read. This stops a member who adds a place from home and doesn't drag the pin from saving their home as the place.
   - Guardrails: "While using the app" permission only, never "Always" and never background location; a member's location is never shown to anyone and never live (FR-MAP-02); homes are kept out by the "never pin homes" warning and the team check before a place goes public (FR-PLC-07).

### Added by Isaac on acceptance (edge-case review, 2026-10-15)
7. **The same-place prompt never reveals a pending place.** It shows only public places, plus the member's own pending places and their friends' (the same people who can already see them, FR-PLC-07). Otherwise a stranger standing outside a house pinned by mistake would be shown it (FR-PLC-11).
8. **Test photo location on both platforms in the week-1 spike.** Android's photo picker removes location from photos before the app sees it (Google treats this as intended); getting it back needs `ACCESS_MEDIA_LOCATION` and a request for the original file, and may still fail. If so, most Android photos will be "unknown". The beta figure is reported separately for Android and iOS, as totals only, never per post (FR-POST-20).
9. **An old photo counts as unknown.** A photo whose date is outside the allowed range is "unknown", not "far away": people post late, and treating that as suspicious would mislabel honest members (FR-POST-20).
10. **A rejected place is erased.** Within 30 days of the team rejecting a member-added place, its pin, name and the link to the member who added it are erased; only the ID is kept, so the revocation log still works. Otherwise rejected places, often homes pinned by mistake, would pile up as a stored list of homes linked to members (FR-PLC-07).

Considered and not added: using the photo's own location as the starting pin when adding a place (it would widen exception C for little gain, because the member drags the pin anyway).

## Context
Tolu asked how NOW knows where a new or informal place is (a new shawarma stand, a roadside suya seller, a shop in Ikorodu) and whether a later post could be checked against where the photo was taken. An outside proposal suggested community-added places with GPS help; most of it already exists (FR-PLC-01, FR-PLC-07, 0006 posting step, architecture §4.14). Overture is weak on new openings (2 of 14 late-2025 openings in our extract), so member-added places matter either way.

## Options considered
- **Duplicate prompt at add time: chosen.** Merge-only after the fact: kept as the backstop.
- **Photo-location check on the phone, three results only: chosen.** Uploading photo GPS: rejected (NFR-PRIV-08; it can reveal homes). Blocking posts whose photo is far away: rejected (innocent cases: another branch, a friend's photo; it would discourage posting, R-01). A "verified visit" badge: rejected (0005; invites faking).
- **Fixed spots only in the beta: chosen.** Mobile sellers with a moving pin: deferred (P15).
- **All-Lagos Overture import: chosen.** A chosen-area import: no longer fits 0010.

## Rules that come with it
- FR-PLC-07's privacy rule is unchanged: a new place is private to the adder and friends until the team checks it, and members are told never to pin homes.
- On Android 10 and later the app needs the `ACCESS_MEDIA_LOCATION` permission to read photo location; if the member says no, photos count as unknown. Whether the iPhone photo picker passes photo location through is unverified; check in the week-1 spike.
- Photo data can be edited with free tools, so the check is a hint, never a gate or an exemption from any rating check.
- The data map records only the three-way result, and the erasure of rejected places (point 10).
- NFR-PRIV-02 is reworded as point 6 (done 2026-10-15); the data map's "Location from the phone" row changes with it.

## Open
- P15: mobile sellers after the beta. Owner: Isaac, Tolu.
- The duplicate radius (about 100 m) and the "matches" distance, set in the technical design and tuned in the beta. Owner: Tolu.

## Cost and risk
- More member-added places across Lagos means more new places in the moderation queue (open question O1).
- The all-Lagos import is free (existing script, Overture licences unchanged, NFR-LEG-01).

## Revisit when
- After the beta, with the share of photos that carry usable location.
- Mobile sellers come up often in beta feedback.
