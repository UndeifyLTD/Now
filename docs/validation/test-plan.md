# NOW test plan

**Status:** Pass marks locked by Isaac on 2026-10-13. Tolu may challenge them until the test starts; after that they are frozen, because changing them afterwards defeats the test. Start date: Isaac will set it on 2026-10-14. Junior recommends after the DPCO gate on 30 Nov.

This plan combines our concierge test (research report, section 7) with the method from the ChatGPT market analysis (`docs/research/external/`). Its rule: **don't ask people whether they like the idea; measure whether they change what they do.**

## Before starting
1. **Pick the zone by who we can actually recruit** (decision 0002). Lekki/VI is the default. Isaac and Tolu each list the friend groups they can bring in.
2. **Recruit 8–12 real friend groups** of 4–8 people (about 30–60 people). They should be people who go out at least twice a month.
3. **Seed about 40 places in the zone** with honest NOW-team visits: photo, verdict, what we paid, vibe and practical tags. Include outing spots, not only food and drink.
4. **Interview 20–30 people** from the groups being recruited (added 2026-10-13 from Tolu's brief, doc 07; this step doesn't change the pass marks).
   - Ask about real recent behaviour, never "would you use this?". For example:
     - "Tell me about the last time your group decided where to go."
     - "Where did the idea come from? Show me how you saved or shared it."
     - "How many apps or chats did you use? What caused delay?"
     - "Did the group actually go? If not, why?"
     - "What has to be true before you trust a recommendation?"
   - Ask them to show their phone (saved Reels, WhatsApp threads, Maps lists) rather than describe it.
   - Notes stay in the private sheet with no names, never in the repo or the vault.
5. **Pass marks:** locked below. Tolu's last chance to challenge them is before day 1.

## Phase 1: concierge test, weeks 1–2, no code
We run NOW by hand through ordinary WhatsApp. No Business API bot.
- **Every Tuesday:** a "New this week" message with honest round-ups.
- **Every Thursday:** each group gets "This weekend": 3 picks with a photo, price-per-head range, worth-it verdict, vibe, dress code and transport.
- **Groups decide** by voting in a simple form or poll.
- **On Monday after a visit,** we ask each person: worth it / mid / no, plus a price bucket.
- **Anyone can paste a Reel or TikTok link to us,** and we turn it into a card for their group.

## Phase 2: WhatsApp vs prototype, weeks 3–4
This needs a clickable prototype or a minimal app.
- Split the groups in two:
  - **Half plan their outing the usual way**, in their own WhatsApp group with Reels and debate.
  - **Half plan it through the prototype**, using the "Send to the group" vote link.
- Then swap for the second weekend, so every group tries both.
- Compare:
  - time to decide
  - whether the outing happened
  - whether people want to plan the next one with NOW

## The six measures and pass marks (locked 2026-10-13)

| Measure | Question | Pass mark |
|---|---|---|
| Activation | Does a new user find and save or send a useful place in their first session? | 60% or more of new users |
| Group conversion | Do people create shared plans and invite friends? | 30% or more of active users send to a group within 2 weeks |
| Plan completion | Do groups actually go where they chose? | 40% or more of plans end in a visit, and NOW beats the WhatsApp baseline |
| Repeat use | Do users come back to discover or plan another outing? | 40% or more still active in week 4 |
| Contribution | Do visitors add useful verdicts, prices and photos? | 25% or more of visits get a "Did you go?" answer |
| Referral | Do users bring friends without being paid to? | 20% or more of users bring at least 1 friend unprompted |

Also track:
- the share of people who say the honest verdict changed where they went (pass: 30% or more)
- in phase 2, the share who prefer NOW for their next plan (pass: 50% or more)

## Decision at the end
- **Continue to build:** 4 or more of the six measures pass, including **repeat use** and **plan completion**.
- **Change the approach:** 2–3 pass. Find the step where people drop off and test again once.
- **Kill:** repeat use is under 25% in week 4, or plan completion doesn't beat WhatsApp.

## Rules during the test
- No live location.
- Verdicts are published at least 24 hours after the visit.
- No receipts are collected.
- Participants' names and numbers stay in a private sheet, never in the repo or the vault.
