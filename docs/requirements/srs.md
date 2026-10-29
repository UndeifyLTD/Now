# NOW Software Requirements Specification (SRS)

**Status:** Living document, v1 written by Junior on 2026-10-14 for Isaac and Tolu. Built from the accepted decisions (0002–0006), [user walkthrough](../product/user-walkthrough.md), [following and friends](../product/following-and-friends.md), the [beta plan](../validation/beta-plan.md) and the [legal action list](../legal/legal-action-list.md). Risks are tracked separately in the [risk register](risk-register.md).

## 1. Introduction

### 1.1 Purpose
This document lists everything NOW must do (functional requirements) and how well it must do it (non-functional requirements), in one trackable place. It is the checklist Tolu builds against, the list the beta is tested against, and the record of what was agreed.

### 1.2 Scope
NOW (working name) is a social map of places, starting in Lagos. Users post about places they've been (photos, their own words, Worth it / Mid / No, an optional price per head), follow each other by username, and open a map of public pins. It runs on Android and iOS. This version covers the **private beta** and the **first public launch**; later features are listed in section 5 so nothing is lost.

### 1.3 How to read the tables

| Column | Meaning |
|---|---|
| **ID** | Permanent. Never reused or renumbered, even if the requirement is dropped. |
| **Priority** | **Must** (the release fails without it), **Should** (important; can slip one release), **Could** (nice to have), **Won't** (agreed out of scope for now). |
| **Release** | **Beta** (needed for the private beta), **Launch** (needed before public launch), **Later**. |
| **Source** | Where it was agreed: D0006 = decision 0006, WT = user walkthrough, FF = following and friends, BP = beta plan, LG12 = legal item 12, OQ E13 = open question E13. |
| **Status** | **Accepted** (agreed by the founders), **Proposed** (Junior's suggestion, needs a founder's OK), **Open** (waiting on a named open question), **Built**, **Verified** (tested and passing), **Deferred**, **Dropped**. |

### 1.4 How to add or change a requirement
1. Add a row at the end of the right table with the next free ID in that group (for example FR-POST-15).
2. Write it as "The app/system shall…": one testable thing per row.
3. Set Priority, Release and Source, and Status **Proposed** until a founder agrees.
4. If a decision changes a requirement, edit the row, keep the ID, and add a line to the change log (section 7) in the same commit.
5. Never delete a row; set Status to **Dropped** with a one-line reason.

## 2. Overall description

### 2.1 Users
| User | Description |
|---|---|
| Guest | Opens the app without an account. Can browse the public map, places, public posts and public profiles, and use normal search. |
| Member | Signed-in adult (18+). Posts, saves, follows, comments, uses AI search. Account public or private. |
| NOW team | Founders and helpers. Seed places with labelled posts, approve user-added places, moderate. |
| Venue (later) | A business that claims its page, replies to posts and, once money starts, buys labelled promotion. |

### 2.2 Operating environment
- Android and iOS apps from the beta (D0006). Most Nigerian phones are low-end Android (Tecno, Infinix; 3–4 GB RAM).
- Mobile data costs about ₦430–640 per GB; many users are on patchy 3G/4G.
- A public web page for shared place links (no app needed to view).

### 2.3 Constraints
- Nigeria Data Protection Act 2023 and GAID 2025: DPIA, NDPC registration, privacy notice, transfer basis (LG7, LG12, LG15, LG16).
- Apple and Google store rules: user-generated content controls, in-app account deletion, sign-in options (LG22, LG25).
- Overture Maps licences: attribution required (LG23).
- Meta's ban on AI-first WhatsApp Business API bots (LG27); TikTok and Instagram terms for links (LG26).
- No paid ads; free or cheap services first.

### 2.4 Assumptions and dependencies
- The tech stack, map provider and AI provider are set by decision 0008 (proposed by Tolu, accepted with conditions by Isaac on 2026-10-15, with AWS hosting and AI search as a filter picker). The sign-in method for the beta is phone number and SMS code, +234 plus a founder-set allowlist of countries (decision 0009, accepted by Isaac on 2026-10-15; it amends 0006 row 20).
- The team seeds about 40 places in one area before the beta (BP).
- The two founders moderate daily during the beta (OQ O1).

## 3. Functional requirements

