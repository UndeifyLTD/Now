# Social Discovery & Planning App — Product Handoff

This package is the working product brief for a social app built around places, activities, friends, and plans. It is intended to be given to Claude (or another product/design/engineering assistant) as shared context for ongoing product planning.

## What is in this package

- `docs/01-product-vision.md` — vision, problem, audience, principles, and positioning
- `docs/02-product-scope-and-features.md` — detailed feature descriptions and expected behaviour
- `docs/03-core-user-flows.md` — key journeys and interaction flows
- `docs/04-mvp-and-roadmap.md` — staged build plan prioritising user growth and retention before monetisation
- `docs/05-privacy-safety-and-trust.md` — location privacy, permissions, moderation, and trust requirements
- `docs/06-data-model-and-technical-considerations.md` — conceptual entities, integration/import options, and implementation notes
- `docs/07-success-metrics-and-validation.md` — product hypotheses, metrics, and validation experiments
- `docs/08-monetisation-later.md` — future business model, intentionally separated from the user-first MVP
- `docs/09-design-reference-guidance.md` — how to use the Kona screenshots as inspiration without copying its product or visual identity
- `reference_images/README.md` — instructions for adding your screenshots

## Product summary

A social network for discovering places and activities, seeing what people you trust recommend, saving places to a personal map, and turning inspiration into plans with friends. Users can follow people, share place-linked posts, import places they find on social platforms, create group plans, discuss options in chat, vote, and coordinate an outing.

The product should first prove that it helps people discover and actually do things together. Business promotion, ticketing, bookings, and paid business tools come later, after user engagement and trust are established.

## Important product boundaries

1. **Do not assume the app has live location access by default.** A map of saved/visited places is different from a person's current real-time location. Live location must be explicit, opt-in, time-limited, and easy to stop.
2. **Do not treat social-platform imports as guaranteed APIs.** TikTok and Instagram link import may be limited by platform permissions and changing policies. Plan a reliable manual/share-sheet fallback.
3. **Do not build every feature at once.** Follow, save, post, feed, collections, and a lightweight group-planning flow are more important than complex booking or a full event marketplace at launch.
4. **Do not monetise by making the social feed untrustworthy.** Sponsored content must be labelled and must not masquerade as a friend's genuine recommendation.
5. **Kona screenshots are reference material only.** Use them to discuss patterns, information hierarchy, and interactions. Do not reproduce its exact screens, copy, branding, or proprietary assets.

## How to work with this package

Ask the assistant to:
- treat these documents as the current product context;
- identify contradictions and unresolved decisions rather than silently guessing;
- distinguish MVP requirements from later ideas;
- challenge assumptions with evidence and user research;
- propose concrete user stories, acceptance criteria, wireframes, and technical architecture in separate iterations;
- keep privacy and location safety central from the beginning.

## Reference images

The screenshots mentioned by the founder were not attached when this package was generated. Put them in `reference_images/` and re-zip the folder, or upload them in the chat so a revised package can include them directly.
