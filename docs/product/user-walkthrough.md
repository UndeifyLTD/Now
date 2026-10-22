# NOW user walkthrough

**Status:** Written by Junior on 2026-10-14 from decision 0006 (accepted), with the place-summary and public-visibility rules amended by P16, accepted by Isaac on 2026-10-17. Junior's proposals were accepted by Isaac on 2026-10-14, except the welcome screen, which Tolu decided on 2026-10-14 (P13). Following and friends are explained in full in [following-and-friends.md](following-and-friends.md).

## 1. Getting the app
- The user finds NOW (working name) on Google Play or the App Store and installs it. The app is kept small and light on data.

## 2. First open, no account
1. **Welcome screen.** One screen, no slideshow: "See where people actually go: their photos, what they spent, and whether it was worth it." Two buttons: **Explore** (straight to the map as a guest) and **Sign up / Log in**. Decided by Tolu, 2026-10-14 (P13). The line makes no claim we can't prove (0005).
2. **Location.** The app explains first ("We use your location only to show spots near you. No other member ever sees it." The map service sees the area being viewed, as with any map; see the data map.) and then the phone asks. If the user says no, they pick an area by hand (Lekki, VI, Yaba, Ikeja, Abuja…). Location is never required.
3. **The map (home).**
   - Public pins around the user. Zoomed out, only the most popular show (eligible public-post ratings over the last 90 days); saves never affect public ranking or break ties. Zooming in shows more. Nearby pins group into a bubble ("12 spots") until you zoom in.
   - Public summary values appear only after at least 3 eligible public posts; a price summary also needs 3 distinct people who gave one. Below the threshold, the map does not show a rolled-up summary.
   - Places with no posts and no photo get no pin, but can be found in search.
   - **Top of the screen:** the "This weekend near you" strip (the best recent public posts nearby, swipeable). On Monday to Wednesday it reads "Tonight near you". **(Accepted by Isaac 2026-10-14: the day switch, taken from 0003.)**
   - **Chips:** All, Eat, Drinks, Cafés, Go out, Outdoors, Free or cheap.
   - **Switch:** Everyone / People I follow (needs an account).
   - **List view** button, for light data use.
   - **Bottom bar:** Map · Search · + · Feed · Profile.
4. **Tap a pin: the preview card.** Name, area and the best photo. A public summary appears only after 3 eligible public posts; below that, show visible posts with their authors. A friends' view may also include friends-only posts the viewer can see. Never show public "Been here" or save counts. Show "people you follow went" only for posts the viewer can see. Buttons: **Save · Share · Open**.
5. **The place page.**
   - A photo grid from public posts.
   - A summary from eligible public posts only: worth-it percentage, price per head and vibe/practical tags (dress code, parking, noise, group size). It appears only after 3 eligible public posts; a friends' view may include friends-only posts the viewer can see. The price summary also needs 3 distinct price-givers.
   - The posts: people you follow first, then newest or most liked (a toggle).
   - Directions (opens Google Maps or Apple Maps). Report.
   - A team-seeded place shows "NOW team · visited [date]".
6. **Tap a post.** Photos, the words, Worth it / Mid / No, the price (if given), tags, likes and comments, the date (never the time) and the poster's username.
7. **Tap a username: their profile.** Username, display name, photo, bio, home city, followers and following, places been. A public account shows their Posts and Map; a private account shows "This account is private" and a Follow button that sends a request.
8. **Search.** Places, areas and usernames work without an account. AI search ("cheap rooftop for 6 in Lekki this Saturday") needs an account. **(Accepted by Isaac 2026-10-14: AI search behind sign-up, because each question costs us dollars and invites abuse.)**

## 3. Signing up
The app asks the user to sign up the moment they try to save, like, comment, follow, post or use AI search. After signing up, the action they tried completes.

