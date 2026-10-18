# NOW Visual Identity Exploration

**Status:** Exploration brief — proposed directions only. No palette, font, or component styling is approved by this document.

## Context and constraints
- Chosen visual personality: **warm, bold, and premium** (decision recorded 2026-10-18).
- NOW is a social map of places, starting in Lagos. Trustworthy visitor photos, real verdicts, optional spend-per-head information, and people whose taste users trust are central.
- The existing Home-screen decision in `docs/decisions/0003-home-screen.md` favors a day-aware **Tonight / This weekend** deck, full-screen visitor photography, vibe tags, a clear share action, and a map one tap away. Preserve that product direction while exploring visual identity.
- The existing `prototypes/design-directions` exploration includes four directions: Electric Lagos, Tropical Editorial, Group Chat, and Street Archive. Reuse and refine this exploration rather than creating a disconnected design system.
- The app is Expo / React Native. HTML prototype styling is for exploration only; eventual choices must be feasible and accessible in the native app.
- Keep the product’s trust rules visible in design: venues may pay for clearly labeled visibility, never for a better verdict; don't use color alone to convey Worth it / Mid / No.

## Recommended composition to test (not yet decided)
Use **Tropical Editorial** as the leading visual reference: strong place photography, editorial hierarchy, considered typography, and a warm base. Borrow only restrained details from **Street Archive**—local specificity, subtle map/print cues, and a feeling of real places rather than generic stock imagery. Keep the map interaction practical and easy to reach.

Why this blend:
- Warmth comes from photography, human language, and a welcoming surface color.
- Boldness comes from confident type, a recognizable accent, and clear verdict treatments.
- Premium quality comes from spacing, image discipline, consistency, and restraint.
- Editorial presentation can make the product feel distinctive without obscuring practical details or turning every screen into a magazine cover.

## Palette routes to compare

These are starting hypotheses to test on the same realistic Home and place-card content, not selected brand colors. Verify contrast before adopting any combination.

### Palette A — Warm Market
- Base: warm ivory / oat
- Text: deep ink
- Primary accent: vivid tomato or warm vermilion
- Supporting accent: muted olive
- Character: inviting, energetic, food-and-culture friendly
- Risk to test: can feel like a restaurant delivery app if the red/orange is overused

### Palette B — Palm Editorial
- Base: soft cream
- Text: deep evergreen or charcoal
- Primary accent: rich palm green
- Supporting accent: restrained tangerine
- Character: locally grounded, confident, contemporary
- Risk to test: green is common in Nigerian brands; typography, photography, and accent discipline must make NOW recognizable

### Palette C — After-hours
- Base: warm pale neutral with a deep plum/near-ink option for selected surfaces
- Text: deep ink on light surfaces
- Primary accent: mango or amber
- Supporting accent: muted berry
- Character: nightlife-aware, expressive, premium
- Risk to test: can become too dark or nightlife-only for daytime discovery

## Evaluation method
Apply all three routes to the same mobile screen content and compare:
1. Readability and accessible contrast, including verdict labels.
2. Whether the place photo remains the hero without overwhelming the useful details.
3. Distinctiveness at a glance, especially in a crowded feed.
4. Fit for daytime food, casual hangouts, events, and nightlife—not just one category.
5. How well it supports both the day-aware Home deck and map/search surfaces.
6. Implementation simplicity and consistency across Expo components.

## Non-negotiable interface behavior
- Worth it / Mid / No must remain readable and distinguishable without color alone; use words and consistent shapes/icons where useful.
- Place name, location, visitor evidence, and spend estimate must not be buried by decoration.
- Mark paid visibility clearly; never visually imply that payment improves a verdict.
- Use authentic place photography and realistic Nigerian place names/content in reviews.
- Avoid excessive gradients, glass effects, shadows, pill-shaped everything, noisy textures, and decorative map pins.
- Keep the map one tap away as a practical tool; do not let the visual direction silently change the Home-screen product decision.

## Next design task
Inspect the existing four-way prototype, then create a side-by-side palette comparison using one shared Home-screen layout and the same place data. Recommend a route with reasons, but leave it proposed until the owner chooses it. Then narrow typography to two well-supported options and test the combined direction on a realistic mobile screen.
