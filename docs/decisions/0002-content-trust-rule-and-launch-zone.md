# 0002: Content model, trust rule and launch zone

> **Amended by [0010](0010-post-timer-seeding-and-spend-caps.md)** (proposed by Tolu, accepted by Isaac on 2026-10-15): §3's focus on Lekki Phase 1 and VI is replaced by seeding wherever the founders and founding posters go, with no focus area, and posts use a member-set timer instead of a fixed hour (no live location). §3 below is kept as history; zone safety now covers Lagos (legal item 31).

**Status:** Accepted as amended by 0006 on 2026-10-14. Proposed by Isaac on 2026-10-13; Tolu's 0006 keeps the parts it doesn't change; Isaac accepted 0006.

> **Amended by 0006.** Where they conflict, 0006 wins: users build the content and the team seeds one area (§1); no venue sales until users and interactions are proven (§3); posts appear 1 hour later by default and show the date, never the time, replacing the 24-hour delay on friends' visits (§5). The trust rule, one area first and the other safety rules stand.

## Isaac's vision (his words, summarised)
Lagos has a lot of good spots that people don't know about. Vendors currently pay influencers, who often hype or lie. NOW becomes "the influencer that doesn't lie": real pictures and real experiences of places. Vendors pay NOW for exposure instead of paying influencers. Users have friends on the app and can see where their friends went, their photos and what they thought, as on Beli.

## Decisions

### 1. Content comes from both us and users, in order (Isaac chose option C)
- **At launch:** the NOW team seeds the focus zone with honest posts from our own visits, plus a weekly round-up of new openings.
- **Later:** users' rankings and photos after their own visits take over as people join.
- **Rejected:**
  - Users only: the start is too slow.
  - Us only: it doesn't scale, and being paid by vendors would recreate the influencer conflict.

### 2. Trust rule: vendors pay for visibility, never for the verdict
- **What vendors can pay for:**
  - a "Promoted" label
  - a featured slot
  - offers
  - event pushes
  - insights about their visitors
- **What vendors can never pay for:** rankings, ratings or visitor photos. Those come only from real visitors and can't be bought or removed.
- **Vendors get a public right of reply,** one reply per verdict. They never get removal.
- **Why:** if vendor money could change what NOW says, we become a bigger version of the dishonest influencer. Yelp has fought that accusation for years.

### 3. Launch zone: open across Lagos, focus on Lekki Phase 1 and VI
- **Anyone in Lagos can sign up, rank and post.** Overture Maps place data gives every area a baseline list of places.
- **All founder effort starts in Lekki Phase 1 and Victoria Island:** our honest posts, the new-openings round-up, vendor sales and ambassadors.
- **Once that zone runs without us pushing it,** we move the effort to the next zone (Yaba, Ikeja, Surulere).
- **Why Lekki and VI:**
  - 14 of the 15 Lagos venues that opened in late 2025 are there.
  - Vendors there already pay influencers ₦84K–₦2.5M per post.
  - People there go out weekly.
- **Isaac's original idea was all of Lagos at once.** This decision keeps Lagos-wide access, but concentrates effort in one zone so we don't end up with an empty app everywhere.
- **Choose the first zone by who we can recruit, not only by where the money is** (adopted 2026-10-13 from the ChatGPT report review).
  - Lekki/VI is the default.
  - Before the test starts, Isaac and Tolu list the real friend groups they can recruit. If most are in Yaba or around UNILAG, or on the mainland, the first test runs there and Lekki/VI follows.
  - Vendor sales can still start in Lekki/VI.

### 4. What we cover in version 1
- **In:** food, drink, lounges, cafés and hangouts.
- **Also in: outing spots** (widened 2026-10-13 from the ChatGPT report review). Game lounges, beaches, art spaces, football pitches, pop-ups and other little-known hangouts. This fits Isaac's "spots people don't know about" better than food and drink alone.
- A "Free or cheap this Saturday" chip sits alongside the vibe chips.
- **Later, maybe:** other places that need exposure, such as churches. Their habit is different: people pick one and go weekly rather than keep discovering new ones.

### 5. Safety defaults (non-negotiable)
- Users post *about* a place, never "I'm here now".
- Friends' visits show at least 24 hours late, without the time of day.
- No live location for individuals. No pins for homes or hostels.
- Only aggregate counts are shown.
- We assume campus users may be under 18.

### 6. Privacy and access-control requirements (proposed 2026-10-13)
Adopted by Isaac from Junior's review of Tolu's brief (`docs/research/2026-10-13-tolu-brief-review.md`). Proposed; Tolu may challenge.

**Three kinds of location data, kept apart:**
- **Place activity:** saved, been there, recommended. "Been there" is what the user says, never proof they were physically there.
- **Plans:** future outings with a group.
- **Live location:** not built (section 5).

**Visibility:**
- Every saved place, verdict, photo and plan has its own audience: public, friends, selected people, plan members, or only me.
- Defaults are conservative and explained. A public profile does not make saved places or plans public.
- Following or being friends never reveals private saves or plans.
- Blocking overrides every other visibility rule.

**Plans and invite links** (plans are deferred with groups, 0003 "Isaac's changes"; the plan rules apply when they are built, the invite-link rule applies to friend invites now):
- Private plans are visible only to members and invitees.
- Invite links can be revoked and expire. (Vote links are deferred with groups, 0003 "Isaac's changes"; if built, they follow the same rule and show only the shortlist.)
- A shared place link opens a public place page that carries nothing about the person who shared it.
- Someone who leaves or is removed from a plan stops seeing its new content.

**Notifications:**
- Lock-screen text never shows a private plan's place, time or members.

**Enforced on the server:**
- Permissions are checked on the server or database, never only in the app.
- Before launch, automated tests prove at least that:
  - a friend can't read private saves
  - a non-member can't read a private plan, its votes or comments
  - a blocked user can't reach protected content
  - a removed member loses access
  - an imported link can't bypass visibility
  - a private profile doesn't leak through search or public endpoints
  - a venue account can't see who rated it, through the app, insights or any endpoint (decision 0004, R1)
  - the plan and imported-link tests apply once those features are built

**Link import ("Paste a Reel", decision 0003; deferred from the MVP 2026-10-13, these rules apply when it is built):**
- The server fetches only allowed domains (Instagram, TikTok to start) over HTTPS, and never internal or private network addresses, including after redirects (SSRF protection).
- Limits on redirects, response size, time and file type.
- Keep only the source link and the metadata we need. Never download or republish creators' media.
- If the place can't be matched with confidence, the user picks it; we never create a guessed place.

## Parked
**AI cloning.** Isaac raised it: anyone can now clone an app in a weekend.
- Consequence: open-sourcing the code on day one hands competitors the blueprint.
- The code was never the moat. The users, the content and the trust are.
- Revisit the open-source plan before any public release.

## Revisit when
- The Lekki/VI zone fails the week-4 bar, or
- vendor revenue turns out to need influence over verdicts. That would break rule 2.
