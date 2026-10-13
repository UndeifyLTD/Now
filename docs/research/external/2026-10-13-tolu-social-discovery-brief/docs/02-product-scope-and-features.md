# 02 — Product Scope and Feature Catalogue

This document describes the desired experience. The roadmap decides which pieces are in the MVP.

## 1. Accounts, profiles, and social graph

### User profile
Each user should have a profile with:
- Display name, username, profile photo, and optional bio.
- Follow and follower counts (secondary, not the main value proposition).
- A personal map or place collection view.
- Saved places, visited places, and places they want to try, with separate visibility controls.
- Posts and recommendations.
- Optional interests (food, live music, football, art, outdoors, fitness, nightlife, dates, family activities, and other categories).
- Shareable profile link.

### Follow / unfollow
Users can find people by username, contacts only if permission is explicitly granted, shared links, and suggested accounts. Users can follow and unfollow, remove followers, and block or report accounts.

Following someone should make their useful activity easier to discover:
- Places they recommend.
- Places they have visited and chosen to share.
- Events or activities they are excited about.
- Collections they publish.
- Plans they intentionally share with a selected audience.

Do not expose a person's private saved places, private plans, or live location just because another user follows them.

### Why follow someone here instead of only on Instagram?
The product must provide a distinct job:
- A food or activity enthusiast's recommendations are organised as searchable places, not buried in lifestyle posts.
- A creator can publish a useful list or map such as “affordable date spots” or “places for a group of six.”
- A friend can share an upcoming plan and invite others to participate.
- A user's recommendation can be saved, added to a plan, compared, and revisited.
- The app can show relevant context: who recommended a place, who else saved it, and whether it fits a group's preferences.

This is a hypothesis. If people only duplicate their Instagram posts without gaining any planning or discovery benefit, the social layer will not be compelling.

## 2. Personal map

The map is a primary product surface, not just a map embedded in a search screen.

### Map layers
Use clearly distinguishable states:
- **Want to go:** saved for the future.
- **Been there:** places the user marks as visited.
- **Recommended:** places the user publicly recommends.
- **In a plan:** places proposed for a particular group outing.
- **Friends' shared places:** items visible to the current user based on each owner's visibility settings.
- **Events/activities:** time-bound activities with a date or date range.

Avoid a confusing wall of pins. Allow filtering by category, distance/area, price range where reliable, opening time where verified, date, friend, and saved/visited status.

### Map interactions
- Tap a pin to open a place preview with name, category, photos, location, available details, who recommended it, and actions.
- Actions may include save, mark visited, recommend, share, add to a collection, and add to a group plan.
- Let the user switch between map and list view.
- Offer a search field and filters.
- Show data freshness or source for important details where possible.
- Provide a list alternative for accessibility and for users with poor network conditions.

### Friend visibility
There are three separate concepts:
1. **Shared place activity:** places a friend saves, recommends, or marks visited and has chosen to share.
2. **Upcoming plans:** plans a friend has chosen to share or invited the user to.
3. **Live location:** where a person is right now. This must be a separate, opt-in feature, not implied by following.

Do not label a saved pin as proof the person physically visited the place. A “visited” marker should be user-declared unless the product later has a transparent, reliable check-in mechanism.

## 3. Discovery and search

Users should discover places, activities, and events through:
- Search by name or category.
- Map browsing and list results.
- Recommendations from people they follow.
- Collections and curated lists.
- Local trending or popular places, where evidence supports the label.
- Time-based discovery, such as “this weekend.”
- Categories such as restaurants, cafés, nightlife, sports, arts, events, outdoor activities, shopping, wellness, and other locally validated categories.
- Search filters such as location/area, category, price indication, group suitability, and date.

Never present sponsored ranking as organic popularity. Avoid “trending” labels unless there is a clear, explainable basis.

### AI-assisted discovery (later or narrow MVP experiment)
AI could help users express intent in natural language:
- “Find a low-cost place for six friends on Saturday.”
- “Suggest a date plan near this area.”
- “Show activities indoors if it rains.”
- “Which saved places fit a birthday outing?”

AI should retrieve from verified or clearly sourced venue/event data and explain uncertainty. It must not invent a venue, current opening hours, price, availability, safety status, or event date. If data is missing, say so and offer a way to verify.

## 4. Posts and recommendations

### Place-linked post
A post may include:
- Text, optional photo/video, and a linked place or event.
- A post type such as recommendation, visited experience, “want to try,” question, or upcoming plan.
- Optional tags like budget, ambience, group size, date-friendly, family-friendly, accessibility, or other useful descriptors.
- Visibility: public, followers, selected friends/group, or private draft.
- Reactions, comments, save, share, and add to plan.
- Optional edit/delete and reporting tools.

### “Excited to go” posts
Users can post that they are excited about a place, event, or activity they want to try. This should not be confused with a confirmed booking or confirmed attendance. Provide actions such as:
- Save this place.
- Ask to join / express interest.
- Add to a plan.
- Share with a friend.
- Open event details.

### Recommendations with context
Encourage users to explain why they recommend something: price, ambience, food, accessibility, group suitability, or personal experience. A short, specific note can be more useful than a generic rating.

Do not require users to write long reviews. A fast recommendation flow should be possible.

## 5. Feed