1. **Sign-in method ([0009](../decisions/0009-phone-sign-in.md), proposed by Tolu, accepted by Isaac on 2026-10-15):** in the beta, phone number and SMS code only, no password. +234 is preset; numbers from a short allowlist of countries the founders pick are also accepted, for Nigerians who use a foreign number. Asked for only when a guest tries something that needs an account; exploring and opening friends' shared links never need one. (Replaces Tolu's 2026-10-14 answer: Google, Apple or email, phone optional, 0006 row 20; those may come later as extra ways in.)
2. **Date of birth.** Under 18 can't continue (adults only at launch). **(Accepted by Isaac 2026-10-14: ask for the date of birth, keep only "18 or over", don't store the date.)**
3. **Username** (required, unique; letters, numbers, dot and underscore). **(Accepted by Isaac 2026-10-14: can be changed, at most once every 30 days, so people can't hop names to dodge reports.)**
4. Optional: **display name** (real name or not), **photo**, **bio**, **home city**.
5. **Account type.** Public (anyone can follow you and see your public posts) or private (people must request to follow). **(Accepted by Isaac 2026-10-14: public by default, explained in one line; switchable any time.)**
6. **"Follow a few people to get started."** Popular posters near you and, if you allow it, people from your contacts. Can be skipped.
7. **Interests** (optional): eat, drinks, cafés, go out, outdoors, free or cheap.

The profile is created in steps 3–5 and edited any time from the Profile tab.

## 4. Everyday use

### Saving
- **Save** on a pin or place page puts it in the user's **Saved** list. Only they see it. It does not change any public summary, ranking or search result (P16, accepted by Isaac 2026-10-17).
- **"Did you go?"** A few days after saving, the app asks once: "Did you go to [place]?" Yes → "Been here" plus an optional one-tap Worth it / Mid / No. **(Accepted by Isaac 2026-10-14, carried over from 0003's "Did you go?")**

### "Been here"
- One tap on the place page. **Private to the user; it never shows on their profile unless they post, and does not change any public summary, ranking or search result (P16, accepted by Isaac 2026-10-17).** **(Accepted by Isaac 2026-10-14.)**

### Posting (the + button)
1. **Pick the place:** nearby suggestions (if location is on) or search. If it's missing, **Add a new place**: name, category, drop a pin. A new place shows only to the person who added it and their friends until the team checks it. Users are told never to pin homes.
2. **Photos:** 1–5, compressed on the phone before upload. People can be in them.
3. **Worth it / Mid / No** (required). Isaac kept this over star ratings on 2026-10-14; the wording may change later.
4. **Price per head** (optional; "Skip" one tap away): under ₦10k, ₦10–20k, ₦20–35k, ₦35k+.
5. **Tags:** vibe and practical.
6. **Write something** (optional, with a length limit). Posts with risky words ("scam", "poison", "fraud", named staff) are held and checked; the user sees "Your post is being checked and will show soon."
7. **Who sees it** (like Snapchat's story picker): **Public** · **Friends** · **your saved lists** (for example "My people") · **Choose people** (a one-off pick, with "Save as list") · **Only me**. The first time, the app asks for a default. Rules for lists are in [following-and-friends.md](following-and-friends.md).
8. **When it shows ([0010](../decisions/0010-post-timer-seeding-and-spend-caps.md), accepted by Isaac 2026-10-15):** the member keeps the default (about 1 hour, plus a small random extra of up to about 30 minutes), turns a dial to their own delay (5 minutes to 24 hours, used exactly), picks tonight or tomorrow morning (with the same random extra), or taps **Post now**. Under an hour, the app says people may then know they're there. Posts show the date, never the time. No live location.
9. The user can later **edit** the words and tags, **change who sees it**, or **delete** it.

### Feed
- **Following:** posts from people you follow (that you're allowed to see), newest first.
- **Near you:** popular public posts around you.

### Likes and comments
- Anyone who can see a post can like it and comment. Comments follow the same guardrails as posts. The poster can delete comments on their own post and turn comments off (accepted by Isaac 2026-10-14).

### Sharing a place out
- **Share** on a place sends a link (WhatsApp, Instagram, anywhere). It opens a public web page with the photo, price and worth-it rate, and a "Get the app" button. The link says nothing about who shared it.

### Sharing into NOW from TikTok or Instagram
1. In TikTok or Instagram, tap Share and choose NOW.
2. "Which place is this?" For TikTok, place names from the caption are suggested; otherwise a search box. The user picks the place or adds it.
3. Saved privately to Saved with the link attached, to reopen the video later. Nothing is downloaded or reposted.

### Notifications
- New follower, follow request, "@x followed you back: you're now friends", likes, comments, "someone you follow posted near you", "Did you go?". Each type can be switched off. Lock-screen text never shows private details.

## 5. Settings, privacy and safety
- **Account:** public or private; default post audience; saved lists (create, rename, add or remove friends); contacts on or off; location on or off; notifications by type.
- **People:** blocked and muted accounts; remove a follower; follow requests.
- **Report:** any post, comment, photo ("I'm in this photo and didn't agree"), profile or place.
- **Your data:** download your data; delete your account (inside the app, required by Apple, Google and the NDPA). **(Accepted by Isaac 2026-10-14: a 30-day grace period before deletion is final, so a hijacked account can't be wiped instantly.)**
- **Security:** log out of all devices; account recovery that survives a SIM swap (open question E4).

## 6. What a venue sees (later, when money starts)
- A venue claims its page, replies once under each post (labelled "Venue reply"), and reports factual errors or fake posts. It can pay for a clearly labelled Promoted pin or card that still shows its real rating. It never sees phone numbers or real identities, and can never remove posts or buy ratings.

## 7. Not in the first release
- Live location, chat and direct messages, groups and voting, events, tickets and bookings, money from venues, public ranks and streaks.

## Junior's proposals in this document
Accepted by Isaac on 2026-10-14: the "Tonight / This weekend" day switch; AI search needs an account; date of birth with only "18 or over" kept; username changes at most once every 30 days; accounts public by default; the "Did you go?" prompt; "Been here" taps private; comment controls; a 30-day grace period on account deletion.

Decided by Tolu on 2026-10-14: one welcome screen, no slideshow (P13).
