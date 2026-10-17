# 0006: NOW as a social map

> **Amended by [0010](0010-post-timer-seeding-and-spend-caps.md)** (proposed by Tolu, accepted by Isaac on 2026-10-15): rows 6 and 13 (one area first; 1 hour by default) are replaced by a member-set post timer instead of a fixed hour (no live location), and seeding wherever the founders and founding posters go, with no focus area. Rows 6 and 13 below are kept as history.

> **Amended by [0009](0009-phone-sign-in.md)** (proposed by Tolu, accepted by Isaac on 2026-10-15): row 20 and step 7 (sign-up) are replaced in the beta by phone number and SMS code only, for +234 numbers and numbers from a founder-set allowlist of countries. Guests still browse and open shared links without an account. Rows 20 and step 7 below are kept as history.

**Status:** Accepted. Proposed by Tolu on 2026-10-13 (late evening, on Isaac's laptop, worked through with Junior); accepted by Isaac on 2026-10-14, including the company priority change. Where it conflicts with 0002, 0003, 0004 or the concierge test plan, this record wins. Detail: [user walkthrough](../product/user-walkthrough.md), [following and friends](../product/following-and-friends.md).

## Decision in one paragraph
NOW is a social app for places. People post about places they've been (photos, their own words, worth it or not, and optionally what they spent per head), follow each other by username, and open a map full of public pins showing where people actually go. Anyone can post about anywhere, in Lagos or not. The team seeds some places so the map isn't empty on day one, but users build the experience. What keeps NOW different from Corner and Instagram is the Nigerian layer: price per head in naira, Worth it / Mid / No, practical tags, a data-light design, and (when money comes) the trust rule: venues can pay to be seen, never to be rated well.

## Tolu's answers (2026-10-13)

| # | Question | Tolu's answer | Conflicts with |
|---|---|---|---|
| 1 | Home screen | Merge: the map is home, with a "This weekend near you" strip on top (Isaac's deck idea folded in) | 0003 (option D as the whole home) |
| 2 | Who makes the content | The team seeds places so the map isn't empty; users build the experience | 0002 §1 (Tolu sees these as the same) |
| 3 | Free-text reviews | Yes, with the guardrails below | 0004 R2, 0003 change 4 |
| 4 | Sharing from TikTok and Instagram | Yes, the cheap version (below) | 0003 change 2 (deferred) |
| 5 | Live location | Not in the first release | None (Tolu wanted an on/off setting later) |
| 6 | Where founders put effort | One area first; anyone can still post anywhere | None (matches 0002 §3) |
| 7 | The test | A private beta of the app replaces the WhatsApp concierge test | Test plan (locked by Isaac) |
| 8 | Price buckets | Keep: under ₦10k, ₦10–20k, ₦20–35k, ₦35k+ | None |
| 9 | Faces in photos | Not hidden; people post with themselves and others in the photo, as on any social app | None |
| 10 | App language | English | None |
| 11 | Platforms | Android and iOS | Open question P8 (web first was an option) |
| 12 | AI search | Yes, in the first release | None |
| 13 | Delay before a post shows | 1 hour by default, "post now" one tap away (Tolu agreed to Junior's suggestion) | 0002 §5 (friends' visits 24 hours late) |
| 14 | Places users add | Advise users not to pin houses; a new place shows only to the person who added it and their friends until the team checks it, then goes public (Tolu agreed to Junior's guard) | None |
| 15 | Money | Not now. Focus on users and interactions first; visibility sales later | 0002 §3 (vendor sales can start), test plan venue interviews |
| 16 | Name | "NOW" will change | None (matches 0005) |
| 17 | Company focus | NOW goes first; Lingora continues but is on hold for now. **Isaac, 2026-10-14:** Lingora on hold until further notice, because there is no data yet on whether users need it; resume once that data arrives (expected end of 2026 or early 2027) | Company priority (accepted by Isaac) |
| 18 | Price per head | Optional on every post. A public price summary uses eligible public posts only and appears once at least 3 distinct people have given a price; team-seeded posts always include it. A friends' view may also use friends-only posts the viewer can see (FR-PLC-15; P16, accepted by Isaac 2026-10-17). | 0003 (price asked on every "Did you go?") |
| 19 | Rating | Isaac, 2026-10-14: keep Worth it / Mid / No over star ratings (stars inflate and don't measure value for money); the wording may change later | None |
| 20 | Sign-in method | **Decided by Tolu, 2026-10-14:** Google, Apple or email (one-time code, no passwords), phone optional, as Isaac proposed. Phone verification is optional. Rating integrity relies on new-account weighting, per-account rating limits, coordinated-activity detection and review of suspicious rating bursts. These controls reduce abuse risk but do not eliminate it. | 0003 (phone sign-in) |

## How the app works

### Building blocks
- **Profile:** a unique username (required, like TikTok), an optional display name (real name or not), photo, bio, home city, and a public or private account.
- **Place:** a pin. It comes from the free Overture place data, or a user adds it when it's missing (businesses and public spots; users are advised never to pin homes).
- **Post:** always about a place. 1–5 photos, optional text, **Worth it / Mid / No**, an optional price-per-head bucket (one tap, skippable), vibe tags (chill, turn up, date spot, amapiano…) and practical tags (dress code, parking, noise, group size).
- **"Been here":** one tap, no post needed, private to the member; never changes public summaries, ranking or search (P16, accepted by Isaac 2026-10-17).
- **Save ("want to go"):** private. Never show a public save count or let saves change public summaries, ranking or search (P16, accepted by Isaac 2026-10-17). One save per account; anti-gaming rules apply.
- **Likes and comments** on posts.

### Following and friends
- Following is one-way, like TikTok and Instagram.
- **Friends** are two people who follow each other.
- **Suggestions:** "Followed by @tobi and 3 others you follow". Following the same person does not make two people friends.
- **Private account:** people request to follow; only approved followers see posts and the map.
- Find people by username, "people posting near you", places in common, phone contacts (only if the user chooses; numbers matched in a protected form, never stored raw), or an invite link or QR code.
- Unfollow, remove a follower, block, mute and report are always available.
- Profiles show followers and following. No public rank or streak.

### Who sees a post
1. **Public:** everyone, including people without an account.
2. **Friends:** people who follow you and whom you follow back.
3. **Saved lists and Choose people** (added by Isaac 2026-10-14, like Snapchat's story picker): a named, reusable list of friends ("My people"), or a one-off pick with "Save as list". Friends only; members never see who else is on a list; removal ends access at once. Posts don't disappear after 24 hours. Full rules in [following and friends](../product/following-and-friends.md).
4. **Only me:** a private diary of places on your own map; can be made public later.

The first time someone posts, the app asks them to choose their default.

### A new user's first open
1. **No sign-up wall.** Anyone can browse the public map. An account is needed to post, save, like or follow.
2. **"See spots near you?"** The app explains why, then asks for location. Saying no means picking an area by hand. Location only centres the map and is never shown to anyone.
3. **The map.** Public pins, with the most popular (eligible public-post ratings over the last 90 days) first when zoomed out; saves do not affect ranking or break ties (FR-MAP-04, P16). Places with no posts and no photo get no pin but are searchable. Public summary values appear only after 3 eligible public posts; price additionally needs 3 distinct price-givers. Each pin: a category icon and a line such as "₦15–25k · 8 of 10 worth it". Category chips (All, Eat, Drinks, Cafés, Go out, Outdoors, Free or cheap), an **Everyone / People I follow** switch, the **"This weekend near you"** strip, and a list view for light data use. Bottom bar: Map · Search · + · Feed · Profile.
4. **Tap a pin:** name, area and best photo. A public summary appears only after 3 eligible public posts; below that, show visible posts with their authors. Friend-specific views may include friends-only posts the viewer can see. Never show public "Been here" or save counts. Also show people the viewer follows who went. Buttons: Save · Share · Open.
5. **Place page:** photo grid, summary (worth-it %, price, tags), posts (people you follow first, then newest or most liked), venue replies clearly labelled, Directions (opens Google Maps), Report.
6. **Tap a post:** photos, words, likes, comments, the poster's profile and a Follow button.
7. **Sign-up** (when the user tries to save, like, follow or post): Google, Apple or an email one-time code, phone optional (row 20); confirm 18 or over; choose a username; then optional display name, photo, bio, "follow a few people" suggestions and interests.
8. **Posting (+):** pick the place (nearby suggestions or search; "Add a new place" if missing) → 1–5 photos, compressed on the phone → Worth it / Mid / No → price bucket (optional, "Skip" one tap away) → tags → optional text → who sees it → when it shows (1 hour later by default, or "post now"). Posts show the **date, never the time**.
9. **Feed:** Following (newest first) and Near you (popular public posts nearby).
10. **Profile:** username, photo, bio, followers, following, places been; Posts, Map and Saved (private) tabs; privacy settings.
11. **Notifications:** new followers, likes, comments, "someone you follow posted near you". Each type can be switched off. Lock-screen text never shows private details.
12. **Search:** places, areas, usernames, and plain-English AI search ("cheap rooftop for 6 in Lekki"). **The AI only finds and summarises real posts on NOW; it never invents a place, opening hours or a price.**

### Sharing from TikTok and Instagram (the cheap version)
1. The user taps Share in TikTok or Instagram and chooses NOW.
2. For TikTok, our server asks only TikTok's official lookup service (so it only ever talks to tiktok.com) and reads the caption for place names. For Instagram it fetches nothing; Instagram links have given no thumbnail or author since Nov 2025.
3. "Which place is this?" shows any suggestions, or a search box. The user picks the place or adds it. We never guess.
4. It is saved privately to Saved, with the link attached to reopen the video. No video is downloaded or reposted.

### Free-text guardrails
- A length limit on posts and comments.
- Posts with risky words ("scam", "poison", "fraud", named staff) are held and checked before they show.
- Everything can be reported, including "I'm in this photo and didn't agree" (the photo is then removed).
- Community rules every user agrees to (no sexual content, harassment, hate or threats).
- Venues see usernames, never phone numbers or real identities. We give those out only on a Nigerian court order or a request our lawyer has checked (0004 R1).
- The venue complaint path in 0004 R7 still applies.

### The venue side (later, when money starts)
A venue claims its page, replies once per post, and reports factual errors or fake posts. It can pay for a clearly labelled Promoted pin or card that still shows its real rating. It can never remove posts or buy ratings (0002 trust rule).

## Kept from earlier decisions
- The trust rule (0002), for when visibility sales start.
- Price per head, Worth it / Mid / No, practical tags, outing spots and the "Free or cheap" chip (0002, 0003).
- Anti-gaming: one rating per place per 30 days, new accounts count half, price as buckets, coordinated rating bursts use flag mode during the private beta and hold mode before public launch, public place summaries appear only after 3 eligible public posts (P16, accepted by Isaac 2026-10-17), extra checks for suspicious accounts, no receipts from users (0003; FR-POST-11 to 13 and 16 to 18, FR-MAP-12, FR-MOD-08); accounts linked to a venue's claimed page can't rate it once venue claims ship (FR-VEN-06, later). Phone is optional; see row 20. **Update 2026-10-14 (T17, Tolu):** FR-POST-17 bursts are flagged for review within a day and stay in totals during the private beta; hold mode starts before public launch. **Update 2026-10-14 (EC-78, Tolu):** FR-POST-13 young-account bursts use that same flag mode during the beta.
- Honesty labels on team-seeded places ("NOW team · visited [date]") and no public summary until at least 3 eligible public posts (0003; amended by P16, accepted 2026-10-17).
- No live location in the first release, no home pins, date never time, 18+ at launch (0002, 0006).
- Groups, voting and chat out of the first release; a plain Share link stays (0003, Isaac's changes).
- One area first for founder effort (0002 §3).
- "NOW" is a working name; the tagline stays internal (0005).

## Deferred or ruled out
- **Deferred:** live location (later, if built: off by default, friends you pick, automatic expiry, a visible indicator, never public, never to venues, adults only), chat and direct messages, groups and voting, events, tickets and bookings, money from venues.
- **Ruled out:** public ranks and streaks, autoplay video, a WhatsApp Business API bot, receipts from users.

## The test: a private beta (accepted)
The full plan is in `docs/validation/beta-plan.md`. Isaac accepted it on 2026-10-14, so it replaces the WhatsApp concierge test; its pass marks are still to lock (T14).

## Open inside this decision
1. **Beta pass marks:** drafted by Junior, to be locked by both founders before day 1.
2. Junior's proposals in the walkthrough and in following and friends (open question P13).

Isaac accepted every row above on 2026-10-14.

Settled by Tolu on 2026-10-13 (Junior's suggestions, accepted):
- **Default delay before a post shows:** 1 hour, with "post now" one tap away. Posts never show the time either way.
- **Places users add:** a new place shows only to the person who added it and their friends until the team checks it, then goes public. A house pinned in public is how a stalker finds someone.
- **Order of work:** the beta is a real app on Android and iOS, so the tech stack (open questions E1–E5) is chosen before the beta, not at the end.

## Cost and risk
- **Corner risk:** a social map without the Nigerian layer is Corner with a Nigerian skin. Corner is funded and reached about 250K users in 4 years.
- **Cold start:** fewer than 5% of users post in most apps. The beta measures this first.
- **Moderation:** public posts, free text, comments and photos mean daily review work for two founders.
- **"Monetise later":** the concept research warned that "free now, money later" killed Zenly. The paid path is already defined (the trust rule and Promoted pins); only its timing moves.
- **Building for Android and iOS** costs more than one platform. Store accounts: Google Play has a one-time fee and Apple charges yearly (check current prices at sign-up); an organisation account needs a D-U-N-S number (Lingora legal item 22 covers the same step).