The feed should be more actionable than a conventional photo feed. Candidate feed items:
- A person you follow recommended a place.
- A friend saved a new place and chose to share it.
- Someone published a useful collection.
- A friend is interested in an upcoming event.
- A group plan needs your vote.
- An event is approaching and a friend shared it.
- A user posted a recent experience at a place.

Each relevant item should have clear actions: save, open map, view details, comment, share, add to plan, or respond to an invitation.

Feed controls:
- Following feed, discovery feed, and plan/invitation activity may be separate tabs or filters.
- Users can mute people, hide topics, and control what appears.
- Avoid engagement bait and unnecessary notifications.
- Sponsored content must be labelled and limited.

## 6. Importing places from Instagram, TikTok, and other apps

### Desired user experience
A user sees a venue or activity in a social app, shares the post/link to this product, and the app helps turn it into a place card or saved pin. They can then:
- Confirm or correct the detected venue.
- Save it to their map.
- Add a note or collection.
- Send it to a friend or group plan.
- Compare it with other options.

### Technical and policy reality
Do not assume full access to Instagram or TikTok content, private posts, captions, comments, or place metadata. API access and terms can change, and arbitrary URL scraping may be blocked or prohibited. Design multiple paths:
1. Share-sheet / “share to app” flow if supported by the platform and operating system.
2. Paste-link flow.
3. User-entered place name or address.
4. Manual search and match.
5. Optional image/screenshot-assisted extraction only with user consent and appropriate handling.

The import process should show the extracted result and ask the user to confirm it. If the app cannot reliably identify the place, it must not silently create a wrong pin. Preserve the source link so the user can reopen the original content when allowed.

Do not download or republish other creators' media without permission. Store only the metadata needed for the feature and respect source-platform rules.

## 7. Collections and shared lists

Users can create collections such as:
- “Places I want to try.”
- “Affordable date ideas.”
- “Lagos cafés with good workspaces.”
- “Ideas for my birthday.”
- “Things to do with visiting friends.”

Collection options:
- Personal/private, followers, link-shared, or group-only.
- Add/remove/reorder items.
- Short descriptions and cover image where permitted.
- Share link or invite friends to collaborate.
- Add an item directly to a group plan.

A shared collection is a low-complexity MVP alternative to building full group planning immediately.

## 8. Groups and group chat

### Group creation
A user can create a group for a particular outing or recurring circle, invite people they follow or share an invite link, and set a name or purpose. Examples: “Saturday outing,” “Birthday plans,” or “Football crew.”

Being followed does not automatically grant someone access to a private group. Membership requires an invitation or explicit join action.

### Group space
The group may contain:
- Members and invitation status.
- A chat/discussion thread.
- Proposed places and activities.
- Shared collection/shortlist.
- Votes and poll results.
- Proposed date/time and final decision.
- Event links, venue details, notes, and map.
- Status: brainstorming, deciding, planned, completed, cancelled.

### Chat
A chat should support the group-planning job without trying to replace WhatsApp for all communication. MVP options include a lightweight discussion thread or plan comments. A dedicated real-time chat adds complexity (message delivery, moderation, notifications, blocking, retention, abuse handling, and reliability), so it should be staged deliberately.

Users should be able to report messages, block users, leave a group, and control notifications. Define who can invite people and whether links can be revoked.

## 9. Proposals, voting, and decision-making

A group member can propose a place or event by:
- Searching in the app.
- Choosing a saved item.
- Importing/pasting a link.
- Adding a manual suggestion if the place is not yet listed.

A proposal card should show enough information to compare options: name, area, available price information, date/time if relevant, source, who suggested it, and the reason it was suggested.

Voting:
- Members vote for an option or indicate interest.
- Optionally allow “not available” or “not my preference.”
- Show vote totals and the deadline if set.
- Let the organiser choose whether one vote per member is allowed and whether votes can be changed.
- Do not equate votes with confirmed bookings.

Once a decision is made, the plan can be marked as selected and show the next actions: open directions, visit official site, book externally (later), or share details with the group.

## 10. Event and activity pages

A future event card/page may include:
- Title, organiser, venue, location, date/time, category, description, age restrictions where applicable, price range, ticket link, accessibility information, and source.
- Save, share, add to plan, and indicate interest.
- Clear labels for unverified or organiser-submitted information.
- Last-updated information when feasible.

In early versions, event pages may link to the organiser or ticketing provider rather than selling tickets directly. Do not imply that a ticket has been purchased in this app if the transaction happened elsewhere.

## 11. Notifications

Potential notifications:
- Someone invited you to a group.
- Your vote is needed.
- A plan has been updated.
- Someone commented on your post or recommendation.
- Someone followed you (configurable).
- A friend shared a place or event with you.
- A saved event is approaching (only if event data is reliable and the user opted in).

Notification principles:
- Avoid sending notifications for every low-value action.
- Provide per-category controls.
- Do not reveal private plans or location details in lock-screen notification text.
- Respect quiet hours and user preferences where supported.

## 12. Reporting, blocking, and moderation

Users should be able to report profiles, posts, comments, imported content, and inappropriate group behaviour. Blocking should prevent unwanted interaction and hide relevant content as expected. Build basic moderation workflows before opening public posting widely.

## 13. Accessibility and low-connectivity considerations

- Provide list alternatives to maps.
- Support loading states and graceful empty states.
- Avoid map-only critical actions.
- Compress media and avoid unnecessary autoplay.
- Handle intermittent connections and retries.
- Make it clear when content has not loaded or is stale.
- Design for a range of device sizes and practical mobile data use.
