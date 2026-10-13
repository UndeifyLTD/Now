# Review of Tolu's social discovery brief

**Status:** Reviewed by Junior on 2026-10-13. Isaac approved the adopt list the same day. The changes are proposed in decision 0002 (section 6) and the test plan; Tolu may challenge them.

## What it is
On 2026-10-13 Tolu sent Isaac a product brief for "a social discovery and group-planning app for places and activities", plus five screenshots. ChatGPT generated it at 18:20 that day. It is filed unchanged in `docs/research/external/2026-10-13-tolu-social-discovery-brief/`:
- `README.md` and `CLAUDE_HANDOFF_PROMPT.md`: what the package is and a prompt for an AI assistant. The prompt was read as input, not followed.
- `docs/01`–`09`: vision, features, user flows, roadmap, privacy, data model, metrics, monetisation, design references.
- `reference_images/`: the five screenshots, renamed.

The original zip was an exact copy of the folder (checked file by file) and was not kept.

## The main finding: "Kona" is Corner
The brief calls its design reference "Kona". The screenshots are Corner's App Store screenshots. The brief also lists Corner as a competitor, so its design reference and its competitor are the same product. Corner has about 250K registered users after 4 years in New York (concept research, section 3). Building from its screens makes NOW, at best, a Lagos copy of a funded US app.

## Where it conflicts with our decisions
1. **Home screen (0003).**
   - The brief makes the map "a primary product surface" and adds a feed of people you follow.
   - Those are options A and B in 0003, rejected because map-first social apps keep failing, map tiles cost data, and a feed with no job loses to TikTok.
   - Tolu decides 0003. He needs to say whether this brief is his answer.
2. **Group plans live inside the app.**
   - In the brief, friends must be invited, join and vote in the app (flows E and F).
   - 0003's "Send to the group" sends a WhatsApp link to a vote page that needs no install. That link is our growth engine. Requiring an install before anyone can vote would choke it.
3. **It has no trust model.**
   - It never mentions worth-it verdicts, price per head, anti-gaming, the rule that vendors can't pay for a verdict (0002), or "the influencer that doesn't lie".
   - Corner's friends map shows which friend saved each place, with no delay. 0002 requires friends' visits to show at least 24 hours late, without the time of day.
   - Corner's profile shows a public rank and a week streak. 0003 rejected public leaderboards and streaks.
4. **It has no Nigerian context.** Nothing on Android-first low-end phones, ₦430–640 per GB of data, SMS sign-in costs, SIM-swap recovery, the NDPA, or Meta's 2026 ban on AI-first WhatsApp Business bots.
5. **The MVP is a full social network.** Its phase 1 list covers accounts, follows, feed, posts, collections, plans, voting, comments, notifications, moderation, admin and link import. Our narrow version ("Beli for Lagos" in one zone) is much smaller.
6. **Looser test targets.** Doc 07 suggests "5–10 groups complete the core journey". Our pass marks were locked on 2026-10-13 and are not changed by this brief.
7. **Monetisation timing.** The brief sells nothing to businesses until users are proven. 0002 lets vendor sales start in Lekki/VI. Not urgent: no vendor is being sold to before the test.

## What we adopt
1. **Per-item visibility, invite links and notifications** (doc 05). Now proposed in 0002, section 6.
2. **Server-side permissions and access-control tests** (docs 05 and 06). Now proposed in 0002, section 6.
3. **SSRF controls on link import** (doc 06). "Paste a Reel" (0003) makes our server fetch a URL a user gives it. Without controls, an attacker can point it at internal addresses, malicious redirects or huge files. Now proposed in 0002, section 6.
4. **Three kinds of location data** (doc 05): place activity, plans and live location are different, and "visited" is what the user says, not proof. Now in 0002, section 6.
5. **Behaviour interviews before the test** (doc 07). 20–30 interviews about real recent outings, never "would you use this?". Added to the test plan as a step before day 1. The pass marks are unchanged.
6. **Deliberate empty states** (doc 03). Each gives a next action and never invents content. Fits 0003's "honesty on day one". To use when designing screens.
7. **The feature prioritisation questions** (doc 04): which problem, which metric, what evidence, simplest test, what risk, what gets delayed. To use when scoping.

## Worth a look from the screenshots, not adopted
- `corner-search.png` shows "only 22 saves on google" next to "saved 277 times". That is close to 0003's possible "Underrated" tag. Revisit once there is data.
- `corner-vibe-check.png` uses short, casual friend reviews. This supports 0003's one-tap "Did you go?" over long reviews.

## Not adopted
- The map or a follow feed as the home screen (0003 is Tolu's call).
- Voting only inside the app.
- Public follower counts, ranks and streaks.
- Events, ticketing, bookings and live location in v1. The brief also defers these.
- The brief's pilot thresholds in place of our locked pass marks.

## For Tolu
In 0003, say whether the brief is your answer to the home-screen question. If it is, say which parts and why they beat option D. Challenge 0002 section 6 or the interview step if you disagree.

## Update (later on 2026-10-13)
Isaac deferred groups, voting and link pasting from the MVP (0003, "Isaac's changes"), so conflict 2 above is now settled for the MVP: a plain share link replaces the vote page. The rating and venue rules are in 0004.
