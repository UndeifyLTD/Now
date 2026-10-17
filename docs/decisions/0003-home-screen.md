# 0003: Home screen

**Status:** Decided by 0006 on 2026-10-14: the map is home, with option D folded in as a "This weekend near you" strip. Amended by P16, accepted by Isaac on 2026-10-17, for the place-summary threshold and public visibility rules below. Of Isaac's changes below, 1 (no groups or voting; a plain share link) and 3 (rating in two steps) stand; 2 (link pasting deferred) is replaced by the cheap share-in; 4 (no free text) is reversed. Price per head is optional.

## The question
What is the first thing someone sees when they open NOW? This is the screen that has to bring Lagos Gen Z back several times a week.

## How we got here
On 2026-10-13 a brainstorming agent did one pass, and Junior challenged it on five points:
1. Does it feel cool?
2. What is there to do on Monday to Wednesday?
3. Can ratings be gamed?
4. What is the legal risk?
5. Is it honest on day one?

The agent then revised the design.

**Not verified:** we found no 2026 survey of how Lagos Gen Z share spots on WhatsApp. The behaviour below is reasoned from the sources cited, not measured.

## What we learned about Lagos Gen Z
- **They don't open a place app to browse.** They open it when the group chat asks "where we dey go?"
  - Whoever suggests the spot stakes their reputation on it.
  - If the spot turns out mid or overpriced, the group drags that person.
