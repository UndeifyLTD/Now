# 03 — Core User Flows

These flows are product-level descriptions, not final UI specifications.

## Flow A: Onboarding and building a useful network

1. User signs up and chooses a username.
2. App explains the value: discover places through people, save places, and plan with friends.
3. User selects a few interests and an initial area or city. Ask only for information that improves the experience.
4. App suggests people to follow based on chosen interests, optional contacts permission, mutual connections, or shareable invitations. Contacts access must be optional.
5. User follows a few accounts or skips.
6. App offers an initial action: search for a place, save a place, import a link, or create a collection.
7. The app shows a useful empty state if the user's network is small. It should not fabricate activity or imply there are nearby events if there are none.

Success: the user follows relevant people and saves or interacts with at least one useful place/collection during onboarding or the first session.

## Flow B: Follow a friend and use their recommendations

1. User opens a friend's profile.
2. Profile shows only public or permitted information: recommendations, shared posts, public collections, and places explicitly shared with followers.
3. User opens a recommended place.
4. User sees the reason for the recommendation, relevant details, map location, and actions.
5. User saves it or adds it to a group plan.
6. The app records the save/plan action and may use it to improve recommendations within disclosed privacy settings.

Success: following creates useful discovery actions, not just a larger follower count.

## Flow C: Save a place from a TikTok/Instagram link

1. User copies or shares a link to the app.
2. App attempts to resolve the link using permitted methods.
3. App presents a proposed place match, with source link and confidence/uncertainty where appropriate.
4. User confirms or corrects the place, or searches manually.
5. User chooses a status: want to go, visited, recommend, or add to collection.
6. User can add a note or share the item with a group.
7. If matching fails, the user can still save a link with a manually entered title and later attach a place.

Success: a place is captured quickly and correctly, with a manual fallback that prevents the flow from failing.

## Flow D: Post that you are excited about a place or event

1. User taps create post.
2. Selects a place/event, imports a link, or searches.
3. Chooses post intent: recommendation, experience, want to try, question, or event interest.
4. Adds a short caption and optional media.
5. Chooses audience: public, followers, selected friends/group, or private draft.
6. Publishes.
7. Followers can save it, comment, share it, or add it to a plan.

Success: posts lead to useful actions and conversations.

## Flow E: Create a group outing

1. User creates a plan with a name and optional date range, area, budget, group size, and purpose.
2. User invites friends they follow or shares an invite link.
3. Members join or decline.
4. Members add options from app search, their saved places, shared collections, or imported links.
5. The group discusses options in plan comments or chat.
6. Members vote or react to options.
7. Organiser or group chooses a place/activity and date/time.
8. The plan displays the decision, location, map, relevant external links, and attendee list/interest state.
9. Members can update availability or withdraw.
10. After the outing, members can optionally mark it completed, mark the place visited, and share a memory/recommendation.

Success: a group reaches a decision and follows through on a real outing. Do not use chat message volume alone as success.

## Flow F: Vote on an imported place

1. A member pastes or shares a social link into the plan.
2. The app attempts to resolve a place and asks the member to confirm the match.
3. A proposal card is added to the plan.
4. Other members can open details, ask questions, and vote.
5. Group compares this option with other proposed places.
6. The group chooses an option or keeps planning.

Failure handling: if the link is unsupported or the venue is unclear, allow the member to add a manual suggestion and retain the source URL.

## Flow G: View a friend's location — separate and privacy-sensitive

This flow must distinguish a friend's saved/visited places from their live location.

### Default friend map
1. User opens the friends map.
2. Map shows only place activity that each friend explicitly shares with the current audience.
3. It does not show where friends are right now.
4. Tapping a shared place shows its status (saved, visited, recommended, or in a shared plan).

### Optional live-location sharing (not required for MVP)
1. A user deliberately chooses “Share live location.”
2. The app explains who can see it and for how long.
3. User selects specific recipients or a specific group and a duration.
4. App shows a persistent indicator while sharing is active.
5. User can stop sharing at any time, and expiration automatically ends sharing.
6. Recipients see freshness/last-updated state so old coordinates are not mistaken for current location.

Do not make location sharing automatic on follow, group membership, or app launch.

## Flow H: Discovery through map and search

1. User chooses a location/area or uses location permission if they opt in.
2. User searches for a category, specific place, or intent.
3. App shows map and list results.
4. User filters by category, date, price indication, distance, or social context where supported.
5. User opens a place/event, sees source and data confidence, and saves/shares/adds it to a plan.
6. If results are sparse, app suggests expanding the area or trying a related category.

## Flow I: Later event/booking flow

1. User opens an event page.
2. App clearly identifies organiser and ticket provider.
3. User follows an external link or later completes a supported in-app transaction.
4. If external, app should not claim the booking is confirmed unless confirmation can be verified.
5. If in-app ticketing is introduced, provide confirmation, receipt, refund/cancellation information, and customer support paths.

## Empty states to design deliberately

- No friends followed yet.
- No places saved yet.
- No place match for an imported link.
- No results in the selected area.
- No one has voted yet.
- Plan invitation pending.
- Event information incomplete or unverified.
- No live location shared.
- Weak network or map data unavailable.

Each empty state should give the user a useful next action without inventing content.
