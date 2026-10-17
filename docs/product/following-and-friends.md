# Following and friends

**Status:** Written by Junior on 2026-10-14 from decision 0006 (accepted) and Tolu's clarification on 2026-10-13. All of Junior's proposals here were accepted by Isaac on 2026-10-14. The rest of the app is in [user-walkthrough.md](user-walkthrough.md).

## 1. The words
- **Follow:** one-way. You follow someone to see their posts. They don't have to follow you back. Like TikTok and Instagram.
- **Follower:** someone who follows you.
- **Following:** the people you follow.
- **Friend:** two people who **follow each other**. Friendship is never one-sided and never automatic.
- **Suggestion:** "Followed by @tobi and 3 others you follow." Sharing people you follow with someone does **not** make you friends; it is only a reason the app suggests them.
- **Saved list:** a named group of your friends you pick once and reuse, like Snapchat's private stories or Instagram's Close Friends (for example "My people"). You can have several. Added by Isaac 2026-10-14.
- **Choose people:** a one-off pick of friends for one post, with "Save as list".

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
| **A saved list, or Choose people** | ❌ | ❌ | ❌ | ❌ | Only if on the list or picked | ✅ | ✅ |
| **Only me** | ❌ | ❌ | ❌ | ❌ | ❌ | ❌ | ✅ |

Rules behind the table (accepted by Isaac 2026-10-14):
- **Lists and picks hold friends only.** If someone stops being your friend, or you remove them from a list, they lose access at once to every post shared to that list or pick, old ones included.
- **List members never see who else is on a list,** and nobody is told when they're added or removed. A post shared to a list shows its viewers a small "shared with a list" label.
- **Posts stay up.** NOW's audience picker works like Snapchat's, but posts don't disappear after 24 hours; they are the map's memory.
- **A private account's posts never become public pins** on other people's maps.
- **Public place summaries use public posts only** and appear only after at least 3 eligible public posts; below that, the app shows the posts with their authors, not a place verdict. A friend's view may also include friends-only posts that friend can see. Private posts, saves and "Been here" taps never change what a stranger sees (P16, accepted by Isaac on 2026-10-17).
- **"3 people you follow went"** only counts posts *you* are allowed to see. Otherwise the line would leak friends-only and private posts.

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
- **Being friends adds:** their Friends posts; they can add you to their saved lists or pick you for a post; "@ada (friend) went" shown first on place cards. (Accepted by Isaac 2026-10-14.)

## 6. Controls
- **Unfollow:** you stop seeing their posts; if you were friends, the friendship ends, you drop off their lists, and you lose Friends and list posts at once.
- **Remove a follower:** they stop following you without being told; if you were friends, the friendship ends.
- **Private account:** switch any time. Existing followers stay; new ones must request. (Accepted by Isaac 2026-10-14.)
- **Block:** neither can find, follow, see or comment on the other; existing follows in both directions are removed; their comments on your posts disappear. The blocked person isn't told.
- **Mute:** you stop seeing their posts without unfollowing; they aren't told.
- **Report:** any profile, post, comment or photo.

## 7. How people find each other
- Search by username.
- Suggestions: "Followed by @tobi and 3 others you follow", "people posting near you", "places in common" (from public posts only).
- Phone contacts, only if the user chooses; numbers are matched in a protected (hashed) form, never stored raw.
- An invite link or QR code from the profile.

## 8. Anti-abuse and safety
- **Follow limits:** a cap on how fast someone follows (per day) and on follow-unfollow churn, never on the total number followed. They stop spam bots mass-following for attention, follow-for-follow games that fake follower counts, harassment by repeated follow-unfollow, and scripts copying posts. Set high enough that real people never notice. (Accepted by Isaac 2026-10-14; numbers set during the build.)
- Sign-in ([0009](../decisions/0009-phone-sign-in.md), accepted by Isaac on 2026-10-15): phone number and SMS code only in the beta, +234 plus a founder-set allowlist of countries. A verified phone is a brake, not proof of one person per account, so the rating checks in 0006 row 20 all stay. A suspicious account can be asked for an extra check (FR-MOD-08).
- Following never reveals where anyone is right now. No live location; posts show the date, never the time, and appear after a member-set timer, about 1 hour by default (decision [0010](../decisions/0010-post-timer-seeding-and-spend-caps.md), accepted 2026-10-15).
- Venues never see phone numbers or real identities; usernames are public.

## 9. Tests the build must pass before the beta
- A follower who isn't a friend can't read Friends posts, through the app or any endpoint.
- A friend removed from a list, or who stops being a friend, loses access at once to every post shared to that list or pick.
- List members can't find out who else is on a list, through the app or any endpoint.
- "Only me" posts are readable only by their owner.
- A private account's posts never appear on public maps, place pages, search or share pages.
- "People you follow went" never counts a post the viewer can't see.
- A public place summary does not show until there are at least 3 eligible public posts; a public price summary also needs 3 distinct price-givers. Below the summary threshold, show posts with their authors.
- A blocked user can't see, find, follow or comment through any endpoint when signed in (a guest sees only public content, RV1-09).
- Deleting a list ends access at once to every post shared with it (EC-92).
- Saved places and "Been here" taps are never visible to anyone else.

## Junior's proposals in this document (accepted)
Accepted by Isaac on 2026-10-14: lists and picks hold friends only (with the list rules above); a private account's posts never become public pins; the original anonymous-total threshold (amended by P16 on 2026-10-17); "people you follow went" counts only visible posts.

Also accepted by Isaac on 2026-10-14: friends listed first on place cards; switching to private keeps existing followers; follow speed and churn limits. The earlier anonymous-total threshold was amended under P16, accepted by Isaac on 2026-10-17.

Amended by P16, accepted by Isaac on 2026-10-17: public place summaries use eligible public posts only and require 3 such posts; friends' views may include friends-only posts visible to the viewer. Private posts, saves and "Been here" taps never change what strangers see.