- **Budget is the filter nobody says out loud.**
  - About 40% of Gen Z report no monthly income ([BusinessDay/PiggyVest 2026](https://businessday.ng/?p=1145595)).
  - Detty December is described as a struggle to keep up ([Radio Nigeria](https://radionigerialagos.gov.ng/?p=35596)).
  - The fear is looking broke, both by choosing somewhere unaffordable and by being seen choosing cheap.
- **They pick on vibe first.** Music, crowd and aesthetic decide it. Honesty is how they confirm the choice. Showing off is about the place and the vibe, never live location ([Leadership, about May 2026](https://leadership.ng/weekend-vibes-trends-taking-over-young-nigerians/)).
- **The trust gap is public.** People complain about small portions, long waits and undisclosed paid features ([BusinessDay, 25 Jul 2026](https://businessday.ng/?p=1166497)).
- **The money is real.** Walk-in nightlife and casual dining were about ₦110bn of Detty December 2025 spending ([Cowrywise](https://cowrywise.com/detty-december-2025), one industry report).
- **NOW's edge:** influencers never show what people actually paid per head, or whether it was worth it.

## Options

### A. Map (the original brief)
**Rejected as the home screen.**
- Map-first social apps have failed repeatedly: Gowalla's 2023 relaunch, Facebook Places, Foursquare's consumer app.
- Instagram Map has published no usage numbers a year after launch.
- Map tiles are heavy on data, and a map invites "who's here now" thinking.
- **Keep the map one tap away,** as a tool.

### B. A "This week" feed
**Rejected as written.** A feed with no job to do loses to TikTok.

### C. Your own ranked list (Beli's home)
**Rejected as the home screen.** It is empty until someone has ranked about 30 places. It moves to the profile tab and unlocks after 10–15 rankings.

The profile tab becomes **"Your city life"** (adopted 2026-10-13 from the ChatGPT report review). It holds:
- a private map of places you've been
- your ranked list
- your photos
- outings with friends

Badges are allowed, with three limits:
- they are private, or visible to friends only
- they are earned after a visit, never by a live check-in
- there are no public leaderboards

### D. "Tonight / This weekend" deck (recommended)
The home screen helps you decide where to go and send it to your group. It changes by day:
- **Monday to Wednesday:** "Tonight". Low-key, after-work and cheap-and-good spots that are open now, plus "Plan ahead" for birthdays and dates, which get planned midweek.
- **Thursday to Sunday:** "This weekend".

Top to bottom:
1. **Header**
   - "Tonight" or "This weekend".
   - One row of vibe chips: Chill, Turn up, Date, Birthday, Cheap & good.
   - One budget chip. It is private: never shown on profiles or share cards.
   - A map icon.
2. **"Did you go?"**
   - Shown only after you saved or sent a spot, mostly on Monday and Tuesday.
   - One tap for Worth it / Mid / No, then a price range.
   - This is how content gets made without asking anyone to "write a review".
3. **The deck.** Five to eight swipeable full-screen visitor photos: stills only, low resolution, no autoplay. Each card shows:
   - Vibe tags, e.g. amapiano DJ, rooftop, date-y.
   - One quiet honest line, e.g. "₦15–25k/head · 8 of 10 say worth it".
   - A "Tolu went" badge when a friend has been.
   - A **Send to the group** button. It makes a WhatsApp card with photo, price per head and worth-it rate, linking to a vote page that needs no app install. The vote result comes back into NOW. *Changed by Isaac 2026-10-13: a plain **Share** link to a public place page; no vote page in the MVP. See "Isaac's changes" below.*
   - **Practical details on the place page and in the "more" view** (adopted 2026-10-13 from the ChatGPT report review): dress code, transport and parking (a rough Bolt cost from Lekki and from the mainland), noise level, and which groups it suits (date, squad, big group). These are cheap tags that answer real Lagos worries. The card itself stays vibe-first.

   **Paste a Reel into the shortlist** (adopted 2026-10-13; *deferred from the MVP by Isaac later on 2026-10-13*):
   - Paste an Instagram or TikTok link, or share it into NOW, and it becomes a place card in the group shortlist, ready to send.
   - When the place can't be matched with confidence, the user picks it from search. We never guess.
   - This is a useful feature, not our edge: On The Grid, Go There and others already import links.

   One clearly labelled Promoted card sits in the deck. It shows its real verdict even when that verdict is bad. This is the trust rule made visible.
4. **New this week (Lekki/VI)**
   - The team's honest round-up of new openings, released every Tuesday.
   - It covers the new spots the free data misses: only 2 of 14 late-2025 openings appear in Overture.
5. **Your people**
   - Friends' verdicts, at least 24 hours late and without the time of day.
   - With zero friends, it shows NOW tastemakers (the team and ambassadors) and "Invite your group chat".

**Why D:**
- It gives NOW a job: deciding where to go.
- It works on day one with zero friends, because our seeded content fills it.
- **"Send to the group" is the growth engine.** Every plan puts NOW in front of 5–20 people in a WhatsApp group. It travels as an ordinary link, not through a WhatsApp Business API bot, which Meta's 2026 policy would ban for an AI-first product. *(In the MVP this is the plain Share link: the card still lands in the group chat, without the vote.)*

**The reason a Lagos 22-year-old opens it on a Thursday night:** the group chat is about to ask "where we dey go?", and NOW lets them send a spot that looks the vibe and comes with honest proof. That makes them the plug, not the one who dragged everyone somewhere overhyped.

## Rules that come with D

### Honesty on day one (nothing is faked)
- **Spot visited only by the NOW team:** show the team's individual post (photo, verdict and what was paid), labelled "NOW team · visited 3 Oct · 1 visit"; this is not a rolled-up place summary.
- **Below the public-summary threshold:** show the posts the viewer can see with their authors, not a rolled-up place summary. Public summaries use eligible public posts only and appear only after at least 3 eligible public posts. A friends' view may include friends-only posts the viewer can see; private posts, saves and "Been here" taps never change public outputs (P16, accepted by Isaac 2026-10-17).
- **New opening with no verdicts:** "New · no verdicts yet · be the first". A menu price is shown only if it is sourced, labelled "menu says".
- **Spots that only come from Overture and have no photo** never appear on the home screen. They live in search and the map.

### Anti-gaming (cheapest version that works on day one)
- ~~Sign-in uses a phone-number code (OTP). Accounts tied to a vendor's claimed number can't rate that spot.~~ **Replaced 2026-10-14 (changed again by 0009, 2026-10-15):** sign-in is Google, Apple or email with phone optional (0006 row 20); accounts linked to a venue's claimed page can't rate it once venue claims ship (FR-VEN-06, later).
- One rating per account, per spot, per 30 days.
- A new account's ratings count half until it has rated 3+ different spots and is 14+ days old.
- Price is tapped as a bucket (under ₦10k, ₦10–20k, ₦20–35k, ₦35k+), never typed. The median bucket is shown, so one fake "₦3k" does nothing.
- More than 5 ratings on one spot within 24 hours from young accounts are flagged for review during the private beta and remain visible and in totals; before public launch, hold them out of totals until a moderator clears them (EC-78).
- Saving or sending a spot before visiting adds weight, but is not required. **Superseded for public outputs by P16, accepted by Isaac on 2026-10-17:** saves never affect public summaries, ranking or search.
- No receipt uploads in v1. Receipts carry names, card digits and phone numbers, which is a liability under the Nigeria Data Protection Act. Revisit if fraud actually shows up.
- The thresholds (3 spots, 14 days, 5 ratings in 24 hours) are guesses to tune on live data.

### Not adopted from the ChatGPT report (2026-10-13)
- **Points and leaderboards as the core of the app.** Foursquare-style streaks kept only a small loyal group, and points reward fake check-ins.
- **A home feed that autoplays video.** Users pay ₦430–640 per GB of data.
- **Check-ins as the way we verify visits.** They break the safety rule against "I'm here now" posts.

### Killed for v1: "Hype check"
- A section comparing hyped spots against NOW's real score.
- It is an editorial accusation: it invites defamation claims and burns the vendors we sell to.
- Possible replacement later: a positive "Underrated" tag (high worth-it rate, few visits), once there is enough data.

## Open costs to price before building
**Update 2026-10-14:** phone is optional (0006 row 20), and decision 0008 (proposed) ships the beta with no SMS. The two points below apply only once phone codes are added. **Update 2026-10-15:** they now apply in the beta, because decision 0009 (accepted by Isaac) makes phone and SMS code the beta's sign-in; see 0009's conditions and FR-AUTH-18, FR-AUTH-19.
- Phone sign-in codes are sent by SMS, which costs money per message in Nigeria. The beta provider route is VerifyNow under decision 0012; the post-registration Send SMS hook still needs an approved sender and provider.
- SIM-swap attacks hijack phone-number accounts. Plan account recovery with that in mind.

## Isaac's changes (2026-10-13)
These apply to whichever option Tolu chooses. Agreed by Isaac after a challenge round with Junior; Tolu may challenge them.

1. **No groups or voting in the MVP.** No groups inside NOW, no vote page, no vote results coming back. Too much complexity for an MVP.
   - **Kept: a plain Share button.** It sends a link to a public place page that shows a preview card (photo, price per head, worth-it rate) when pasted into WhatsApp. It costs little to build and keeps the card travelling into group chats, which is how NOW grows without ads.
   - The share link and place page carry nothing about the person who shared it.
   - The test plan's measures changed to match: share rate and visit rate replace group conversion and plan completion.
2. **Link pasting deferred from the MVP.** Importing links is common, not our edge; Instagram links give us almost nothing (no thumbnail or author since Nov 2025); and it is the riskiest server feature (SSRF). The rules in 0002 section 6 stay on file for when it is built.
3. **Rating in two steps.**
   - **Tap 1 (always):** Worth it / Mid / No, plus a price bucket. This feeds the public line ("8 of 10 say worth it").
   - **Tap 2 (optional, skippable):** "Better or worse than [another place you called worth it]?" The answers build your private ranked list in "Your city life", which unlocks after 10 visits.
   - The test asks the comparison question on Mondays to find out whether people want ranking before we build it.
4. **No free text from users in v1** (decision 0004, R2). "Did you go?" stays taps, preset tags, a price bucket and photos.

## For Tolu
Choose D, change it, or pick another option. Write the answer and the reason here, then set the status to Accepted.

**Your social discovery brief (2026-10-13):** it puts the map and a follow feed on the home screen (options A and B above) and keeps group voting inside the app. Isaac has since deferred groups and voting from the MVP ("Isaac's changes" above). Say whether the map or a follow feed is still your answer for the home screen. If it is, say which parts beat D and why. Junior's review is in `docs/research/2026-10-13-tolu-brief-review.md`. Note: the "Kona" screenshots in the brief are Corner's.
