# NOW — Decisions and Open Questions

This is the durable design decision log. Record explicit agreements and rationale; retain superseded decisions with context.

## Confirmed working agreements
- Focus on mobile UI/UX, HCI, mockups, prototypes, visual systems, screen specs, and prompts for design-generation AI—not writing frontend code here.
- Design for NOW's actual product and audience, not generic attractive screens.
- Explain design terms and reasoning for a product owner starting without formal design training.
- Brainstorm deliberately; avoid random questions and ungrounded choices.
- Evaluate contemporary trends critically and apply accessibility/HCI principles.
- Record decisions and flows here so future chats can resume from a shared source of truth.
- Specifications should eventually guide implementation in Expo.
- Owner authorized either connected GitHub account, including Undeify, to be used for repository changes.

## Product context
NOW helps people discover places, initially in Lagos. Concepts include real-visit photos and experiences, spend-per-person estimates, **Worth it / Mid / No** verdicts, following people whose taste users trust, saving places, and sharing experiences after visiting. Businesses should not be able to pay to change user opinions.

## Decided

### 2026-10-18 — Overall visual identity tone
- **Status:** Decided
- **Decision:** Balance **warm, bold, and premium**.
- **Reasoning:** NOW should feel welcoming and human, distinctive enough to be memorable, and polished enough to earn trust. The combination should support authentic place discovery and social taste without looking corporate, loud, or luxury-exclusive.
- **How to interpret it:**
  - **Warm:** human language, inviting photography, approachable surfaces, and clear helpful details.
  - **Bold:** confident hierarchy, memorable accents, decisive labels, and purposeful composition—not visual noise.
  - **Premium:** disciplined spacing, strong typography, considered image crops, consistency, and restraint—not expensive-looking decoration.
- **Guardrails:** Keep place information easy to scan; trust signals and verdicts must remain clear; avoid overusing gradients, shadows, pills, and decorative effects. Do not use color alone to communicate verdicts.
- **Impact:** Guides exploration of palette, typography, imagery, components, and the first-screen prototype.
- **Still open:** Exact colors, font choices, icon style, navigation, and screen layouts. These should be proposed and validated, not assumed from this tone decision.

## Proposed direction to explore
Blend **editorial and premium** presentation with **social and culture-led** discovery, while retaining the **practical clarity** of a map-first utility. The result should feel appealing and human, trustworthy and easy to scan—not generic, noisy, or trend-driven. This is a starting direction, not a final design system.

## Questions to work through
1. Which user groups and use cases should the first design prioritize?
2. What existing brand assets, colors, and UI constraints are already in the repository?
3. What should a user understand and do in the first few seconds on Home?
4. Should Home lead with map, feed, or a balanced combination?
5. Which visual references fit NOW, and what qualities should we learn from without copying?
6. Which first screen best tests the visual direction?
7. Which flows and states are essential for the prototype?

## Decision template
### YYYY-MM-DD — Decision title
- **Status:** Proposed / Decided / Superseded
- **Decision:**
- **Reasoning:**
- **Alternatives considered:**
- **Impact on screens/components:**
- **Follow-up / validation:**
