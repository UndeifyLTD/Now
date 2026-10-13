# 06 — Conceptual Data Model and Technical Considerations

This is a conceptual planning aid, not a final schema. Choose implementation details after confirming the stack and architecture.

## Core entities

### User
- id
- username
- display_name
- profile_photo_url
- bio
- interests
- account_visibility
- created_at
- status

### Follow
- follower_user_id
- followed_user_id
- status (active, pending if private accounts are supported)
- created_at

Constraints: no duplicate follow edges; users cannot follow themselves; block rules override normal visibility.

### Place
- id
- name
- category
- address/area
- latitude/longitude
- provider_place_id (when available)
- source/provider
- data_quality/status
- last_verified_at
- created_at / updated_at

Do not assume all fields are available or accurate. Preserve provenance.

### PlaceActivity
- id
- user_id
- place_id
- status (want_to_go, visited, recommended)
- note
- visibility
- created_at
- updated_at

A user may need multiple activity types for the same place, so decide whether this is a single status record or separate activity records. Avoid losing a recommendation note when the user changes their saved status.

### Post
- id
- author_id
- post_type
- text
- media references
- linked_place_id or linked_event_id
- visibility
- created_at / updated_at
- moderation_status

### Reaction / Comment
- id
- actor_id
- target_post_id or comment_id
- type/content
- created_at
- moderation_status

### Collection
- id
- owner_id
- title
- description
- visibility
- created_at / updated_at

### CollectionItem
- collection_id
- place_id or event_id
- added_by_user_id
- note
- sort_order
- created_at

For collaborative collections, define editor/viewer permissions.

### Plan
- id
- creator_id
- title
- description
- status
- proposed_date/time or date range
- area
- optional budget/group-size constraints
- visibility
- created_at / updated_at

### PlanMember
- plan_id
- user_id
- role
- membership_status
- notification_preference
- joined_at

### PlanOption
- id
- plan_id
- place_id or event_id, if matched
- source_url
- manual_title/details if unmatched
- proposed_by_user_id
- note
- status
- created_at

### Vote
- id
- plan_option_id
- user_id
- vote/interest value
- updated_at

Define whether users may vote for multiple options and change votes. Enforce one active vote per user per option if that is the chosen rule.

### Message / PlanComment
- id
- plan_id
- sender_id
- content
- created_at
- moderation/deletion status

A lightweight plan discussion can be simpler than a full direct-message system. If real-time chat is added, also design delivery status, pagination, rate limits, reporting, and retention.

### Event (later)
- id
- title
- organiser_id or source
- place_id
- start/end time
- description
- price details
- ticket_url
- verification/status
- last_updated_at

### ImportedLink
- id
- submitted_by_user_id
- source_url
- detected_source
- resolved_place_id if any
- resolution_status
- extracted metadata permitted by policy
- created_at

Store only what is needed and respect source terms.

### Notification
- id
- recipient_user_id
- type
- related entity references
- read_at
- created_at

### Block / Report
- blocker_user_id / blocked_user_id
- reporter_user_id
- target type/id
- reason
- status
- created_at

### LiveLocationShare (optional, future only)
- owner_user_id
- permitted recipient/group
- started_at
- expires_at
- stopped_at
- current location data with strict access control and short retention

Do not add this entity to the MVP unless live location is validated as necessary and the privacy model is approved.

## Important relationships

- A user can follow many users.
- A user can create many posts and collections.
- A place can be saved or recommended by many users.
- A plan has members and multiple options.
- A plan option may refer to a known place/event or a manual suggestion.
- Votes belong to a member and a plan option.
- Private data access depends on the audience, follow relationship, plan membership, blocks, and account settings.

## Access-control cases to test

- A follower cannot see private saved places.
- A non-member cannot read a private plan or its votes/comments.
- A blocked user cannot interact with or access protected profile content.
- A removed plan member cannot continue reading private group content unless the product explicitly supports retained history.
- An imported link does not bypass visibility controls.
- A private profile's posts are not exposed through search or public endpoints.
- Live location, if ever built, is available only to authorised recipients while the share is active and unexpired.

## Import pipeline

Recommended logical flow:
1. Receive a user-submitted URL or share-sheet payload.
2. Validate and normalise the URL without blindly fetching arbitrary internal/network addresses.
3. Identify the source domain.
4. Use approved API/oEmbed/metadata methods where permitted.
5. Extract only allowed metadata.
6. Try to match a venue using a place provider or user confirmation.
7. Show a preview and ask the user to confirm.
8. Store the source URL and permitted metadata.
9. If matching fails, offer manual title and place search.
10. Record error states for analytics and debugging.

Security note: protect URL-fetching systems against SSRF, malicious redirects, oversized responses, and unsafe file types. Do not fetch arbitrary user-provided URLs from privileged infrastructure without controls.

## Architecture questions to resolve later

- Target platforms: mobile app, responsive web app, or both?
- Preferred framework and backend?
- Map/places provider and cost limits?
- Authentication and social graph design?
- Realtime database/chat needs?
- Media storage and moderation approach?
- Push notifications?
- Analytics and event instrumentation?
- Search index and ranking?
- Data residency/compliance and local legal obligations?
- Which integrations are permitted and maintainable?

## Engineering principles

- Enforce authorisation on the server/database.
- Use pagination for feeds, followers, collections, and messages.
- Use stable IDs and idempotent operations where possible.
- Make link import resilient and auditable.
- Use feature flags for risky or unvalidated capabilities.
- Add analytics to core actions without collecting unnecessary personal data.
- Test permission boundaries, not just happy-path UI.
