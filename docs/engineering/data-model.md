# NOW data model and data map

**Owner:** Tolu. **Status:** Draft v1 by Junior, 2026-10-14. Logical model only: tables, field names and storage come with the technical design (stack chosen: D0008, 2026-10-15). Lawful bases and retention periods are **proposals for the lawyer** (legal items 10, 12, 19). **Change control:** Isaac, Tolu or Junior only, via an approved pull request ([document register](../document-register.md)). Rule: any change that touches personal data updates this document in the same pull request (NFR-PRIV-01).

## 1. Entities (logical)

| Entity | Key fields | Personal data? | Who can see it |
|---|---|---|---|
| **Member** | member ID (unguessable), username, display name, photo, bio, home city, account type (public or private), "18 or over" flag, interests, created date, status (active, hidden for deletion, banned) | Yes | Profile fields per [following and friends](../product/following-and-friends.md) §4 |
| **Sign-in method** | member ID, type (phone only in the beta, D0009; Google, Apple and email Later), phone number, optional recovery email | Yes | The member; founders only for support, logged |
| **Session** | member ID, device, token reference, created, expires | Yes | Nobody (system) |
| **Abuse signal** (`abuse_signals`, `rating_flags`, DB-63) | member ID, kind (device or network), a keyed hash (HMAC under its own Vault key) of the install ID or the IP address Cloudflare saw, when last seen; recorded as the member makes a rating. A flagged rating keeps its item and the signal names (never the values) | Yes | Moderators only through burst items; founders for investigations, logged |
| **Follow** | follower ID, followed ID, created | Yes | Per account type (FF §4) |
| **Follow request** | requester ID, private account ID, created, state | Yes | The two members |
| **Block / Mute** | member ID, other member ID, type, created | Yes | Only the member who set it |
| **Audience list** | list ID, owner ID, name | Yes | Owner only |
| **List member** | list ID, member ID, added date | Yes | Owner only (never other members, FR-AUD-05) |
| **Place** | place ID, public share ID (random), name, category, coordinates, area, source (Overture or member), Overture ID, status (live, pending approval, closed, merged into), the fields the team corrected (never overwritten by an import); import links (Overture ID, source datasets, release) and import reviews (DB-47) | No (businesses); member-added pending places are linked to their adder | Public once live; pending: adder and their friends |
| **Post** | post ID (unguessable), author ID, place ID, verdict (Worth it, Mid, No), price bucket (optional), vibe and practical tags, text (optional), audience (public, friends, list ID, picked, only me), publish time, created date, status (scheduled, live, held, hidden, removed, deleted) | Yes | Per audience (FF §3). Shown with date only |
| **Pending audience change** (`post_audience_pending`, DB-21) | post ID, member ID of each person waiting to join when a widening applies (the new audience and due time are on the post, DB-27); grants nothing | Yes | Author only (system architecture F-07); deleted with the post, the member, or when the two stop being friends |
| **Private member details** (`member_private`) | member ID, "18 or over" (always true), accepted community rules version, home area, time zone, interests, strikes, posting and rating restrictions, legal hold | Yes | Owner and staff only; the legal hold is staff only and never shown to the member (NFR-PRIV-04) |
| **Invite** (`invites`) | invite ID, code (random, 12+ characters), inviter ID, created, expires, revoked, used by, used date | Yes | Inviter; staff (invite groups, FR-TEAM-04); the referral measure counts uses only |
| **Tester list** (`beta_testers`) | keyed hash of a tester's phone number, date added | Pseudonymous | Nobody (system): the SMS hook checks it and answers every number the same way (EC-80); deleted 30 days after the beta ends, like the participant sheet (T9; Tolu, 2026-10-21) |
| **Age refusal** (`age_refusals`) | keyed hash of the phone number, date | Pseudonymous | Nobody (system); kept 30 days |
| **Rate-limit counter** (`rate_buckets`, DB-04) | key (a member ID or a keyed hash of a phone number or country, never the raw value), action, window start, count | Pseudonymous | Nobody (system); deleted by the daily clean-up once the window ends |
| **Sign-in attempt** (decision 0012) | random attempt ID, keyed phone hash, VerifyNow `verificationId`, install ID, expiry, wrong-guess count | Yes | Sign-in service only; expire after use or code expiry |
| **Internal sign-in address** (decision 0012) | random `.invalid` address used only by Supabase Auth to create and start a session for a phone-based account | Yes | Supabase Auth only; never shown or used for mail; deleted with the account |
| **Price giver** (`price_givers`) | place ID, member ID (who gave a price, for the 3-distinct-person price threshold) | Yes | Nobody (system) |
| **Picked audience** (`post_picks`, E19) | post ID, member ID | Yes | Author only |
| **Post audience snapshot** (`post_audience`, DB-21) | post ID, member ID, and the list they came from (empty for picks): who a list or picked post was shared with at publish | Yes | Nobody directly; `can_view` reads it. Deleted with the post, the member or the list, when the member leaves the list, or when the two stop being friends |
| **Post photo** | photo ID, post ID, stored file reference (metadata stripped, NFR-PRIV-08), order | Yes (may show people) | Same as the post |
| **Ranking comparison** | member ID, place A, place B, preferred, date | Yes | The member only (private ranked list) |
| **Been here** | member ID, place ID, date | Yes | The member only; never used in public outputs or ranking (P16) |
| **Save** | member ID, place ID, date, attached link (share-in) | Yes | The member only; no public count and never used in public outputs or ranking (P16) |
| **Like / Comment** | member ID, post ID, text (comments), date, status | Yes | Anyone who can see the post |
| **Report** (`reports`, `moderation_items`, DB-60) | report ID, reporter ID, target (post, comment, photo, profile, place), reason, note (up to 500 characters, free text), date, whether the reporter's account was over 14 days old, outcome; an account purge keeps the report with no reporter | Yes | Moderators |
| **Moderation action** | action ID, moderator ID, target, action, reason, date | Yes | Founders |
| **Legal or government request** | request ID, from, date, what was asked, lawyer's view, action, member told (yes or no, and why) | Yes | Founders and the lawyer |
| **Notification** (`notifications`, DB-44) | member ID, type, related item, who did it, seen, created (orders the list; never returned) | Yes | The member, only while they may still see what it is about |
| **Risky-word list** (`risky_terms`, DB-62) | normalised word or phrase, date added; may later hold staff names (FR-POST-06) | Only if a staff name is added | Nobody through the API; founders and staff tools |
| **Notification settings** (`notification_prefs`) | member ID, the types switched off | Yes | The member |
| **Push token** (`push_tokens`) | member ID, Expo push token, last registered | Yes | Nobody (system) |
| **Founder alert** (`founder_alerts`) | kind (safety category or stalled job), moderation item, created, sent | No member data | Founders |
| **Analytics event** (`analytics.events`, DB-46) | `analytics_id` (a keyed hash of the member ID, never the ID), cohort, event name, short coded properties (no free text, no location), date, and in the beta the time | Pseudonymous | Founders (aggregates, the weekly report). Events stay pseudonymous after an account is deleted and go with the beta's deletion or after 13 months |
| **Place totals** | place ID, eligible public-post count, worth-it count, price bucket counts | No (derived from public posts only; no public summary below 3 eligible posts; saves and "Been here" taps excluded) | Public |

