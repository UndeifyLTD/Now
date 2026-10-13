# Following and friends

**Status:** Written by Junior on 2026-10-14 from decision 0006 (accepted) and Tolu's clarification on 2026-10-13. Rules marked **(Junior's proposal)** need both founders to confirm (open question P13). The rest of the app is in [user-walkthrough.md](user-walkthrough.md).

## 1. The words
- **Follow:** one-way. You follow someone to see their posts. They don't have to follow you back. Like TikTok and Instagram.
- **Follower:** someone who follows you.
- **Following:** the people you follow.
- **Friend:** two people who **follow each other**. Friendship is never one-sided and never automatic.
- **Suggestion:** "Followed by @tobi and 3 others you follow." Sharing people you follow with someone does **not** make you friends; it is only a reason the app suggests them.
- **Selected friends:** specific friends you tap by name when you post.

## 2. Every possible relationship

| Between you and @ada | What it means | How it changes |
|---|---|---|
| Nothing | You don't follow each other | You tap Follow |
| You follow @ada | You see her public posts in your feed and on your map | She follows you back → friends |
| @ada follows you | She sees your public posts | You follow her back → friends |
| **Friends** | You follow each other | Either one unfollows or removes the other → friendship ends at once |
| Requested | @ada's account is private; your request is waiting | She accepts → you follow her; she declines → nothing |
| Blocked | One of you blocked the other | Everything stops both ways (section 6) |

When someone follows you back, both of you get: "@ada followed you back: you're now friends."

## 3. Who sees a post

| Post audience | Viewer has no account | Neither follows the other | Viewer follows the poster | Poster follows the viewer | **Friends** | Picked friend | The poster |
|---|---|---|---|---|---|---|---|
| **Public** (public account) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| **Public** (private account) | ❌ | ❌ | ✅ (approved follower) | ❌ | ✅ | ✅ | ✅ |
| **Friends** | ❌ | ❌ | ❌ | ❌ | ✅ | ✅ | ✅ |
| **Selected friends** | ❌ | ❌ | ❌ | ❌ | Only if picked | ✅ | ✅ |
| **Only me** | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ✅ |

Rules behind the table:
- **Selected friends are chosen from your friends only.** If one of them stops being your friend, they lose access to those posts at once. **(Junior's proposal.)**
- **A private account's posts never become public pins** on other people's maps. **(Junior's proposal.)**
- **Every audience counts anonymously in a place's totals** ("56 have been · 18 say worth it"), but only once at least 3 people have contributed, so a small number can't point to one person. The app tells you this when you post. **(Junior's proposal.)**
- **"3 people you follow went"** only counts posts *you* are allowed to see. Otherwise the line would leak friends-only and private posts. **(Junior's proposal; a security rule.)**

## 4. What each profile shows

| | Public account | Private account (not approved) | Private account (approved follower) |
|---|---|---|---|
| Username, display name, photo, bio, home city | ✅ | ✅ | ✅ |
| Follower and following counts | ✅ | ✅ | ✅ |
| Who they follow and who follows them | ✅ | ❌ | ✅ |
| Posts and their map | Public posts (plus Friends posts if you're friends) | ❌ | Their posts you're allowed to see |
| Saved places | ❌ never | ❌ never | ❌ never |
| "Been here" taps | ❌ never | ❌ never | ❌ never |
| Places in common with you | From public posts only | ❌ | From posts you can see |

No public rank, no streak, and no "who viewed your profile".

## 5. What following and friendship give you
- **Following someone:** their posts in your Following feed; their pins when the map switch is on "People I follow"; "people you follow went" on place cards.
- **Being friends adds:** their Friends posts; they can pick you for Selected-friends posts; "@ada (friend) went" shown first on place cards. **(Junior's proposal: friends listed before other people you follow.)**

## 6. Controls
- **Unfollow:** you stop seeing their posts; if you were friends, the friendship ends and you lose Friends and Selected-friends posts at once.
- **Remove a follower:** they stop following you without being told; if you were friends, the friendship ends.
- **Private account:** switch any time. Existing followers stay; new ones must request. **(Junior's proposal: switching to private does not remove existing followers.)**
- **Block:** neither can find, follow, see or comment on the other; existing follows in both directions are removed; their comments on your posts disappear. The blocked person isn't told.
- **Mute:** you stop seeing their posts without unfollowing; they aren't told.
- **Report:** any profile, post, comment or photo.

## 7. How people find each other
- Search by username.
- Suggestions: "Followed by @tobi and 3 others you follow", "people posting near you", "places in common" (from public posts only).
- Phone contacts, only if the user chooses; numbers are matched in a protected (hashed) form, never stored raw.
- An invite link or QR code from the profile.

## 8. Anti-abuse and safety
- **Follow limits:** a cap on follows per day and on follow-unfollow churn, to stop spam accounts. **(Junior's proposal: numbers set during the build.)**
- New accounts are phone-verified (one account per number).
- Following never reveals where anyone is right now. No live location; posts show the date, never the time, and appear 1 hour later by default.
- Venues never see phone numbers or real identities; usernames are public.

## 9. Tests the build must pass before the beta
- A follower who isn't a friend can't read Friends posts, through the app or any endpoint.
- A picked friend who stops being a friend loses access at once.
- "Only me" posts are readable only by their owner.
- A private account's posts never appear on public maps, place pages, search or share pages.
- "People you follow went" never counts a post the viewer can't see.
- Place totals under 3 contributors don't show.
- A blocked user can't see, find, follow or comment, through any endpoint.
- Saved places and "Been here" taps are never visible to anyone else.

## Junior's proposals in this document (to confirm, P13)
1. Selected friends are picked from friends only, and lose access when the friendship ends.
2. A private account's posts never become public pins.
3. Every audience counts anonymously in totals, from 3 contributors, and the poster is told.
4. "People you follow went" counts only posts the viewer can see.
5. Friends listed before other people you follow on place cards.
6. Switching to private keeps existing followers.
7. Daily follow limits and churn limits.
