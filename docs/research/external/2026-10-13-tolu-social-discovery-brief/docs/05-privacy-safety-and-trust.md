# 05 — Privacy, Safety, and Trust Requirements

Location and social activity can reveal sensitive patterns. Privacy is a core product requirement, not a settings-page afterthought.

## Distinguish three kinds of location data

### A. Place activity
A user saves, recommends, or marks a venue as visited. This is an activity record, not proof of their current physical location.

Requirements:
- Every item has an audience/visibility setting.
- Default visibility should be conservative and explained.
- Users can change visibility or delete an item.
- Do not expose private saved places merely because a viewer follows the user.
- Do not infer that a person is physically at a venue from a saved or visited marker.

### B. Plans
A user joins or creates a future plan.

Requirements:
- Private plans are visible only to members/invitees.
- Users can preview what information becomes visible before joining.
- Invite links should be revocable and, where feasible, expire.
- Leaving a group should stop access to future private group content according to the product's retention policy.
- Notifications must not leak private plan details to outsiders.

### C. Live location
Current coordinates or real-time movement.

Requirements if ever built:
- Explicit opt-in; never enabled by following someone.
- User selects recipients and duration.
- Default off.
- Visible sharing indicator.
- Easy stop/pause control.
- Automatic expiration.
- Show last-updated time and stale state.
- Do not expose location history by default.
- Avoid background tracking unless it is essential, transparent, permissioned, and compliant with platform rules.
- Consider abuse scenarios, coercive relationships, stalking, account compromise, and unwanted sharing before release.

## Visibility model to consider

- Public: discoverable by anyone, if the user deliberately chooses it.
- Followers: only approved/accepted followers where private-account behaviour is supported.
- Selected people/group: explicitly chosen recipients.
- Private: only the owner.
- Plan members: people who belong to the specific plan.

A public profile should not automatically make all saved pins, future plans, or live location public.

## Social safety

- Block and report users.
- Remove followers and approve follower requests if private profiles are supported.
- Mute users and mute group notifications.
- Report posts, comments, place data, event listings, and messages.
- Define moderation response processes and escalation rules.
- Rate-limit follow spam, comments, invites, and repeated messages.
- Prevent users from impersonating venues or organisers.
- Avoid public exposure of a person's home or other sensitive locations.
- Provide clear deletion and account deactivation paths.

## Data handling

- Collect the minimum information needed.
- Explain why location permission is requested before prompting the operating system.
- Allow search by manually entered area without granting precise location.
- Secure authentication, access controls, storage, and API endpoints.
- Enforce permissions on the server/database, not only in the UI.
- Log security-relevant actions appropriately without retaining unnecessary sensitive content.
- Define data retention and deletion policies.
- Be transparent about use of imported URLs, photos, and AI-assisted extraction.
- Avoid using private messages or private plans to train models without explicit, informed consent and a valid legal basis.

## Trust in recommendations and venue data

- Clearly distinguish user-submitted, organiser-submitted, verified, and sponsored information.
- Provide correction/report tools for wrong addresses, closed venues, or outdated event details.
- Show uncertainty when the app cannot verify current information.
- Sponsored results must be labelled.
- Do not sell personal location histories or expose user-level movement data to businesses.
- Business analytics should be aggregated and privacy-preserving where possible.

## Launch gate

Do not launch public location sharing or open messaging until:
- Permission rules have been tested across user roles.
- Users can understand and change visibility.
- Blocking and reporting work.
- Private content cannot be retrieved by unauthorised users through API/database calls.
- Account compromise and unwanted-location-sharing scenarios have been considered.
