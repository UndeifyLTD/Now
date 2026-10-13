# Prompt to give Claude with this ZIP

Read the entire `docs/` folder before proposing implementation details. Treat it as the current product context, but do not assume every described feature belongs in the first release.

I want you to act as a rigorous product partner, not merely agree with the concept. The product is a social discovery and group-planning app for places and activities. Its user-first loop is: follow people → discover recommendations → save/import places → create a group plan → shortlist and vote → decide and go → share useful feedback.

Please work in this order:

1. Summarise the product in your own words and identify contradictions or missing decisions.
2. Separate features into MVP, next phase, later, and explicitly out of scope.
3. Challenge the concept against existing products such as Corner, Beli, Spot, Instagram/TikTok, WhatsApp, Google Maps, and relevant local event/discovery products. Do not claim differentiation without evidence.
4. Recommend the narrowest initial audience and launch community that can make the network useful.
5. Design the core user journey and screen inventory.
6. Review the Kona screenshots in `reference_images/` if present. Extract interaction lessons without copying branding or exact layouts.
7. Create a product requirements document with user stories, acceptance criteria, edge cases, privacy requirements, analytics events, and dependencies.
8. Identify the riskiest technical assumptions, especially place data, map provider costs, Instagram/TikTok link importing, location privacy, notifications, and group chat.
9. Propose a staged technical architecture only after clarifying the intended platform and existing codebase.
10. Propose experiments to test whether this is better than the current workflow of social media + WhatsApp + maps.

Be candid. Prioritise actual user value and learning over feature volume. Do not add bookings, monetisation, live location tracking, or AI features to the MVP automatically. Explain trade-offs and ask focused questions only when a decision genuinely blocks progress.
