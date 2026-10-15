# NOW private beta plan (accepted; pass marks locked)

**Status:** Accepted on 2026-10-14 (proposed by Tolu with decision 0006, accepted by Isaac). Replaces `test-plan.md`. **The pass marks below were locked on 2026-10-15** (Tolu's answer to T14 in decision 0010, agreed by Isaac); they are frozen once the beta starts and are never weakened to meet a date.

## Why a beta instead of the concierge test
The concierge test checks Isaac's model: the team sends honest picks and we measure whether people go. In 0006 NOW is a social app, so its biggest risk is different: **will people post, follow each other and come back?** A WhatsApp test can't answer that. Its rule still holds: don't ask people whether they like the idea; measure what they do.

## Before starting
1. **No fixed area** (decision 0010, 2026-10-15): the founders and founding posters seed wherever they normally go in Lagos; anyone can still post anywhere. The map is thinner everywhere, so recruit friend groups who go out together (R-01).
2. **Build the beta app** for Android and iOS: map, pins, place pages, posts with free text, follow, Saved, "Been here", share into NOW (cheap version), AI search, reports and the moderation queue. Distributed privately through Google Play internal testing; Apple TestFlight only when the yearly Apple fee is affordable (Isaac, 2026-10-15; open question E11). Built securely even though it is early: no secrets in the app, permissions checked on the server, the 0002 §6 tests that apply.
3. **Seed the area** with honest posts: about 40–80 from the founders and 5–10 founding posters, using the low-cost plan in decision 0007 (accepted). Founding posters join at least 14 days before day 1 and are left out of every measure.
4. **Recruit 8–12 real friend groups** of 4–8 adults (about 30–60 people) who go out at least twice a month. **At least half the testers must come from beyond the founders' close friends** (R-31).
5. **Interview 20–30 of them** about how they really picked their last outing (questions in `test-plan.md`, "Before starting" step 4).
6. **Participant notice** and data deletion date (legal items 1 and 2).
7. ~~Lock the pass marks.~~ Done 2026-10-15 (T14).

## Running it: 4 weeks
- Everyone uses the app as they like. The team keeps seeding new places weekly.
- No prompts to post beyond the app's own notifications, so the numbers mean something.
- The team checks reports, held posts and flagged rating bursts every day and records review time. Flagged beta ratings stay visible and in totals while under review (FR-POST-13, FR-POST-17, EC-78).

## Measures and pass marks (locked 2026-10-15)

"Active" means a tester opened the app and did at least one action that week (a follow, save, post, comment or search).

| Measure | Question | Pass mark |
|---|---|---|
| Activation | In their first session, do people follow someone, save a place or post? | 60% or more |
| Posting | Do people post? (most apps: under 5% ever post) | 30% or more post at least once within 2 weeks |
| Following | Do people build a network? | 50% or more follow at least 3 people |
| Saves | Do people use NOW to keep places they want to try? | 40% or more save at least 3 places by week 4 |
| Repeat use | Do people come back? | 40% or more still active in week 4 |
| Referral | Do people bring friends without being paid to? | 20% or more bring at least 1 friend unprompted |

Also track (no pass mark):
- the share of photos that carry usable location, **separately for Android and iOS** (Android's photo picker may strip it), and how often the photo-location check says "matches" or "far away" (FR-POST-20, decision 0011)
- the share of people who say a post on NOW changed where they went
- how often sharing from TikTok or Instagram is used, and how often the place was found
- how often AI search is used, and whether results were real places
- the share of posts that include a price per head (it is optional; if few people give one, the price line on pins stays empty)
- moderation time per week, and the number of reports and held posts

## Decision at the end
- **Continue to build:** 4 or more pass, including **posting** and **repeat use**.
- **Change the approach:** 2–3 pass. Find where people drop off and test again once.
- **Kill:** repeat use is under 25% in week 4, or under 10% of people post.
- **Who and when (T13):** both founders decide at a meeting in the week after week 4, using the locked pass marks and signing the result. If they disagree, the marks decide.

## Rules during the beta
- No live location. Posts show the date, never the time, and appear after a timer the member picks (about 1 hour by default; decision 0010, FR-POST-19).
- No freebies (T4): founders, team and founding posters never post about a place that gave them anything free; if offered, they decline or pay.
- Places participants add show only to them and their friends until the team checks them.
- Adults only.
- Participants' names and numbers stay in a private sheet, never in the repo or the vault.
- Beta data is deleted on the fixed date unless participants move to the public app.