### 3.1 Accounts and sign-in (FR-AUTH)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-AUTH-01 | Let guests browse the public map, place pages, public posts and public profiles without an account. | Must | Beta | WT §2 | Accepted |
| FR-AUTH-02 | Ask a guest to sign up when they try to save, like, comment, follow, post or use AI search, then complete that action after sign-up. | Must | Beta | WT §3 | Accepted |
| FR-AUTH-03 | Offer sign-in by Google, Apple or email one-time code, as alternatives to phone sign-in. (Moved to Later by D0009: phone and SMS code only in the beta.) | Must | Later | D0006 row 20, OQ E13, D0009 | Accepted |
| FR-AUTH-04 | Offer Sign in with Apple (or an equivalent private option) on iPhone whenever Google sign-in is offered. (Applies only once Google sign-in is added, D0009.) | Must | Later | Apple guideline 4.8, OQ E13, D0009 | Accepted |
| FR-AUTH-05 | Use one-time codes for email sign-in and store no passwords. (Moved to Later by D0009.) | Should | Later | OQ E13, D0009 | Accepted |
| FR-AUTH-06 | Let a member link several sign-in methods to one account. (Moved to Later by D0009.) | Should | Later | OQ E13, D0009 | Accepted |
| FR-AUTH-07 | Ask for date of birth at sign-up, stop anyone under 18, and keep only "18 or over" (not the date). | Must | Beta | D0006, WT §3 | Accepted |
| FR-AUTH-08 | Let a member log out of all devices. | Should | Beta | WT §5 | Accepted |
| FR-AUTH-09 | Provide account recovery that survives a SIM swap. | Must | Beta | OQ E4 | Open |
| FR-AUTH-10 | Require members to accept the community rules at sign-up. | Must | Beta | D0006 | Accepted |
| FR-AUTH-11 | Provide account recovery that does not depend on a phone number (FR-AUTH-09 covers members who add one). | Must | Beta | D0008 condition 6, OQ E13 | Dropped: replaced by FR-AUTH-19 (D0009) |
| FR-AUTH-12 | Show one welcome screen on first open, no slideshow: "See where people actually go: their photos, what they spent, and whether it was worth it." with Explore (straight to the map as a guest) and Sign up / Log in. | Must | Beta | WT §2, OQ P13 | Accepted |
| FR-AUTH-13 | In the beta, sign up and log in with a phone number and a one-time SMS code only: no password and no Google, Apple or email sign-in. The phone step appears only when a guest tries an action that needs an account (FR-AUTH-02); browsing and opening shared links never need one (FR-AUTH-01). | Must | Beta | D0009 | Accepted |
| FR-AUTH-14 | In the beta, accept Nigerian (+234) phone numbers, with +234 preset, and numbers from a founder-set allowlist of countries kept in server settings (OQ E15); refuse other countries with a clear message, and let the person keep browsing as a guest. | Must | Beta | D0009 (Isaac's change) | Accepted |
| FR-AUTH-15 | Never show a member's phone number to other members, guests or venues; disclose it only under NFR-PRIV-04. | Must | Beta | D0009 | Accepted |
| FR-AUTH-16 | Sign-up order: a short explanation, "Continue with phone", phone number, SMS code, confirm 18 or over (FR-AUTH-07), accept the community rules (FR-AUTH-10), username and display name (photo and bio optional), then complete the original action. | Must | Beta | D0009 | Accepted |
| FR-AUTH-17 | When a code doesn't arrive: allow a resend after a cooldown, then offer a founder-run support check (D0012), with a clear message; the person can keep browsing as a guest. No WhatsApp or voice fallback is promised for the beta. | Must | Beta | D0009, D0012 (accepted by Isaac 2026-10-17) | Accepted |
| FR-AUTH-18 | Tell the member about every sign-in from a new device, and ask for a fresh code before changing the phone number or deleting the account. | Must | Beta | D0009, OQ E4 | Accepted |
| FR-AUTH-19 | Let a member who loses or changes their number recover the account through an optional verified recovery email or a founder-run, logged support check; never give an account to a number's new holder on the code alone (OQ E14). | Must | Beta | D0009, OQ E4, OQ E14 | Accepted |
| FR-AUTH-20 | In the beta, until Undeify Ltd is registered (D0012): sign-in codes are sent and checked by VerifyNow through two server functions. `request-code` applies the bot check, country allowlist, rate limits and tester list, always gives the same answer at once and sends in the background; `check-code` allows 5 wrong guesses per attempt, ties an attempt to one device, marks it used in one database step, and only then starts a normal Supabase session from an admin sign-in token exchanged on the server. Public sign-up, email sign-in and the built-in phone provider stay off. | Must | Beta | D0012 | Accepted |

### 3.2 Profiles (FR-PROF)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-PROF-01 | Require a unique username (letters, numbers, dot, underscore). | Must | Beta | WT §3 | Accepted |
| FR-PROF-02 | Allow a username change at most once every 30 days. | Should | Beta | WT §3 | Accepted |
| FR-PROF-03 | Let members add an optional display name, photo, bio and home city. | Must | Beta | WT §3 | Accepted |
| FR-PROF-04 | Make accounts public by default, with a switch to private at any time. | Must | Beta | WT §3, FF §6 | Accepted |
| FR-PROF-05 | Show on a profile: username, display name, photo, bio, home city, follower and following counts, places been; posts and map only as the visibility rules allow. | Must | Beta | FF §4 | Accepted |
| FR-PROF-06 | Give the owner Posts, Map and Saved tabs; Saved is visible only to the owner. | Must | Beta | WT §4 | Accepted |
| FR-PROF-07 | Show no public rank, streak or "who viewed your profile". | Must | Beta | D0006, FF §4 | Accepted |
| FR-PROF-08 | Provide an invite link and QR code on the profile. | Should | Beta | FF §7 | Accepted |
| FR-PROF-09 | Let members pick optional interests at sign-up (eat, drinks, cafés, go out, outdoors, free or cheap). | Should | Beta | WT §3 | Accepted |
| FR-PROF-10 | Block usernames that impersonate the NOW team or use reserved words (for example "now", "nowteam", "admin", "support"), including look-alikes (n0w, adrnin, the.now.team), and display names that pose as NOW staff or carry a check mark. | Must | Beta | Junior | Accepted |
| FR-PROF-11 | Show a "NOW team" badge on team accounts. | Should | Beta | D0006 | Proposed |

### 3.3 Following and friends (FR-SOC)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-SOC-01 | Let members follow and unfollow others (one-way). | Must | Beta | FF §1 | Accepted |
| FR-SOC-02 | Treat two members who follow each other as friends, and tell both "you're now friends". | Must | Beta | FF §2 | Accepted |
| FR-SOC-03 | Send follow requests to private accounts, which the owner accepts or declines. | Must | Beta | FF §2 | Accepted |
| FR-SOC-04 | Let a member remove a follower without telling them; this ends any friendship. | Must | Beta | FF §6 | Accepted |
| FR-SOC-05 | Keep existing followers when an account switches to private. | Should | Beta | FF §6 | Accepted |
| FR-SOC-06 | Block: neither member can find, follow, see or comment on the other; follows both ways are removed; the blocked member's comments on the blocker's posts are hidden; the blocked member isn't told. | Must | Beta | FF §6 | Accepted |
| FR-SOC-07 | Let a member mute another without unfollowing. | Should | Beta | FF §6 | Accepted |
| FR-SOC-08 | Suggest people: "followed by people you follow", people posting near you, places in common (public posts only). | Should | Beta | FF §7 | Accepted |
| FR-SOC-09 | Match phone contacts only if the member opts in, hashed, never storing raw numbers. | Could | Beta | FF §7, LG9 | Accepted |
| FR-SOC-10 | Limit how fast a member can follow (per day) and repeated follow-unfollow, never the total number followed. | Should | Beta | FF §8 | Accepted |
| FR-SOC-11 | Hide a private account's follower and following lists from anyone not approved. | Must | Beta | FF §4 | Accepted |

### 3.4 Map (FR-MAP)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-MAP-01 | Open on the map as the home screen. | Must | Beta | D0006 row 1 | Accepted |
| FR-MAP-02 | Explain why before asking for location; if refused, let the member pick an area by hand; never show anyone's location to others. | Must | Beta | WT §2 | Accepted |
| FR-MAP-03 | Pin only places with at least one visible post with a photo; other places are searchable but unpinned. | Must | Beta | WT §2 | Accepted |
| FR-MAP-04 | Rank pins using eligible ratings from public posts only: a smoothed worth-it rate (each place starts with about 5 imaginary average ratings, so small samples don't top the map), counting people not posts, over the last 90 days, through the one weighting function (F-17). Private posts, saves and "Been here" taps never affect public ranking; saves do not break ties. Paid promotion never changes ranking (0002). Show the top ones when zoomed out, and group dense pins into a count bubble. The exact numbers are founder settings tuned in the beta. | Must | Beta | WT §2, OQ E12, P16 (accepted by Isaac 2026-10-17) | Accepted |
| FR-MAP-05 | Label each pin with a category icon and a line such as "₦15–25k · 8 of 10 worth it". | Must | Beta | WT §2 | Accepted |
| FR-MAP-06 | Filter by category: All, Eat, Drinks, Cafés, Go out, Outdoors, Free or cheap. | Must | Beta | WT §2 | Accepted |
| FR-MAP-07 | Switch between Everyone and People I follow (members only). | Must | Beta | WT §2 | Accepted |
| FR-MAP-08 | Show a "Tonight near you" (Monday–Wednesday) or "This weekend near you" (Thursday–Sunday) strip of top recent public posts. | Should | Beta | D0006 row 1, WT §2 | Accepted |
| FR-MAP-09 | Offer a list view of the same results. | Must | Beta | WT §2 | Accepted |
| FR-MAP-10 | Never show a private account's posts as public pins. | Must | Beta | FF §3 | Accepted |
| FR-MAP-11 | Hand off directions to Google Maps or Apple Maps. | Must | Beta | WT §2 | Accepted |
| FR-MAP-12 | Show how many people a verdict rests on, and show "Not enough ratings yet" instead of a rolled-up verdict until at least 3 eligible posts contribute (public posts for a public view; posts the viewer may see for a friends' view). **Amended 2026-10-15** (proposed by Tolu, accepted by Isaac with a condition): on the pin preview card (FR-PLC-02), below the public-summary threshold, show the newest post the viewer may see (its verdict and price per head) instead of a summary, **presented as one person's post** (the author and "1 person"), never styled as the place's verdict. Private posts, saves and "Been here" taps never change what a stranger sees (P16, accepted by Isaac 2026-10-17). | Must | Beta | OQ E13, P16 | Accepted |

### 3.5 Places (FR-PLC)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-PLC-01 | Import place records from Overture Maps for all of Lagos (D0011, since 0010 seeds anywhere), merge duplicates, and show attribution in the app. | Must | Beta | OQ E5, LG23, D0011 | Accepted |
| FR-PLC-02 | Show a preview card on pin tap: name, area, best photo, and a public summary (worth-it, public-post count, price and tags) only when at least 3 eligible public posts contribute; below that, show the viewer's visible posts with their authors, not a summary. A friends' view may include friends-only posts the viewer can see. Never show public "Been here" or save counts, or let either change what a stranger sees. Also show people you follow who went, and Save, Share and Open actions. | Must | Beta | WT §2, P16 (accepted by Isaac 2026-10-17) | Accepted |
| FR-PLC-03 | Show a place page: photo grid, summary (worth-it %, price, vibe and practical tags), posts (people you follow first, then newest or most liked), Directions, Report. | Must | Beta | WT §2 | Accepted |
| FR-PLC-04 | Build public place summaries from eligible public posts only; private posts, "Been here" taps and saves never change anything a stranger sees. Show a public summary only once at least 3 eligible public posts contribute. For a friends' view, the summary may also include friends-only posts that viewer can see, using the same threshold. | Must | Beta | FF §3, P16 (accepted by Isaac 2026-10-17) | Accepted |
| FR-PLC-05 | Count in "people you follow went" only posts the viewer is allowed to see, listing friends first. | Must | Beta | FF §3, §5 | Accepted |
| FR-PLC-06 | Label team-seeded posts "NOW team · visited [date]". | Must | Beta | D0003, D0006 | Accepted |
| FR-PLC-07 | Let members add a missing place (name, category, pin), visible only to them and their friends until the team approves it; tell them never to pin homes. Fixed spots only in the beta (a seller usually at the same corner counts); mobile sellers after the beta (OQ P15). Within 30 days of the team rejecting a place, erase its pin, name and the link to who added it, keeping only the ID (D0011 point 10). | Must | Beta | D0006 row 14, D0011 | Accepted |
| FR-PLC-08 | In the beta, do not show public save counts or use saves to change any public place summary, pin ranking or search result. Saved places remain private to their owner. | Must | Beta | D0006, P16 (accepted by Isaac 2026-10-17) | Accepted |
| FR-PLC-09 | Summarise practical tags on the place page (dress code, parking, noise, group size). | Should | Beta | D0002, D0003 | Accepted |
| FR-PLC-10 | Build every photo, line, count, summary, ranking signal and search result shown to a guest or stranger only from public posts by public accounts. A friends' view may also use friends-only posts that viewer can see. Private posts, "Been here" taps and saves never change what a stranger sees; below 3 eligible public posts, show visible posts with their authors rather than a public summary (P16). | Must | Beta | FF §3, P16 (accepted by Isaac 2026-10-17) | Accepted |
| FR-PLC-11 | Before creating a member-added place, show existing places with a similar name within about 100 m and ask whether it is the same place; create a new one only if the member says no. The prompt shows only public places and pending places the member can already see (their own and their friends'), never anyone else's pending place. | Must | Beta | D0011 | Accepted |
| FR-PLC-12 | Show each post's own verdict and price per head (when given) on the place page, in feeds and on the post, to everyone allowed to see that post, with no minimum number of contributors. Rolled-up public summaries need at least 3 eligible public posts (FR-PLC-04); a public price summary also needs 3 distinct people who gave a price (FR-PLC-15). | Must | Beta | Tolu, accepted by Isaac 2026-10-15; amended by P16, accepted by Isaac 2026-10-17 | Accepted |
| FR-PLC-13 | Offer "Something's wrong with this place" on every place, with set reasons (wrong name, wrong category, wrong pin, closed, duplicate) and an optional short note, sent to the moderation queue. Only the team changes a place record; members never edit one directly. | Must | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |
| FR-PLC-14 | Summarise tags by fixed rules: a tag shows only once at least 3 eligible public posts contain it; for a friends' view, friends-only posts the viewer can see may also count. Show at most the top 3 per group (vibe, practical), by count; for opposite pairs (for example Quiet and Loud) show the side with a clear lead, otherwise "Mixed" (the margin is a founder setting). Below the minimum, show no tag summary. No AI decides the summary. (Gives FR-PLC-09 its rule; P16.) | Must | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |
| FR-PLC-15 | Show the place's price as the middle (median) bucket from eligible posts the viewer may see, once at least 3 distinct people gave a price; for public views, use public posts only, and for a friends' view, friends-only posts that viewer can see may also count. Show "Varies" when answers spread widely; label prices as reported by members. A missing price is never counted as zero. Only visits in the last 6 months count, by visit date, not posting date, labelled "Price from the last 6 months" (P17, answered by Tolu 2026-10-15; P16). | Must | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |
| FR-PLC-16 | Let the team add nicknames and other names to a place (for example a former name, or "the suya spot by the plaza"), searched like its name; members can suggest one through FR-PLC-13. | Should | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |
| FR-PLC-17 | When a place changes: the same business renamed keeps its record and posts, with the old name kept as a nickname (FR-PLC-16); a different business opening at the same spot closes the old record (posts kept, "Closed" label) and gets a new one. | Should | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |
| FR-PLC-18 | Make imports respect the team's work: running one again never creates duplicates, never reopens a closed, rejected or merged place, and never overwrites details the team corrected. A possible match that isn't clear (a similar name close by but a different category, or many shops in one building, plaza or market) goes to the team instead of merging automatically. | Must | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |
| FR-PLC-19 | Record a reason for every team decision on a place (approve, reject, correct, close, merge), and keep enough of each merge to undo it. | Must | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |
| FR-PLC-20 | When the team approves a place a member added, tell that member privately ("You put this place on the map"). Only the member who added it is told; nothing public shows who added it (D0011 point 6C). A rejected place gets a private, neutral note; a place merged into an existing one gets "This place was already on the map"; a place not reviewed within the O1 target gets no note until it is. | Could | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |
| FR-PLC-21 | When the team reviews a member-added place, show the photo-location result (matches, far away or unknown; FR-POST-20) for the photos in its first post, as a hint about whether the pin is right. Only the three-way result is shown, never the photo's location. It never approves or rejects a place by itself. | Should | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |

### 3.6 Posts and ratings (FR-POST)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-POST-01 | Let a member post about a place with 1–5 photos, compressed on the phone before upload. | Must | Beta | WT §4 | Accepted |
| FR-POST-02 | Require Worth it / Mid / No on every post (wording may change). | Must | Beta | D0006 row 19 | Accepted |
| FR-POST-03 | Offer an optional price-per-head bucket (under ₦10k, ₦10–20k, ₦20–35k, ₦35k+) with a one-tap Skip. | Must | Beta | D0006 rows 8, 18 | Accepted |
| FR-POST-04 | Offer vibe tags and practical tags. | Should | Beta | WT §4 | Accepted |
| FR-POST-05 | Allow optional text with a length limit. | Must | Beta | D0006 row 3 | Accepted |
| FR-POST-06 | Hold posts and comments containing risky words ("scam", "poison", "fraud", named staff) for review, telling the poster "Your post is being checked." | Must | Beta | D0006 | Accepted |
| FR-POST-07 | Hold each post until its publish time, with a "Post now" option; until published, a post appears nowhere (pins, feeds, totals, notifications, search). The publish time comes from the member's timer (FR-POST-19), about 1 hour by default. | Must | Beta | D0006 row 13, D0010 | Accepted |
| FR-POST-08 | Show a post's date, never its time. | Must | Beta | D0006 | Accepted |
| FR-POST-09 | Let the poster edit text and tags, change the audience, or delete the post. | Must | Beta | WT §4 | Accepted |
| FR-POST-10 | Offer an optional "better or worse than [another place you called worth it]?" step that builds the member's private ranked list. | Could | Beta | D0003 change 3 | Accepted |
| FR-POST-11 | Allow one rating per account per place every 30 days. | Must | Beta | D0003 anti-gaming | Accepted |
| FR-POST-12 | Count a new account's ratings at half weight until it is 14 days old and has rated 3 different places. Once the account meets both conditions, all its ratings count in full, including earlier ones; the weight follows the account's current standing. Held or removed ratings never count. | Must | Beta | D0003 anti-gaming, OQ T17 | Accepted |
| FR-POST-13 | Use the same global mode as FR-POST-17: during the private beta, flag for review within a day more than 5 ratings on one place within 24 hours from accounts under 14 days old, while keeping them visible and in totals; before public launch, hold them out of totals until a moderator clears them. | Must | Beta | D0003 anti-gaming, EC-78 | Accepted |
| FR-POST-14 | Accept no receipt uploads. | Won't | — | D0003 | Accepted |
| FR-POST-15 | Allow posts about past visits from the last 3 months, showing "visited [month]" instead of the posting date. | Must | Beta | D0007 | Accepted |
| FR-POST-16 | Keep ratings held for review out of every displayed total, verdict and ranking until a moderator clears them. | Must | Beta | OQ E13 | Accepted |
| FR-POST-17 | Hold coordinated rating bursts for review using several signals together (account ages, accounts created close together, shared device or network, many ratings on one place in a short window), for accounts of any age; never act on one signal alone. **Amended 2026-10-14 (T17):** in the private beta, detection runs in flag mode: bursts go to the moderation queue for review within a day but stay in totals; hold mode (FR-POST-16) is switched on before public launch. The mode is one global setting, changed only by founders and logged (NFR-SEC-09), never set per account. | Must | Beta | OQ E13, OQ T17 | Accepted |
| FR-POST-18 | Let rating influence grow gradually with sustained normal behaviour over time, never with posting volume alone. | Should | Launch | OQ E13 | Accepted |
| FR-POST-19 | Let the member pick when a post appears: about 1 hour by default, or their own delay on a dial from 5 minutes to 24 hours, used exactly, or tonight or tomorrow morning; the untouched default, tonight and tomorrow morning get a random extra of up to about 30 minutes; "Post now" stays one tap away. Never use live location to decide when someone has left. (Replaces FR-POST-07's fixed 1 hour, D0010; dial added 2026-10-22 by Tolu, confirmed by Isaac 2026-10-29.) | Must | Beta | D0010 | Accepted |
| FR-POST-20 | On the phone, before upload, compare a photo's own GPS and date (when present) with the chosen place and the allowed date range; send only "matches", "far away" or "unknown", never coordinates or time, then strip them (NFR-PRIV-08). A photo dated outside the allowed range is "unknown". The beta share of photos with usable location is reported per platform (Android, iOS), as totals only. "Far away" is shown only to moderators and never blocks a post; no public badge. When the photo has location, suggest places near where it was taken. Measured in the beta, not weighted in ranking. | Should | Beta | D0011 | Accepted |
| FR-POST-21 | Let the author move their post to another place ("Change place"), keeping its photos, likes, comments and audience, within 7 days of posting (a beta starting point, reviewed after the beta with the move events in the analytics plan; the founders set it). A move needs the author to confirm the new place; totals for both places are recalculated; a moved rating goes through the same rating checks as a new one (FR-POST-12, FR-POST-17); moves are recorded for moderators; repeated moves are limited and flagged. Only the author can move a post; the team never moves one. | Must | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |
| FR-POST-22 | Before a post goes out, show the chosen place and area clearly ("Posting to [place], [area]"), and never choose a place for the member: a suggestion always needs a tap. When the photo-location check (FR-POST-20) says "far away", the phone asks the member "This photo seems to be from somewhere else. Is [place] right?" with "Yes, post" and "Change place"; it never blocks the post and nothing leaves the phone. (Amends 0011 point 2, where "far away" goes only to moderators.) | Must | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |
| FR-POST-23 | Make the place step search-first. A search box leads, matching names, nicknames (FR-PLC-16), areas, streets and landmarks across all of Lagos, not only nearby places. Below it: a short list of the closest few places (from the photo's location, or the member's rounded area), the member's saved and recently used places (private to them), and a clear "Can't find it? Add this place." button that opens the add-a-place flow (FR-PLC-07, FR-PLC-11) with the search text as the starting name. When the photo's location points clearly at one place, show it first as a one-tap guess, still needing the tap. | Must | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |

### 3.7 Audiences and lists (FR-AUD)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-AUD-01 | Offer post audiences: Public, Friends, the member's saved lists, Choose people, Only me; ask for a default on the first post. | Must | Beta | D0006, FF §3 | Accepted |
| FR-AUD-02 | Let members create, name, rename and edit several saved lists of friends. | Must | Beta | FF §1 | Accepted |
| FR-AUD-03 | Allow only friends on lists and in one-off picks. | Must | Beta | FF §3 | Accepted |
| FR-AUD-04 | Remove access immediately, to every post shared to a list or pick (old ones included), when someone is removed from the list or stops being a friend. | Must | Beta | FF §3 | Accepted |
| FR-AUD-05 | Never show list members who else is on a list, never notify adds or removals, and label list posts "shared with a list" for viewers. | Must | Beta | FF §3 | Accepted |
| FR-AUD-06 | Offer "Choose people" as a one-off pick with "Save as list". | Must | Beta | FF §1 | Accepted |
| FR-AUD-07 | Show "Only me" posts to their owner only, with an option to change the audience later. | Must | Beta | D0006 | Accepted |
| FR-AUD-08 | Keep posts up permanently (no 24-hour expiry). | Must | Beta | FF §3 | Accepted |

### 3.8 Saving and "Been here" (FR-SAVE)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-SAVE-01 | Let members save a place to a private Saved list. | Must | Beta | WT §4 | Accepted |
| FR-SAVE-02 | Offer a one-tap "Been here" that is private; it never changes public summaries, ranking or search. | Must | Beta | WT §4, P16 (accepted by Isaac 2026-10-17) | Accepted |
| FR-SAVE-03 | Ask once, a few days after a save, "Did you go to [place]?"; yes records "Been here" and an optional verdict. | Should | Beta | WT §4 | Accepted |

### 3.9 Feed, likes and comments (FR-FEED)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-FEED-01 | Show a Following tab: visible posts from people the member follows, newest first. | Must | Beta | WT §4 | Accepted |
| FR-FEED-02 | Show a Near you tab: popular public posts nearby. | Must | Beta | WT §4 | Accepted |
| FR-FEED-03 | Let anyone who can see a post like it and comment, with the same guardrails as posts. | Must | Beta | WT §4 | Accepted |
| FR-FEED-04 | Let a poster delete comments on their posts and turn comments off. | Should | Beta | WT §4 | Accepted |
| FR-FEED-05 | Let a commenter edit or delete their own comments. | Should | Beta | Junior | Proposed |

### 3.10 Sharing (FR-SHR)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-SHR-01 | Share a place as a link to a public web page (photo, price, worth-it rate, "Get the app") that carries nothing about the sharer. | Must | Beta | D0003, WT §4 | Accepted |
| FR-SHR-02 | Receive shares from TikTok and Instagram, suggest places from a TikTok caption (via TikTok's official lookup only), let the member pick the place, and save it privately with the link; never download media. | Should | Beta | D0006 row 4, OQ E9 | Accepted |

### 3.11 Search (FR-SRCH)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-SRCH-01 | Search places, areas and usernames, for guests and members. | Must | Beta | WT §2 | Accepted |
| FR-SRCH-02 | Offer plain-English AI search to members only, answering only from real NOW posts the asking member is allowed to see, and saying so when nothing matches. | Must | Beta | D0006 row 12, D0008, FF §3 | Accepted |

### 3.12 Notifications (FR-NOT)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-NOT-01 | Notify: new follower, follow request, follow-back (friends), likes, comments, someone you follow posted near you, "Did you go?". | Must | Beta | WT §4 | Accepted |
| FR-NOT-02 | Let members switch each notification type off. | Must | Beta | WT §4 | Accepted |
| FR-NOT-03 | Never show private details in lock-screen text. | Must | Beta | D0002 §6 | Accepted |
| FR-NOT-04 | Send "someone you follow posted near you" only to people allowed to see that post, and only once it is published. | Must | Beta | FF §3, D0006 row 13 | Proposed |

### 3.13 Safety and moderation (FR-MOD)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-MOD-01 | Let anyone report a post, comment, photo, profile or place. | Must | Beta | WT §5 | Accepted |
| FR-MOD-02 | Remove a photo on a valid "I'm in this photo and didn't agree" report. | Must | Beta | D0006 | Accepted |
| FR-MOD-03 | Give the team a moderation queue: held posts and comments, reports, photo complaints, new places, suspicious ratings. | Must | Beta | OQ E7 | Accepted |
| FR-MOD-04 | Let the team ban accounts (for example for demanding freebies in exchange for ratings). | Must | Beta | D0004 R8 | Accepted |
| FR-MOD-05 | Log every government or legal notice and the action taken. | Should | Launch | D0004 R9, LG32 | Accepted |
| FR-MOD-06 | Let the team approve or reject member-added places. | Must | Beta | D0006 row 14 | Accepted |
| FR-MOD-07 | Let anyone report a member as under 18; the team removes the account on evidence. | Must | Beta | D0006, LG8 | Proposed |
| FR-MOD-08 | Let moderators temporarily restrict a suspicious account's rating or ask it for an extra verification step; a phone number is one option, never the only way to clear a flag. Manual in the beta, automatic later. | Must | Beta | OQ E13 | Accepted |
| FR-MOD-09 | Run the moderation console as a web-only build of the app's staff screens, never shipped in the member app, behind Cloudflare Access with separate multi-factor staff logins (system architecture AD-18); in the beta, one queue sorted by deadline, and every staff action logged. | Must | Beta | OQ E7 | Accepted |
| FR-MOD-10 | Add "Wrong place" as a report reason for posts. The team can ask the author to move the post (FR-POST-21) or leave it out of that place's totals; the team never moves it. | Must | Beta | Place review, 2026-10-15; Tolu, accepted by Isaac 2026-10-17 | Accepted |

### 3.14 Settings and data (FR-SET)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-SET-01 | Provide settings for account type, default audience, saved lists, contacts, location, notifications, blocked and muted accounts, follow requests. | Must | Beta | WT §5 | Accepted |
| FR-SET-02 | Let members download their data. | Should | Beta | WT §5, LG22 | Accepted |
| FR-SET-03 | Let members delete their account in the app: hidden at once, deleted for good after 30 days unless the member signs back in to restore it. | Must | Beta | WT §5, LG22 | Accepted |

### 3.15 Team and measurement (FR-TEAM)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-TEAM-01 | Let team accounts post seeded content with the "NOW team" label. | Must | Beta | D0006 | Accepted |
| FR-TEAM-02 | Record the events needed for the beta's six measures (activation, posting, following, saves, repeat use, referral). | Must | Beta | BP | Accepted |
| FR-TEAM-03 | Mark founding posters' and team accounts so they are left out of every beta measure. | Must | Beta | D0007 | Accepted |
| FR-TEAM-04 | Record which beta invite group each tester joined with, visible to moderators only, to explain rating-burst flags; never an exemption from any check. | Must | Beta | OQ T17 | Accepted |

### 3.16 Venues (later) (FR-VEN)
| ID | The app/system shall… | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| FR-VEN-01 | Let a venue claim its page after verification. | Should | Later | D0004 R7, OQ P7 | Deferred |
| FR-VEN-02 | Let a venue reply once per post, labelled "Venue reply". | Should | Later | D0002, D0004 R7 | Deferred |
| FR-VEN-03 | Sell a clearly labelled Promoted pin or card that still shows the place's real rating. | Should | Later | D0002 | Deferred |
| FR-VEN-04 | Never let a venue remove posts or buy ratings. | Must | Later | D0002 | Accepted |
| FR-VEN-05 | Never show venues members' phone numbers or real identities. | Must | Later | D0004 R1 | Accepted |
| FR-VEN-06 | Block ratings of a venue from any account linked to that venue's claimed page (owner or staff). Replaces 0003's phone-number version of this rule. | Must | Later | D0003, OQ E13 | Accepted |

## 4. Non-functional requirements

Targets marked **Proposed** are Junior's starting numbers, to be confirmed by Tolu now the stack is chosen (decision 0008, accepted 2026-10-15).

### 4.1 Performance and data use (NFR-PERF)
| ID | Requirement | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| NFR-PERF-01 | The map home is usable within 3 seconds of opening on a 3–4 GB RAM Android phone on 4G. | Should | Beta | Junior | Proposed |
| NFR-PERF-02 | A place preview opens within 1 second of tapping a pin on 4G. | Should | Beta | Junior | Proposed |
| NFR-PERF-03 | Photos are compressed on the phone to about 200 KB each before upload. | Must | Beta | WT §4 | Proposed |
| NFR-PERF-04 | Stills by default; no autoplay video. | Must | Beta | D0002, D0003 | Accepted |
| NFR-PERF-05 | A typical 5-minute session uses under 10 MB of data. | Should | Beta | Junior | Proposed |
| NFR-PERF-06 | Map tiles and recently viewed places are cached on the phone. | Should | Beta | Junior | Proposed |
| NFR-PERF-07 | A Following feed page loads within 1 second on 4G (the server part within about 100 ms, from a per-member inbox). | Should | Beta | SA §15 A.6 | Accepted |
| NFR-PERF-08 | Search shows keyword results at once; the AI refinement of a new question arrives within about 2 seconds, and a 3-second timeout leaves the keyword results on screen. | Should | Beta | SA §15 A.6 | Accepted |

### 4.2 Reliability (NFR-REL)
| ID | Requirement | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| NFR-REL-01 | A post made on a weak connection is queued and retried without creating duplicates. | Must | Beta | Junior | Proposed |
| NFR-REL-02 | Daily backups, with a restore tested before public launch. | Must | Launch | Junior | Proposed |
| NFR-REL-03 | Monthly availability of 99.5% or better after public launch (best effort during the beta). | Should | Launch | Junior | Proposed |
| NFR-REL-04 | Errors, crashes and downtime are monitored, with an alert to the founders. | Must | Beta | Junior | Proposed |
| NFR-REL-05 | Saved places and recently viewed places stay readable offline. | Could | Launch | Junior | Proposed |
| NFR-REL-06 | When map tiles fail to load, discovery still works through the list view and search; places and coordinates never depend on the map provider. | Must | Beta | D0008 | Accepted |
| NFR-REL-07 | Before the beta, SMS sign-in codes are tested on MTN, Airtel, Glo and 9mobile, including DND numbers, and on at least one number from each allowlisted country; results are recorded and meet the pass mark the founders set. | Must | Beta | D0009 | Accepted |
| NFR-REL-08 | A post that was live can never be published again, and a removed or deleted post never comes back. | Must | Beta | SA §15 A.6 | Accepted |
| NFR-REL-09 | Both founders are alerted when a background job stalls, a post fails to publish, a queue backs up or a backup is out of date. | Must | Beta | SA §15 A.6 | Accepted |

### 4.3 Security (NFR-SEC)
| ID | Requirement | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| NFR-SEC-01 | Every permission is enforced on the server or database, never only in the app. | Must | Beta | D0002 §6 | Accepted |
| NFR-SEC-02 | Automated access-control tests (0002 §6 and following-and-friends §9) pass before the beta and before every release. | Must | Beta | D0002 §6, FF §9 | Accepted |
| NFR-SEC-03 | No secrets in the app bundle or the repo; a secret-scan hook is installed on every clone (installed on Isaac's clone 2026-10-14). | Must | Beta | Roadmap | Accepted |
| NFR-SEC-04 | All traffic over HTTPS; personal data encrypted at rest. | Must | Beta | Junior | Proposed |
| NFR-SEC-05 | The server never fetches a member-supplied URL; only allowlisted official endpoints (SSRF protection). | Must | Beta | D0002 §6, D0006 | Accepted |
| NFR-SEC-06 | Rate limits on sign-in codes, posts, comments, follows and AI search. | Must | Beta | FF §8, Junior | Proposed |
| NFR-SEC-07 | Team and admin accounts use multi-factor sign-in and only the permissions they need. | Must | Beta | Junior | Proposed |
| NFR-SEC-08 | Dependencies are scanned; known critical vulnerabilities are fixed before a release. | Should | Beta | Junior | Proposed |
| NFR-SEC-09 | Security-relevant actions (sign-ins, admin actions, staff data access) are logged, without post content or personal details in the logs. | Should | Beta | Junior | Proposed |
| NFR-SEC-10 | A security review is done before the beta and before public launch. | Must | Beta | Roadmap | Accepted |
| NFR-SEC-11 | Uploaded images are checked for type and size and re-encoded on the server before anyone sees them. | Must | Beta | Junior | Proposed |
| NFR-SEC-12 | Sign-in never reveals whether an email or phone number already has an account. | Should | Beta | Junior | Proposed |
| NFR-SEC-13 | Session tokens are short-lived and stored in the phone's secure storage (Android Keystore, iOS Keychain). | Must | Beta | Junior | Proposed |
| NFR-SEC-14 | Sign-in codes are protected against code guessing and code-sending abuse: SMS pumping in the beta (D0009), email-code floods once email codes return (limits per number or email address, device and network; attempt limits). | Must | Beta | Threat model T-12 | Proposed |
| NFR-SEC-15 | AI search sends the AI model the question only, never post text; the search itself runs in the database under the asker's permissions, and the question is treated as data, never as instructions. (Isaac's change to D0008, 2026-10-15.) | Must | Beta | Threat model T-06, T-07; D0008 | Accepted |
| NFR-SEC-16 | Post, member and photo IDs exposed to the app are unguessable. | Must | Beta | Threat model T-01 | Proposed |
| NFR-SEC-17 | Moderators see only reported or held items; looking up a member's real identity is limited to the founders and logged. | Must | Beta | Threat model T-21 | Proposed |
| NFR-SEC-18 | Push notifications carry minimal content; the app fetches details only after a permission check. | Must | Beta | Threat model T-23 | Proposed |
| NFR-SEC-19 | Limits against bulk copying: rate limits, no bulk endpoints, capped page sizes. | Should | Beta | Threat model T-20 | Proposed |
| NFR-SEC-20 | Staging and production are separate Supabase projects; production credentials never appear in test or development configuration; access-control tests are written with each database permission rule. | Must | Beta | D0008 | Accepted |
| NFR-SEC-21 | SMS sign-in codes: +234 and allowlisted countries only in the beta (FR-AUTH-14); limits per number, device, network and IP; tighter limits and a separate small monthly cap for foreign numbers, which pauses only foreign codes when reached; a resend cooldown; attempt limits and short code expiry; a monthly SMS spending cap with an alert (NFR-COST-02). Starting point from Tolu: at most 5 codes per number in 2 minutes and a 60-second resend cooldown; exact values are set in the technical design. | Must | Beta | D0009, D0010, threat model T-12 | Accepted |
| NFR-SEC-22 | Automated tests cover guest access (public data only), every action that needs an account, ownership of a member's own data, account enumeration at sign-in, and refusal of numbers from countries not on the allowlist. For VerifyNow sign-in, also test code reuse, simultaneous checks (at most one session), the 5-guess lock, device binding, guessed attempt IDs, equal answer shape and timing for testers and non-testers, single-use sign-in tokens, and that no other route can create an account (D0012). | Must | Beta | D0009, D0012 | Accepted |
| NFR-SEC-23 | Every search, keyword or AI, runs in the database as the member asking, under their permissions. | Must | Beta | SA §15 A.6 | Accepted |
| NFR-SEC-24 | Staff functions need a separate staff login, multi-factor sign-in and a recent sign-in, checked in every staff function. | Must | Beta | SA §15 A.6 | Accepted |
| NFR-SEC-25 | Sign-in through VerifyNow (D0012): sessions come only from Supabase (never tokens we sign); NOW-controlled application, Edge Function, database, error and analytics logs never contain the VerifyNow `verificationId`, codes, sign-in tokens, sessions or full phone numbers. Codes, `verificationId`s and sign-in tokens are never sent to the app; sessions are returned to the app only over HTTPS. Message Central credentials and the service key live only in Edge Function secrets. VerifyNow may log codes and numbers in URL requests; confirm its location and retention before tester data (D0012 condition 5). | Must | Beta | D0012 | Accepted |

### 4.4 Privacy (NFR-PRIV)
| ID | Requirement | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| NFR-PRIV-01 | Collect the minimum data; keep a data map current, updated in the same change as any feature touching personal data. | Must | Beta | LG19, Junior | Proposed |
| NFR-PRIV-02 | A member's location is never stored with their identity or shown to anyone, and is used for three things only (D0011 point 6, accepted 2026-10-15): (A) centring the map and Near you, rounded to about 100 m, not stored; (B) place suggestions when posting, rounded or the photo's location on the phone, not stored; (C) adding a place, one exact reading for the starting pin, saved only as the confirmed place's location, never as where the member was, without a time. "While using the app" permission only; no background location. | Must | Beta | WT §2, D0011 | Accepted |
| NFR-PRIV-03 | Saved places and "Been here" taps are never visible to anyone but their owner. | Must | Beta | FF §4 | Accepted |
| NFR-PRIV-04 | Phone and real identity are disclosed only on a Nigerian court order or a lawyer-checked request; the member is told unless the law forbids it. | Must | Beta | D0004 R1 | Accepted |
| NFR-PRIV-05 | Participant notice agreed by every tester before the beta; full privacy notice and DPIA done before public launch. | Must | Beta | LG1, LG7, LG16 | Accepted |
| NFR-PRIV-06 | Hosting location and transfer basis documented. | Must | Launch | LG12 | Accepted |
| NFR-PRIV-07 | Beta participant data deleted on a fixed date. | Must | Beta | BP, LG2 | Accepted |
| NFR-PRIV-08 | Location and time metadata (EXIF GPS and timestamps) is stripped from every photo on the phone before upload, and again on the server. A phone photo can carry the exact spot and minute it was taken, which would defeat "date, never time" and expose homes. | Must | Beta | D0002 §5, D0006 | Proposed |
| NFR-PRIV-09 | Signals used for abuse detection (IP address, device ID) are listed in the data map, used only for abuse detection, and deleted after 90 days on a rolling basis, longer only for accounts under an open investigation until it closes; stored under a keyed hash (an HMAC with a secret key held outside the database), never as plain values or plain hashes (D0010, agreed by Isaac 2026-10-15; the lawyer confirms the period). | Must | Beta | OQ E13, FR-POST-17, D0010 | Accepted |
| NFR-PRIV-10 | Public place outputs refresh hourly at a fixed minute; eligible public-post content counts only after the post has been live for an hour, and no refresh time is shown. Saves and "Been here" taps never affect public outputs (P16). | Must | Beta | SA §15 A.6, P16 (accepted by Isaac 2026-10-17) | Accepted |
| NFR-PRIV-11 | No response contains a time, a sequence number or a time-ordered ID for posts or activity: dates only, random IDs, encrypted cursors. | Must | Beta | SA §15 A.6 | Accepted |
| NFR-PRIV-12 | No score, rank or number worked out from posts the viewer cannot see appears in any response. Public place summaries use eligible public posts only and require at least 3 eligible public posts; a price summary also requires 3 distinct price-givers. A friends' view may include only friends-only posts that viewer can see. | Must | Beta | SA §15 A.6, P16 (accepted by Isaac 2026-10-17) | Accepted |

### 4.5 Safety (NFR-SAFE)
| ID | Requirement | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| NFR-SAFE-01 | No live location for individuals in the first release. | Must | Beta | D0006 row 5 | Accepted |
| NFR-SAFE-02 | No homes on the public map: member-added places stay private until approved. | Must | Beta | D0006 row 14 | Accepted |
| NFR-SAFE-03 | Adults only (18+) at launch. | Must | Beta | D0006 | Accepted |

### 4.6 Usability and accessibility (NFR-USE)
| ID | Requirement | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| NFR-USE-01 | A post with only the required parts (place, one photo, verdict) takes under 30 seconds. | Should | Beta | Junior | Proposed |
| NFR-USE-02 | The app is in English. | Must | Beta | D0006 row 10 | Accepted |
| NFR-USE-03 | Text follows the phone's font size; key actions have screen-reader labels; pin meaning never relies on colour alone. | Should | Launch | Junior | Proposed |

### 4.7 Compatibility (NFR-COMP)
| ID | Requirement | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| NFR-COMP-01 | Runs on Android and iOS from the beta. | Must | Beta | D0006 row 11 | Accepted |
| NFR-COMP-02 | Runs well on low-end Android phones with 3–4 GB RAM. | Must | Beta | Research | Accepted |
| NFR-COMP-03 | Minimum Android and iOS versions are set at project setup from the chosen Expo SDK and MapLibre (MapLibre React Native needs Android 6.0 or later; the Expo SDK default may be higher). **Set by APP-01 (2026-10-16) with Expo SDK 57:** Android 7.0 (API level 24) or later, building against API 36; iOS 16.4 or later. Recheck when moving to SDK 58. | Must | Beta | D0008 (Open list) | Accepted |
| NFR-COMP-04 | Meets Apple and Google rules for user-generated content, account deletion and sign-in options. | Must | Launch | LG22, LG25 | Accepted |

### 4.8 AI search (NFR-AI)
| ID | Requirement | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| NFR-AI-01 | AI answers come only from NOW posts and never invent a place, opening hours or a price; a test set of questions passes before the beta. | Must | Beta | D0006 | Accepted |
| NFR-AI-02 | AI search is capped per member per day to control cost. | Should | Beta | Junior | Proposed |
| NFR-AI-03 | In the beta, AI search uses public posts only. (Narrows FR-SRCH-02 for the beta; FR-SRCH-02 is unchanged.) | Must | Beta | D0008 | Accepted |
| NFR-AI-04 | The AI model returns filters from a fixed menu only; the server rejects anything else and shows only database facts (names, prices, links), never the model's text. (Isaac's change to D0008, 2026-10-15; replaces "returns place and post IDs".) | Must | Beta | D0008 | Accepted |
| NFR-AI-05 | AI search stays switched off until the NFR-AI-01 test set passes; if it fails, the beta launches without AI search, and the test set is never weakened to meet a date. | Must | Beta | D0008 | Accepted |
| NFR-AI-06 | The AI search cache key is a hash of the normalised question plus the menu, prompt and model versions; the model receives exactly that normalised text; only the AI search function writes the cache. | Must | Beta | SA §15 A.6 | Accepted |

### 4.9 Cost (NFR-COST)
| ID | Requirement | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| NFR-COST-01 | Monthly cost per active member (maps, sign-in codes, AI, hosting, storage) is measured during the beta. | Must | Beta | Roadmap stage 4 | Accepted |
| NFR-COST-02 | Alerts fire at 50% and 80% of every paid service's monthly budget. Only SMS sign-in codes and AI search have hard caps that stop them when reached; database, hosting and photos are tracked, never stopped (D0010). | Must | Beta | Junior, D0010 | Accepted |

### 4.10 Maintainability and measurement (NFR-MAINT)
| ID | Requirement | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| NFR-MAINT-01 | Risky features (share-in, AI search) can be switched off without an app update. | Should | Beta | Tolu's brief doc 06 | Proposed |
| NFR-MAINT-02 | Analytics and crash reports carry no personal details and use no third-party ad trackers. | Must | Beta | Junior | Proposed |
| NFR-MAINT-03 | Any decision that changes a requirement updates this SRS in the same commit. | Must | Beta | Junior | Proposed |

### 4.11 Legal (NFR-LEG)
| ID | Requirement | Priority | Release | Source | Status |
|---|---|---|---|---|---|
| NFR-LEG-01 | Overture attribution shown in the app, and "© OpenStreetMap contributors" shown on the map at all times (the base map, D0008); licences re-checked on each data release. | Must | Beta | LG23 | Accepted |
| NFR-LEG-02 | No creator media downloaded or reposted from TikTok or Instagram. | Must | Beta | D0006, LG26 | Accepted |
| NFR-LEG-03 | Community rules and terms cover users' posts and photos before the beta. | Must | Beta | LG11, LG17 | Accepted |

## 5. Out of scope for the first release (Won't, for now)
| ID | Item | Source | Status |
|---|---|---|---|
| OUT-01 | Live location sharing (if ever built: off by default, chosen friends, auto-expiry, adults only) | D0006 | Deferred |
| OUT-02 | Chat and direct messages | D0006 | Deferred |
| OUT-03 | Groups, in-app plans and voting | D0003, D0006 | Deferred |
| OUT-04 | Events, tickets and bookings | D0006 | Deferred |
| OUT-05 | Money from venues (promotion, insights) | D0006 row 15 | Deferred |
| OUT-06 | Public ranks, streaks and leaderboards | D0003, D0006 | Dropped |
| OUT-07 | Autoplay video | D0003 | Dropped |
| OUT-08 | A WhatsApp Business API bot | D0003, LG27 | Dropped |
| OUT-09 | Receipt uploads from users | D0003 | Dropped |
| OUT-10 | Disappearing (24-hour) posts | FF §3 | Dropped |

## 6. Open items affecting requirements
- **Retention of abuse-detection signals** (NFR-PRIV-09): 90 days rolling, keyed hash, agreed by both founders (D0010); the lawyer confirms the period (legal item 12 and 24 review).
- **Phone sign-in country allowlist** (FR-AUTH-14, NFR-SEC-21): both founders set it before the beta (OQ E15, D0009 condition 7).
- **SIM-swap-proof recovery** (FR-AUTH-09): OQ E4.
- **Minimum OS versions** (NFR-COMP-03): at project setup, D0008.
- **Proposed targets** in section 4: Tolu confirms or changes them now the stack is chosen (0008, 2026-10-15).

## 7. Change log
- 2026-10-29, Junior for Isaac: Isaac confirmed the FR-POST-19 timer-dial amendment (decision 0010, 2026-10-22). Wording only. Counts unchanged: 145 functional and 78 non-functional requirements.
- 2026-10-22, Claude for Tolu: FR-POST-19 amended: the fixed 2- and 3-hour choices give way to a dial from 5 minutes to 24 hours in minutes, used exactly (a member's own delay is already unpredictable); the default, tonight and tomorrow morning keep the random extra; tomorrow morning chosen before 05:00 means 08:00 the same day. Decided by Tolu, with Isaac's agreement reported by Tolu; decision 0010 notes the amendment. Counts unchanged: 145 functional and 78 non-functional requirements.
- 2026-10-22, Junior for Isaac: decision 0014 (proposed): base map tiles from OpenFreeMap. No requirement changed. NFR-REL-06 and NFR-LEG-01 cover the fallback and attribution; the first-tile speed target, the own-style-file rule and the no-bulk-downloads rule live only in 0014 and become requirements if Tolu accepts. Counts unchanged: 145 functional and 78 non-functional requirements.
- 2026-10-21, Claude for Tolu: Tolu accepted FR-PROF-10 (reserved usernames), widened to look-alikes and to display names that pose as NOW staff or carry a check mark, as built in DB-11. Counts unchanged: 145 functional and 78 non-functional requirements.
- 2026-10-17, Isaac: accepted decision 0012 and Tolu's P16 answer plus the place-review requirements FR-POST-21 to 23, FR-PLC-13 to 21, FR-MOD-10. Updated FR-MAP-04, FR-MAP-12, FR-PLC-02, FR-PLC-04, FR-PLC-08, FR-PLC-10, FR-PLC-12 and FR-PLC-14/15 to match the accepted public-summary rules; expanded NFR-SEC-22 and corrected the session-delivery wording in NFR-SEC-25. Counts unchanged: 145 functional and 78 non-functional requirements.
- 2026-10-16, Claude for Tolu (APP-01): NFR-COMP-03 set from Expo SDK 57: Android 7.0 (API 24) or later, iOS 16.4 or later; status Accepted (it records the SDK's fixed minimums). Counts unchanged: 145 functional and 78 non-functional requirements.
- 2026-10-16, Claude for Tolu: decision 0012 (proposed): beta sign-in codes through VerifyNow until Undeify Ltd is registered; added FR-AUTH-20 and NFR-SEC-25, both Proposed. Now 145 functional and 78 non-functional requirements.
- 2026-10-15, Claude for Tolu: Tolu accepted the system architecture as Isaac did (except AD-20, E16): NFR-PERF-07 and 08, NFR-REL-08 and 09, NFR-SEC-23 and 24, NFR-PRIV-10 to 12 and NFR-AI-06 Accepted. E15 agreed by both founders (+234, UK, US and Canada). Counts unchanged: 144 functional and 77 non-functional requirements.
- 2026-10-15, Claude for Tolu: added FR-PLC-21 (moderators reviewing a new place see the photo-location result for its first post), Proposed, accepted by Tolu, waiting for Isaac. Now 144 functional and 77 non-functional requirements.
- 2026-10-15, Claude for Tolu: Tolu accepted the place-review requirements (FR-POST-21 to 23, FR-PLC-13 to 20, FR-MOD-10), all still Proposed until Isaac accepts; FR-PLC-15 gets Tolu's P17 answer (last 6 months, by visit date). P16: Tolu chose the middle option, waiting for Isaac. Counts unchanged: 143 functional and 77 non-functional requirements.
- 2026-10-15, Claude for Tolu: place review (Claude, then an outside review by ChatGPT that Tolu asked for): added FR-POST-21 to 23 (move a post; confirm the place; search-first place step), FR-PLC-13 to 20 (place corrections, tag and price rules, nicknames, renamed places, imports that respect the team, decision reasons and undoable merges, a private note on approval) and FR-MOD-10 ("Wrong place" reports), all Proposed. FR-POST-22 would amend 0011 point 2. Now 143 functional and 77 non-functional requirements.
- 2026-10-15, Junior for Isaac: Isaac accepted Tolu's proposals: FR-PLC-12 Accepted; FR-MAP-12 amended with Isaac's condition (the preview shows one person's post as such, never as the place's verdict; pin colour and ranking wait for 3 people). Counts unchanged: 131 functional and 77 non-functional requirements.
- 2026-10-15, Junior for Isaac: system architecture accepted by Isaac (except backups in a separate AWS account; Tolu to agree). Added NFR-PERF-07, NFR-PERF-08, NFR-REL-08, NFR-REL-09, NFR-SEC-23, NFR-SEC-24, NFR-PRIV-10 to 12, NFR-AI-06 (section 15 A.6); FR-PLC-10 names anonymous totals as the exception; NFR-LEG-01 adds OpenStreetMap attribution. Now 131 functional and 77 non-functional requirements.
- 2026-10-15, Claude for Tolu: Tolu agreed to AI search as a filter picker (0008, AD-08, open question E10). NFR-AI-04 and NFR-SEC-15 Accepted. Counts unchanged: 131 functional and 67 non-functional requirements.
- 2026-10-15, Claude for Tolu: added FR-PLC-12 (each post always shows its own verdict and price; the 3-person minimum is for totals only), Proposed, accepted by Tolu, waiting for Isaac; FR-MAP-12 gains a proposed amendment (pin preview shows the newest visible post under 3 people), accepted by Tolu, waiting for Isaac. Now 131 functional and 67 non-functional requirements.
- 2026-10-15, Junior for Isaac: decision 0011 accepted with conditions by Isaac after an edge-case review. FR-PLC-11 and FR-POST-20 Accepted; FR-PLC-11 hides others' pending places; FR-POST-20 treats old photos as unknown and reports the beta figure per platform; FR-PLC-07 erases rejected places within 30 days; FR-PLC-01 all of Lagos; NFR-PRIV-02 amended (three uses). Counts unchanged: 130 functional and 67 non-functional requirements.
- 2026-10-15, Junior for Isaac: decision 0008 accepted with conditions by Isaac. NFR-REL-06, NFR-SEC-20, NFR-AI-03 and 05 Accepted; NFR-AI-04 and NFR-SEC-15 accepted by Isaac, with Tolu still to agree to the filter picker (AD-08); NFR-SEC-15 now also sourced from D0008. Counts unchanged: 130 functional and 67 non-functional requirements.
- 2026-10-15, Junior for Isaac: AI search design changed to the filter picker (system architecture AD-08; Isaac's change to 0008, Tolu to agree). NFR-AI-04 and NFR-SEC-15 reworded; still Proposed until 0008 is accepted. Counts unchanged: 130 functional and 67 non-functional requirements.
- 2026-10-15, Junior for Tolu: NFR-PRIV-02 gains a proposed amendment from decision 0011 point 6 (three allowed uses of location; a place's pin is place data, not the member's location). Counts unchanged: 130 functional and 67 non-functional requirements.
- 2026-10-15, Junior for Tolu: decision 0011 (proposed): added FR-PLC-11 (same-place prompt) and FR-POST-20 (photo-location check on the phone); FR-PLC-01 and FR-PLC-07 gain proposed notes (all-Lagos import; fixed spots only in the beta). Now 130 functional and 67 non-functional requirements.
- 2026-10-15, Junior for Isaac: decision 0010 accepted by Isaac. FR-POST-19, NFR-COST-02 and NFR-PRIV-09 Accepted; NFR-PRIV-09 now requires a keyed hash (Junior's refinement, accepted); FR-POST-07 reworded so its publish time comes from FR-POST-19. Counts unchanged: 128 functional and 67 non-functional requirements.
- 2026-10-15, Junior for Isaac: decision 0009 accepted with Isaac's change (foreign numbers from a founder-set allowlist, not +234 only). FR-AUTH-13 to 19, NFR-REL-07, NFR-SEC-21 and NFR-SEC-22 Accepted; FR-AUTH-14, NFR-REL-07, NFR-SEC-21 and NFR-SEC-22 reworded for the allowlist; FR-AUTH-03 to 06 moved to Later; FR-AUTH-11 Dropped (replaced by FR-AUTH-19). Counts unchanged: 128 functional and 67 non-functional requirements.
- 2026-10-15, Junior for Tolu: E7 answered (FR-MOD-09 added, Accepted with Isaac's AD-18); E12 answered (FR-MAP-04 reworded with the ranking formula); decision 0010 proposed: FR-POST-19 (post timer) added, NFR-COST-02 and NFR-PRIV-09 reworded, NFR-SEC-21 gets Tolu's starting limit. Now 128 functional and 67 non-functional requirements.
- 2026-10-15, Junior for Tolu: decision 0009 (phone and SMS code sign-in for the beta, proposed; amends 0006 row 20): added FR-AUTH-13 to 19, NFR-REL-07, NFR-SEC-21, NFR-SEC-22, all Proposed. Accepted FR-AUTH-03 to 06 and 11 are unchanged until Isaac decides. Now 126 functional and 67 non-functional requirements.
- 2026-10-14, Tolu (EC-78): FR-POST-13 joins FR-POST-17 in flag mode during the private beta; flagged ratings stay in totals, and hold mode starts before public launch. Requirement counts unchanged: 119 functional and 64 non-functional.
- 2026-10-14, Junior for Tolu: P13 decided; added FR-AUTH-12 (one welcome screen, no slideshow, line without unprovable claims). Now 119 functional and 64 non-functional requirements.
- 2026-10-14, Junior for Tolu (T17): FR-POST-12 clarified (earlier ratings count in full once the account passes); **FR-POST-17 amended** (flag mode in the private beta, hold mode before public launch); added FR-TEAM-04 (beta invite group, moderators only). Now 118 functional and 64 non-functional requirements.
- 2026-10-14, Junior for Isaac (consistency review of Tolu's branch): added FR-AUTH-11 (recovery without a phone, proposed); FR-MAP-12 now counts people, not ratings; NFR-SEC-14 covers email-code abuse. Now 117 functional and 64 non-functional requirements.
- 2026-10-14, Junior for Isaac (review of Tolu's branch): added FR-VEN-06 (accounts linked to a venue's claimed page can't rate it), which replaces 0003's phone-based rule now that phone is optional. Now 116 functional and 64 non-functional requirements.
- 2026-10-14, Junior for Tolu: decision 0008 (tech stack, proposed): added NFR-REL-06, NFR-SEC-20, NFR-AI-03 to 05; NFR-COMP-03 reworded (still Open). NFR-AI-03 narrows FR-SRCH-02 for the beta without changing it. Now 115 functional and 64 non-functional requirements.
- 2026-10-14, Junior for Tolu: sign-in decided (OQ E13; FR-AUTH-03 to 06 accepted); 0007 accepted (FR-POST-15, FR-TEAM-03 accepted); rating integrity without a required phone: added FR-POST-16 to 18, FR-MAP-12, FR-MOD-08, NFR-PRIV-09. Now 115 functional and 59 non-functional requirements.
- 2026-10-14, Junior for Isaac: added FR-POST-15 (past visits) and FR-TEAM-03 (founding posters excluded from measures) from decision 0007 (proposed). Now 110 functional and 58 non-functional requirements.
- 2026-10-14, Junior for Isaac: added NFR-SEC-14 to 19 from the threat model. Now 108 functional and 58 non-functional requirements.
- 2026-10-14, Junior for Isaac: review pass. Added FR-PROF-09 to 11, FR-PLC-10, FR-FEED-05, FR-NOT-04, FR-MOD-07, NFR-REL-04 and 05, NFR-SEC-11 to 13, NFR-PRIV-08 (photo location metadata); clarified FR-POST-07, FR-POST-13, FR-SRCH-02, FR-SET-03, NFR-SEC-03, NFR-PRIV-05. Now 108 functional and 52 non-functional requirements.
- 2026-10-14, Junior for Isaac: v1, 101 functional requirements in 16 groups, 46 non-functional requirements in 11 groups, 10 out-of-scope items.
