# NOW test plan

> **Tolu proposes replacing this test with a private beta of the app** (decision 0006, `beta-plan.md`, 2026-10-13). Until Isaac agrees, this plan stands.

**Status:** Pass marks locked by Isaac on 2026-10-13, then changed by Isaac the same day, before the test started, when he deferred groups, voting and link pasting from the MVP (decision 0003, "Isaac's changes"). Tolu may challenge them until the test starts; after that they are frozen, because changing them afterwards defeats the test. Start date: Isaac will set it on 2026-10-14. Junior recommends after the DPCO gate on 30 Nov.

This plan combines our concierge test (research report, section 7) with the method from the ChatGPT market analysis (`docs/research/external/`). Its rule: **don't ask people whether they like the idea; measure whether they change what they do.**

The test checks the MVP as it now stands: a deck of honest picks, save, a plain share link, "Did you go?" and friends' verdicts. There are no groups or votes inside NOW, and no link pasting.

## Before starting
1. **Pick the zone by who we can actually recruit** (decision 0002). Lekki/VI is the default. Isaac and Tolu each list the friend groups they can bring in.
2. **Recruit 8–12 real friend groups** of 4–8 people (about 30–60 people), adults only. They should be people who go out at least twice a month. We recruit whole friend groups because friends' verdicts only work when friends are on NOW together.
3. **Seed about 40 places in the zone** with honest NOW-team visits: photo, verdict, what we paid, vibe and practical tags. Include outing spots, not only food and drink. The team follows the writing and evidence rules in decision 0004.
4. **Interview 20–30 people** from the groups being recruited (added 2026-10-13 from Tolu's brief, doc 07; this step doesn't change the pass marks).
   - Ask about real recent behaviour, never "would you use this?". For example:
     - "Tell me about the last time your group decided where to go."
     - "Where did the idea come from? Show me how you saved or shared it."
     - "How many apps or chats did you use? What caused delay?"
     - "Did the group actually go? If not, why?"
     - "What has to be true before you trust a recommendation?"
   - Ask them to show their phone (saved Reels, WhatsApp threads, Maps lists) rather than describe it.
   - Notes stay in the private sheet with no names, never in the repo or the vault.
5. **Pass marks:** below. Tolu's last chance to challenge them is before day 1.

## Phase 1: concierge test, weeks 1–2, no code
We run NOW by hand through ordinary WhatsApp, one-to-one with each participant. No Business API bot.
- **Every Tuesday:** a "New this week" message with honest round-ups.
- **Every Thursday:** each person gets "This weekend": 3 picks with a photo, price-per-head range, worth-it verdict, vibe, dress code and transport. They decide with their friends however they normally do.
- **On Monday:**
  - "Did you go anywhere from this week's picks?" For each visit: worth it / mid / no, plus a price bucket.
  - "Better or worse than [another place you called worth it]?" Optional. It tells us whether people want a ranked list (decision 0003, rating in two steps).
  - "Did you send any of this week's picks to anyone? How many people?"

## Phase 2: prototype, weeks 3–4
A clickable prototype or minimal app with the deck, save, a share link and "Did you go?". No groups, no votes.
- Everyone uses the prototype for both weekends.
- Compare weeks 3–4 with weeks 1–2:
  - share rate
  - visit rate
  - whether people would use NOW to pick their next outing

## The six measures and pass marks (locked 2026-10-13, changed by Isaac 2026-10-13 before day 1)

| Measure | Question | Pass mark |
|---|---|---|
| Activation | Does a new user find and save or send a useful place in their first session? | 60% or more of new users |
| Share rate | Do people send NOW places to their friends? | 30% or more of active users share at least one place within 2 weeks |
| Visit rate | Do people actually go to places they found on NOW? | 40% or more of places a user saved or shared get a "Did you go?" yes within 2 weeks |
| Repeat use | Do users come back to discover another outing? | 40% or more still active in week 4 |
| Contribution | Do visitors add useful verdicts, prices and photos? | 25% or more of visits get a "Did you go?" answer |
| Referral | Do users bring friends without being paid to? | 20% or more of users bring at least 1 friend unprompted |

Previously (locked earlier on 2026-10-13): "Group conversion: 30% or more send to a group within 2 weeks" and "Plan completion: 40% or more of plans end in a visit, and NOW beats the WhatsApp baseline". Replaced because groups and voting are no longer in the MVP.

Also track:
- the share of people who say the honest verdict changed where they went (pass: 30% or more)
- in phase 2, the share who would use NOW to pick their next outing (pass: 50% or more)
- how many people answer the optional "better or worse" question (no pass mark; it decides whether ranking gets built)

## Venue interviews, weeks 1–4 (added 2026-10-13)
The concept research planned these; they had dropped out of this plan.
- Interview 10 venues in the zone, only after that venue's verdict has been published, so the interview can't influence it.
- Ask how they pay influencers today, how much, and how they judge whether it worked. Then: "Would you pay to be shown on NOW if your verdict stays, even when it's bad?"
- **Gate for the business model (roadmap stage 4):** at least 3 of the 10 say yes at a stated price.
- Never accept food, drinks or payment during an interview (open question T4).

## Decision at the end
- **Continue to build:** 4 or more of the six measures pass, including **repeat use** and **visit rate**.
- **Change the approach:** 2–3 pass. Find the step where people drop off and test again once.
- **Kill:** repeat use is under 25% in week 4.

## Rules during the test
- No live location.
- Verdicts are published at least 24 hours after the visit.
- No receipts are collected from participants. The team keeps its own receipts as evidence (decision 0004).
- Participants' names and numbers stay in a private sheet, never in the repo or the vault.
- Participants' verdicts are never shown to venues with names attached (decision 0004, R1).
