# Open questions

The queue of NOW questions not yet decided, mapped on 2026-10-13. Each has an ID, an owner and what it blocks. When one is answered, write a decision record in [decisions/](decisions/) or update the relevant document, then delete it here (keep the ID unused). Legal questions live in the [legal action list](legal/legal-action-list.md), not here. The plan they feed is the [roadmap](roadmap.md).

Already queued elsewhere and not repeated here: Tolu's answers on 0001–0005, his last chance to challenge the test's pass marks, and Isaac's test start date.

Answered on 2026-10-13 and removed: T6 and T7 (no groups or voting in the MVP, 0003), T12 (venue interviews are in the test plan), P1 (rating in two steps, 0003), P11 (link pasting deferred, 0003), B4 and B5 (0005).

## Tolu's answers (2026-10-13), waiting for Isaac
Decision 0006 records Tolu's answers to: T5 (adults only), P2 (keep the buckets), P3 (follow, friends = both follow each other), P4 (contacts only if the user chooses), P5 (no events), P8 (Android and iOS), P9 (English), P10 (faces not hidden), P11-style share-in (cheap version in), B1–B3 (no money for now), B6 (NOW first, Lingora on hold), and the beta replacing the concierge test. Each stays here until Isaac agrees, then it is deleted. Also settled by Tolu in 0006: a 1-hour default delay before a post shows, new places visible only to the adder and their friends until checked, and the tech stack chosen before the beta (E1–E5 move up). Still open from 0006: the beta pass marks.

## 1. Before the concierge test starts (day 1)

