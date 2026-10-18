# Posting and Pin Edge-Case Checklist

**Status:** Working implementation checklist  
**Scope:** NOW beta — member-created places, posts, trust checks, moderation, privacy, and submission reliability.  
**Purpose:** Turn known edge cases into explicit product and engineering checks before implementation and beta testing.

This checklist supplements the accepted product and engineering decisions. It does not silently replace them. If a proposed behaviour conflicts with a recorded decision, preserve the recorded decision and raise a separate decision change.

## 1. Rules to preserve

- **Adding a place does not universally require GPS.** Ask “Are you there now?” before attempting a location fix. If the member says yes, one location fix may help place the pin. If they say no or GPS is unavailable, allow place search or map-point selection without reading their current location.
- A newly added place remains **private to its creator and their friends** until the team checks it.
- Photo-location checking runs on-device and returns only **`matches`, `far away`, or `unknown`**. Do not send or store precise photo coordinates or capture time for this check.
- A `far away` result is a moderation hint, not a rejection rule. A `matches` result is not proof that a visit occurred and must not receive a public verification badge. `unknown` is a normal result, including for old photos or images without metadata.
- Do not require GPS to post about an existing place. Members may post after leaving.
- Keep the one-tap verdicts **Worth it / Mid / No**. Spend, tags, and comments remain optional.
- Do not publish home locations. Review new pins before public visibility.
- Fixed spots are the beta scope. Mobile sellers remain deferred unless a separate product decision changes that.
- Similar-place prompts are a helpful duplicate check, not an absolute rule: nearby businesses may be distinct.
- Preserve the existing rejection-data deletion and revocation-log requirements in the accepted place-addition decision.

## 2. New-place and pin edge cases

| Case | Expected handling | Test / acceptance check |
|---|---|---|
| Member is not at the place | Allow search or map-point selection; do not request current GPS just to continue. | A member can submit a candidate pin with location permission denied. |
| GPS is inaccurate, unavailable, or blocked indoors | Offer manual search/map placement and an explanation that the pin may need review. | GPS failure does not trap the flow or silently place a wrong pin. |
| GPS matches but the place is fake or misrepresented | Treat GPS only as a location hint; keep the candidate private pending review. | A matching fix cannot auto-publish a new place. |
| Candidate is a home or residential address | Do not publish it as a place; route to review/rejection under moderation policy. | Home coordinates never appear on public maps, search, previews, or shared links. |
| Two businesses share similar names within about 100 m | Show possible duplicates and let the member inspect them; do not merge automatically. | Two distinct neighbouring businesses can both be represented. |
| Candidate is a renamed, moved, or closed business | Queue for review and correction/closure handling; retain an auditable history. | Existing posts and ratings are not silently reassigned to an unrelated place. |
| Informal venue or landmark has no standard address | Allow a useful map point and descriptive details, subject to review. | The flow does not assume every Lagos location has a formal street address. |
| Pop-up or temporary venue | Apply the beta's fixed-place scope and route uncertain cases for review. | Temporary status is not mistaken for a permanent verified venue. |
| Mobile seller | Do not silently expand the beta scope; record as deferred/open question. | The UI does not imply mobile sellers are supported if the product decision has not changed. |
| Member selects a point by mistake | Provide a way to correct the candidate before final submission and a report/correction route afterwards. | A pin can be corrected without creating duplicate places. |
| Photo is missing | Apply the current place-submission requirements; do not bypass required evidence by treating GPS as a substitute. | The submission explains what is missing and preserves any draft safely. |

## 3. Photo and post edge cases

- **No photo location metadata:** classify as `unknown`; do not punish the member or block the post solely for that result.
- **Old photo:** treat as `unknown`, not `far away`.
- **Screenshot, messaging-app image, or camera with location disabled:** treat as `unknown` when metadata cannot support a comparison.
- **Photo appears far from the selected place:** flag for human review where appropriate; never automatically reject based only on this signal.
- **Photo location matches:** do not claim this proves the member was there. Metadata can be absent, inaccurate, or manipulated.
- **Photo contains faces, vehicle plates, receipts, phone screens, or other sensitive details:** provide reporting/moderation paths and avoid exposing unnecessary personal information.
- **Opinion versus factual allegation:** keep subjective verdicts distinct from claims such as fraud, health violations, or criminal conduct. Route serious factual allegations through a suitable review process rather than presenting them as established facts.
- **Posting after leaving:** a member can create a post about an existing place without live GPS. Do not retain a trail of where the member travelled.
- **Edited post:** clearly define what can be edited after publication and whether edits trigger re-review. Keep an audit trail for moderation-relevant changes.
- **Deleted post:** remove it from public surfaces and ensure feeds, counts, previews, notifications, and cached views do not continue to present it as active.