Location from the phone is used for three things only (NFR-PRIV-02, D0011): centring the map and fetching nearby places, place suggestions when posting, and one exact reading for a new place's starting pin. It is never stored against a member and never written to logs; only a confirmed place pin is kept, as the place's location.

## 2. Data map (proposals for the lawyer)

| Data | Why we keep it | Proposed lawful basis (NDPA) | Proposed retention |
|---|---|---|---|
| Account (username, profile fields, sign-in details, "18 or over") | To run the account | Contract | Until deletion, then a 30-day grace period |
| Posts, photos, comments, likes | The service members asked for | Contract | Until the member deletes them or the account; deleted posts erased 30 days after deletion |
| Beta invite group | Explaining rating-burst flags to moderators (FR-TEAM-04) | Legitimate interests | Deleted with the beta participant data on the fixed date (NFR-PRIV-07) |
| Abuse signals (IP address, device ID, rating times) | Detecting fake and coordinated ratings, only (NFR-PRIV-09) | Legitimate interest | D0010 (accepted 2026-10-15): 90 days rolling, longer only for open investigations, stored under a keyed hash (HMAC, secret key outside the database); the lawyer confirms the period. Built (DB-63): deleted daily 90 days after last seen, unless the member has a rating in an open burst item |
| Photo-location check result (D0011, accepted 2026-10-15): "matches", "far away" or "unknown" per photo, worked out on the phone; no coordinates or time | Moderator context and a beta measure | Contract | With the post |
| Follows, lists, blocks, mutes | Social features and safety | Contract | Until removed or account deletion |
| Saves, "Been here", ranking comparisons | The member's own record | Contract | Until removed or account deletion |
| Notifications and their settings (DB-44) | Telling members about activity they asked to hear about (FR-NOT-01, FR-NOT-02) | Contract | 90 days (proposed, Tolu to confirm), or until account deletion; settings until changed or deletion |
| Push tokens (DB-44) | Delivering pushes to the member's phones | Contract | Until sign-out on that phone, another member registers it, Expo reports it dead, or account deletion |
| Phone contacts (opt-in) | Finding friends | Consent | Matched in protected (hashed) form and not kept after matching |
| Location from the phone | Centring the map, Near you and This weekend (rounded to about 100 m); place suggestions when posting; one exact reading for a new place's starting pin (NFR-PRIV-02, D0011) | Consent (phone permission) | Not stored; only a confirmed place pin is kept, as the place's location |
| Confirmed pin of a member-added place (D0011 point 6, accepted 2026-10-15) | The place's location on the map; the adder is linked only while the place is pending, for moderators | Contract | Rejected places: pin, name and adder link erased within 30 days, ID kept (D0011 point 10; the daily clean-up does it 29 days after `places.rejected_at`, DB-36). Otherwise as long as the place exists; no time of the reading is kept |
| Reports and moderation actions | Safety, fair decisions, legal defence | Legitimate interests | 12 months after closing, longer if a legal matter is open |
| Legal and government requests | Legal obligation and accountability | Legal obligation | 3 years |
| Security logs (sign-ins, admin actions; the staff `audit_log`: staff ID, action, target IDs, a short reason) | Security | Legitimate interests | 12 months |
| Analytics events | Running the beta and improving NOW | Legitimate interests | Beta event rows deleted on the beta data-deletion date, weekly aggregates kept; after launch 13 months with dates only, then aggregates (AD-15) |
| Beta participant sheet (names, numbers, Android testers' Google account emails for Play internal testing, interview notes) | Running the beta | Consent | Deleted 30 days after the beta ends (legal item 2, T9); one Google Sheet, founders' own accounts only |
| Profile extras: home area (optional), time zone, interests | Near you, "posted near you", the post timer, suggestions | Contract | Until removed or account deletion |
| Feed inbox (`feed_items`) | Building the Following feed fast; candidates only, re-checked on every read | Contract | The newest 300 per member (daily trim, DB-41); removed with the post, an unfollow or a block |
| Revocation log (`revocation_log`): kinds and IDs of access removals, no content (it does show who blocked, unfollowed or removed whom) | Replaying removals after a restore, and applying deletions to backup copies | Legitimate interests | As long as backups that predate the event exist: 40 days in the database, and only once copied off-site; the off-site copy is kept no longer than 40 days either |
| Service logs: Supabase API, auth and function logs; AWS function logs (no addresses or bodies); `pgaudit` exports of direct database access | Security, fixing faults, accountability | Legitimate interests | Supabase 7 days; AWS 14 days; `pgaudit` exports 12 months (as security logs) |
| Backups (encrypted database dumps and photo copies in a separate AWS account; proposed, open question E16) | Recovery | Legitimate interests | Rolling: dumps deleted at 35 days, after a 30-day lock (system architecture AD-20) |
| Sent to Amazon Web Services (map tiles, photos, public place pages; D0008 as changed by Isaac on 2026-10-15) | Showing the map, photos and share pages: the viewer's IP address and the map area or page viewed at CloudFront (access logs off); photos stored in S3 in London; encrypted database dumps, photo copies and revocation-log rows (IDs only) in a separate backup account; no account data beyond the encrypted dumps | Legitimate interests | AWS's data processing terms (check, legal item 24) |
| Sent to Cloudflare (Access for the staff console, Turnstile bot check; kept by Isaac on 2026-10-15) | Staff sign-ins to the admin console; for Turnstile, the visitor's IP address and browser signals when requesting a sign-in code; no member content | Legitimate interests | Cloudflare's own policy (check, legal item 24) |
| Sent to Expo's push service, then Google FCM and Apple APNs (system architecture section 7.4) | Delivering notifications: the push token and short generic text, no post content (NFR-SEC-18) | Contract | Expo's, Google's and Apple's own policies (check, legal item 24) |
| Sent to TikTok (share-in, D0008) | Reading the caption of a TikTok link a member shares in: the link only, from our server, never the member's identity | Contract | TikTok's own policy (check, legal item 24) |
| Sent to Sentry (EU; crash reporting, system architecture section 7.4) | Fixing crashes: crash reports with personal details scrubbed | Legitimate interests | Sentry's own policy (check, legal item 24) |
| Passed through GitHub (backup workflow, system architecture AD-20) | The weekly database dump passes through a scheduled workflow, encrypted before upload and never stored there | Legitimate interests | Not stored |
| Sent to Anthropic (AI search, D0008) | Answering a member's question: the question text only, with no member identity and no posts (AD-08, Isaac 2026-10-15); kept up to 30 days | Contract | Anthropic's API retention (check, legal item 24) |
| Sent to Resend (recovery emails, D0008 as changed by D0009) | Sending recovery-email checks to members who add a recovery email (FR-AUTH-19): the email address and the one-time code | Contract | Resend's own policy (check, legal item 24) |
| Phone number (verified; D0009) | Signing in and account security; never shown to anyone (FR-AUTH-15) | Contract | Until account deletion, then the 30-day grace period |
| Send tickets and device counters (proposed, system architecture EC-127) | Limiting sign-in code requests per device and network, against SMS pumping (NFR-SEC-21): a keyed hash of the phone number, the App Attest key ID or Play Integrity device signals, the caller's IP address | Legitimate interests | Tickets deleted when used or after about 2 minutes; counters kept as keyed hashes for 24 hours |
| Sent to Google (Play Integrity) and Apple (App Attest) (proposed, system architecture EC-127) | Proving a code request comes from our real app on a real phone: the app's attestation with device and app integrity signals; no phone number | Legitimate interests | Google's and Apple's own policies (check, legal item 24) |
| Sent to Message Central (VerifyNow, D0012; planned beta route) | Sending and checking sign-in codes: the phone number and one-time code; VerifyNow returns a `verificationId` to NOW's server | Contract | VerifyNow may log phone numbers and codes in URL requests; confirm data location and retention, ask for request-body support, and complete the DPA before tester data (D0012 condition 5) |
| Internal sign-in address (D0012) | Starting a normal Supabase session for a phone-based account; a random address on `.invalid`, not a contact address | Contract | Kept only with the account in Supabase Auth; deleted with the account |
| Registered installs (DB-13, F-02 step 5; FR-AUTH-18) | Each session's app install, so a member call from an unregistered install is refused, "log out of all devices" works, and a new phone can be told from a known one (recycled numbers, DB-59): a keyed hash (HMAC) of the install ID, never the ID itself; for known installs, the first and last date seen | Legitimate interests | Session row: deleted when the session ends. Known installs: until account deletion (no shorter limit yet; added 2026-10-29 by Junior for the founders and the lawyer to set one) |
| Recovery email (DB-13; FR-AUTH-19) | Account recovery and security messages (new sign-in, phone changed): the address encrypted, plus a keyed hash to find it without decrypting; a replacement waits 24 hours unless a fresh code confirms it | Contract | Until the member removes it or deletes the account; a verification request (the address encrypted, only a hash of its link) is deleted 7 days after it is used or expires |
| Email queue (DB-13, DB-59) | Sending recovery-email checks, security messages and sign-in codes by email through Resend: the kind of email, the member, and for a changed address the old address encrypted | Contract | 30 days |
| Sign-in email checks (DB-59; open question E14) | A dormant account (unused 90 days) signing in on a phone it doesn't know: a keyed hash of the emailed code and the hashed install that asked; 10 minutes and 5 tries | Legitimate interests | Deleted a day after it is made |
| Place merge records (DB-48) | Undoing a wrong merge of two places: which posts, ratings, saves and "Been here" moved | Legitimate interests | Saves and "Been here" emptied when the merge is undone or after 90 days (proposed, Tolu to confirm); the place-level record stays |

## 3. Open points
- Where the data is hosted, and the transfer basis if outside Nigeria (legal item 12, D0008). Supabase London and AWS London (D0008, accepted 2026-10-15), provisional until legal item 12.
- Which vendors process it (sign-in, maps, AI, analytics, storage) and their data agreements (legal item 24).
- Whether members' quick verdicts without a post (from "Did you go?") need their own record or live inside Post.
- The retention periods above, confirmed by the lawyer.
