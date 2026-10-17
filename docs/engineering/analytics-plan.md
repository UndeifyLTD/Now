# NOW analytics plan

**Owner:** Isaac. **Status:** Draft v1 by Junior, 2026-10-14. The analytics tool is chosen with the stack; the events and definitions below are tool-independent. **The measure definitions in section 3 must be locked together with the beta pass marks (open question T14)**, and frozen once the beta starts. **Change control:** Isaac, Tolu or Junior only, via an approved pull request ([document register](../document-register.md)).

## 1. Rules
- **No ad trackers** and no third-party advertising SDKs (NFR-MAINT-02).
- Events carry a **pseudonymous member ID**, never a name, username, phone number or email.
- **No free text** in events (no post text, no search queries) and **no exact location**; an area name at most.
- Events only for decisions we will actually make; nothing "just in case".
- Kept 13 months, then aggregates only ([data map](data-model.md)). **Beta events:** on the beta data-deletion date the beta's event rows are deleted and only weekly aggregates kept; events kept after launch store the date only, never a time (system architecture AD-15).
- Members are told in the participant notice and the privacy notice what is counted and why.

## 2. Events

| Event | When it fires | Properties | Feeds |
|---|---|---|---|
| `app_opened` | App comes to the foreground | is_member | Repeat use |
| `signup_completed` | Account created | sign_in_type, came_from_invite (yes/no) | Activation, Referral |
| `invite_link_created` | Member creates an invite link or QR | — | Referral |
| `invite_accepted` | Someone signs up through a member's invite | inviter pseudonymous ID | Referral |
| `follow_created` / `follow_removed` | Follow or unfollow | became_friends (yes/no) | Following |
| `save_created` / `save_removed` | Place saved or unsaved | source (map, place page, share-in, AI search) | Saves |
| `been_here_tapped` | "Been here" | from_did_you_go (yes/no) | Activation |
| `post_published` | A post goes live (after any delay) | audience type, photo count, has_text, has_price, verdict, delayed (yes/no) | Posting, Activation |
| `post_held` | A post or comment is held for review | reason category | Moderation load |
| `comment_created` / `like_created` | Comment or like | — | Engagement |
| `share_link_created` | Place shared out | — | Referral (supporting) |
| `share_page_opened` | Someone opens a shared place page on the web | has_app (yes/no), no identity | Referral (supporting) |
| `share_in_received` | Share from TikTok or Instagram arrives | source (TikTok, Instagram) | Share-in usage |
| `share_in_resolved` | The member finishes "Which place is this?" | outcome (suggestion picked, searched, place added, abandoned) | Share-in usage |
| `ai_search_used` | AI search question asked | result_count (no question text) | AI usage |
| `ai_answer_reported` | Member reports AI search results as wrong | — | AI quality (NFR-AI-01) |
| `did_you_go_answered` | Answer to the "Did you go?" prompt | answer (yes, no, dismissed) | Activation, Saves |
| `report_submitted` | Any report | target type, reason category, post_was_moved (yes/no) | Moderation load |
| `place_added` / `place_approved` | Member adds a place; team approves it | — | Places |
| `post_place_changed` | Author moves a post to another place (FR-POST-21, proposed) | outcome (moved, refused after the limit, cancelled); days since posting (0–1, 2–7, over 7); moves of this post so far | Places: whether the 7-day limit fits |
| `place_problem_reported` | "Something's wrong with this place" (FR-PLC-13, proposed) | reason | Places, Moderation load |

## 3. Measure definitions for the beta (proposed; lock with T14)

| Measure | Exact definition |
|---|---|
| **Activation** | Share of new members who, within 24 hours of `signup_completed`, have at least one `follow_created`, `save_created` or `post_published`. |
| **Posting** | Share of beta members with at least one `post_published` within 14 days of joining. |
| **Following** | Share of beta members following at least 3 people at the end of week 4. |
| **Saves** | Share of beta members with at least 3 saves at the end of week 4. |
| **Repeat use** | Share of beta members "active" in week 4: `app_opened` on at least 2 different days that week, or at least one save, post, follow or comment that week. |
| **Referral** | Share of beta members with at least one `invite_accepted` that the team did not prompt (the team never asks testers to invite people during the beta). |

**Place depth** (proposed by Claude, accepted by Tolu and Isaac on 2026-10-15; public-summary rule updated under P16 on 2026-10-17). Of all places with at least one post, the share with at least 3 eligible public posts, the point at which a public summary can show (FR-PLC-04). Reported weekly, with and without founders and founding posters. This is how "a near-empty map", decision 0010's revisit condition, is measured. **Near-empty** (Isaac, 2026-10-15, starting point to review with Tolu): under 25% of posted places reaching at least 3 eligible public posts by the end of week 3. Places added by members are reported separately from Overture places, as a check on how good the import is.

Also tracked, no pass mark: the share of testers who say in the week-4 survey that a NOW post changed where they went; share-in use and outcomes; AI search use and reported wrong answers; share of posts with a price; moderation time per week; reports per 100 members.

## 4. Reporting
- A weekly beta summary for both founders: the six measures, the extra tracking, and moderation load.
- Founders' own accounts, team accounts and founding posters (decision 0007) are excluded from every measure.
- Results are compared between testers who are the founders' close friends and the rest (risk R-31).