## 4. Submission reliability

- Preserve a draft if the app is backgrounded or closed during composition, where feasible and consistent with privacy expectations.
- If upload fails, show a clear retry option and the state of each required item.
- Make retries idempotent: a timeout followed by retry must not create duplicate posts, duplicate photos, or double-count a verdict.
- Handle partial uploads explicitly. Do not publish a post whose required media has not finished uploading.
- If the member abandons a draft, do not submit it in the background.
- Distinguish **saved locally**, **uploading**, **submitted for review**, **published**, and **failed** states so the member knows what happened.
- Reconcile rating and aggregate counts when a post is edited, deleted, rejected, or restored. One post must not count twice.
- Handle weak or intermittent network conditions without losing the member's written content or misreporting a failed submission as successful.

## 5. Abuse, trust, and moderation

- Consider venue-owner self-promotion, competitor attacks, coordinated friend-group ratings, repeated submissions, impersonation, and malicious reports.
- Do not automatically treat a cluster of friends or a single report as proof of manipulation. Use proportionate signals and human review where needed.
- Provide a way to report a place, photo, post, or rating and a way to correct inaccurate place information.
- Define moderation states, reason codes, reviewer identity, timestamps, audit history, and an appeal/reconsideration route.
- Do not auto-approve a place simply because a review timer expired or a queue item was unattended.
- When a place is rejected, keep the deletion and revocation-log behaviour required by the accepted decision; do not retain rejected personal data indefinitely.
- A moderation action should not silently erase legitimate criticism just because a venue objects to it.
- Prevent duplicate reports or repeated retries from inflating report counts without limit.

## 6. Privacy and access control

- Enforce audience rules on the server, not only in the client UI.
- Test private candidate places and friend-only content across map pins, place details, feed, search, profile pages, notifications, previews, and shared links.
- A public venue does **not** make a member's private post about it public.
- Do not expose precise GPS, photo coordinates, photo capture times, or member movement history through API responses, logs, analytics, or public metadata.
- Ask for location only at the point it is needed for an explicitly chosen feature; do not make map browsing depend on granting permission.
- If location permission is denied, browsing should use the selected/remembered area or the documented launch-area default.
- Check that deleted or rejected content is no longer retrievable through stale API endpoints, search indexes, notifications, or cached links.

## 7. Beta test cases to run before release

1. Add a candidate place while physically there and grant location permission.
2. Add a candidate place while away, with location permission denied.
3. Attempt to add a residential/home location.
4. Submit a place near a similarly named but distinct business.
5. Submit a place with an old photo that has no metadata.
6. Submit a photo whose location appears far from the place.
7. Post a verdict about an existing place after leaving it, without GPS permission.
8. Simulate a network timeout after upload, then retry.
9. Close the app during upload and reopen it.
10. Edit or delete a post and confirm public counts update exactly once.
11. Open a private candidate place using another member's account, search, notification, and shared link.
12. Report a place and verify review, status change, and audit history without exposing reporter details unnecessarily.

## 8. Priority before implementation

**P0 — safety and correctness**
- Server-side audience enforcement for private content.
- No public home pins.
- GPS and photo metadata are hints, not proof or universal requirements.
- Reliable submission states, retries, and no duplicate rating counts.
- Human review before a new place becomes public.

**P1 — beta quality**
- Duplicate suggestions, correction/closure workflow, clear moderation reasons, and member reporting.
- Robust handling of old photos, missing metadata, weak networks, and partial uploads.

**P2 — learn before expanding scope**
- Temporary venues and mobile sellers.
- More elaborate manipulation detection or ranking rules, informed by actual beta usage rather than premature complexity.

## 9. Change control

Before changing any behaviour above, check the current product decisions, especially the accepted rules for trust, posting, spend caps/timers, and adding places/photo-location handling. Record a new decision or amend the relevant decision explicitly; do not let implementation silently convert an optional signal into a hard requirement.