- **T1. Who runs the test, and what comes off the list to make room?** The test is manual: about 40 seed visits, a Tuesday round-up, Thursday picks for 30–60 people, Monday "Did you go?" follow-ups, 20–30 interviews and 10 venue interviews. It runs alongside the DPCO calls (to the 30 Nov gate), Lingora and the open ShiftOS findings. The concept research recommended no NOW work before 30 Nov unless something else is dropped. Estimate the weekly hours, then name the owner of each task. Owner: Isaac, Tolu. Blocks: the start date.
- **T2. Which friend groups can each of you actually recruit, and where do they go out?** This decides Lekki/VI or Yaba/mainland for the first test (0002 section 3). Each founder lists real groups (no names in the repo). Owner: Isaac, Tolu. Blocks: the zone, seeding.
- **T3. Who pays for the seed visits, and how many?** 40 visits at the ₦15–25k per head range used as the example in 0003 comes to roughly ₦600k–1M for one person per visit, plus transport (a Junior estimate, not a quote). Options: fewer places (for example 20), counting the founders' normal outings, mixing in free or cheap outing spots, or a set test budget. Owner: Isaac. Blocks: seeding, the start date.
- **T4. The rule for the team's own verdicts.** The team never takes a free meal or payment from a venue it rates, or always discloses it on the card. Junior recommends never, because a disclosed freebie still looks like the influencer problem we are fixing. Owner: Isaac, Tolu. Blocks: seeding.
- **T5. Minimum age for test participants.** 0002 assumes campus users may be under 18, and under Nigerian law anyone under 18 is a child (parental consent rules). Junior recommends 18+ only for the test. Owner: Isaac. Blocks: recruiting.
- **T8. Which WhatsApp number runs the test?** A dedicated SIM keeps founders' personal numbers out of 60 people's phones and survives a founder leaving the test. Who holds it, and is two-step verification on? Owner: Isaac. Blocks: day 1.
- **T9. Where does the participant sheet live, and who can open it?** The test plan keeps names and numbers in a private sheet. Name the tool, give access to the two founders only with two-factor sign-in, and set the deletion date (legal item 2). Owner: Isaac. Blocks: recruiting.
- **T10. Who builds the phase 2 prototype, and with what, by the end of week 2?** It needs the deck, save, a share link with a preview card, and "Did you go?" (no groups or votes). It is a throwaway, not production code (see the roadmap's rules), but it is still built securely: no secrets in it, minimum data. Owner: Tolu. Blocks: phase 2.
- **T11. Do participants get anything for taking part?** Paying people distorts the referral and repeat-use measures. Junior recommends nothing beyond the picks themselves, or a small thank-you after the test ends. Owner: Isaac. Blocks: recruiting.
- **T13. Who decides continue, change or kill at the end, and when?** The rules are in the test plan. Name the meeting date and that both founders sign the result. Owner: Isaac, Tolu.

## 2. Product

- **P2. Are the price buckets right for Lekki/VI?** 0003 uses under ₦10k, ₦10–20k, ₦20–35k, ₦35k+. Niibow uses under ₦10k, ₦10–50k, ₦50–100k, ₦100k+. If many Lekki/VI spots sit above ₦35k per head, the top bucket hides the difference between ₦40k and ₦120k. Check against the seed visits. Owner: Junior proposes after seeding. Blocks: the prototype.
- **P3. Friends or followers?** 0002 talks about friends (mutual). 0003 shows "NOW tastemakers" to people with no friends yet, which means following people you don't know. Tolu's brief is built on following. Decide: mutual friends only, followers only, or friends plus a few verified tastemakers. Owner: Tolu, Isaac. Blocks: the prototype, privacy design.
- **P4. Do we ask for phone contacts to find friends?** It is the fastest way to fill "Your people" but uploads other people's numbers. If yes: opt-in, numbers hashed, never stored raw (legal item 9). Owner: Tolu. Blocks: build.
- **P5. Are pop-ups and events in version 1?** 0002 puts pop-ups in v1 as outing spots. The concept research said "not in v1: events", and Tolu's brief defers events. A pop-up has a date, so it is an event. Decide whether v1 has dated items. Owner: Isaac, Tolu.
- **P6. Who are the ambassadors, and what are their rules?** 0002 and 0003 mention ambassadors and tastemakers. Are they paid by NOW, can they take anything from venues, do their verdicts get a label? The trust rule needs an answer. Owner: Isaac.
- **P7. How does a venue prove it owns a listing?** The complaint path is set in 0004 (R7: claim, one reply per verdict, report errors and suspicious ratings). Still open: how claiming is verified (a call to the venue's public number? a code sent to it?), where the reply shows, and who checks it before it goes live. Owner: Tolu. Blocks: vendor sales.
- **P8. Android app, web app, or web first?** The research says Android first (about 82% of phones). The vote page is web anyway. A web-first version could launch faster on low-end phones, with an Android app later. Owner: Tolu, Isaac. Blocks: the tech stack.
- **P9. Language and tone.** 0003 uses Pidgin ("where we dey go?"). Is the app copy English, Pidgin, or English with Pidgin flavour? Owner: Isaac.
- **P10. Photos with people in them.** Visitor photos inside venues will show strangers' faces. Every photo is checked before it shows (0004 R2); do we also blur faces, ask for place-only photos, or remove on request? (Legal item 10.) Owner: Tolu.
- **P12. Do we use Lingora's review loop for NOW decisions** (at least three independent edge-case passes before a decision is locked; Lingora 0025–0027)? Owner: Isaac.

## 3. Business

- **B1. What does a vendor pay for, and how much?** 0002 lists what vendors can buy: a Promoted label, a featured slot, offers, event pushes, visitor insights. No price or format is set. Use the venue interviews (T12). Owner: Isaac. Blocks: revenue.
- **B2. When do vendor sales start?** 0002 lets them start in Lekki/VI. Tolu's brief says not until users are proven. Selling early brings money but invites pressure on verdicts while the user base is small. Owner: Isaac, Tolu.
- **B3. How do vendors pay us?** A Nigerian payment provider (Paystack, Flutterwave), invoices, VAT. Shared with the company's tax set-up (legal item 18). Owner: Isaac.
- **B6. Where does NOW sit against Undeify's other work after the test?** If it passes, what pauses: Lingora's sprint, ShiftOS, the DPCO product? Owner: Isaac.

## 4. Platform and engineering (after the test says continue)

- **E1. Tech stack and hosting region.** Hosting outside Nigeria is a cross-border transfer under the NDPA (legal item 12). Owner: Tolu, Isaac.
- **E2. Map provider and cost.** The map is one tap away, not the home screen (0003), but it still needs tiles and directions. Compare Google Maps Platform, Mapbox and self-hosted open tiles on cost per user and data use. Owner: Tolu.
- **E3. SMS sign-in provider and cost per code.** Compare Nigerian SMS providers (0003). Also: a WhatsApp code as a cheaper channel? Owner: Tolu.
- **E4. Account recovery that survives a SIM swap** (0003). Owner: Tolu.
- **E5. Place data pipeline.** Import Overture, merge duplicates (Shiro and Yellow Chilli each appear twice), add new openings by hand weekly, attribute per `data/NOTICE.md`, and re-check the licence each release. Owner: Tolu.
- **E6. Public place pages and share previews.** What the page and the WhatsApp preview show (photo, price per head, worth-it rate), caching, and that nothing about the sharer or any rater leaks (0002 section 6, 0004 R1). The vote page is deferred with groups. Owner: Tolu.
- **E7. Moderation tooling.** The review queue for held ratings (0003 anti-gaming), reports, blocks and vendor replies. Owner: Tolu.
- **E8. Open source.** Parked in 0002 because of the AI-cloning concern. Revisit before any public release. Owner: Isaac, Tolu.

## 5. Operations

- **O1. Who handles reports, held ratings, photo checks (0004 R2) and vendor replies, and how fast?** Includes the target time for fixing a factual error a venue reports (0004 R7). Owner: Isaac, Tolu.
- **O2. Where do new openings come from each week?** Curator lists (Lagos Weekender, EatDrinkLagos) are leads only; we visit and write our own words, never copy theirs. Owner: Isaac.
- **O3. Support channel for users and vendors** (an email address on a domain we control). Owner: Isaac.
