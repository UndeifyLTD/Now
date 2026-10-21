# Contracts between the two builders

**Owners:** Isaac and Tolu, jointly. **Status:** v1, agreed by Isaac and Tolu on 2026-10-15 (CON-01); P16 resolved by both founders on 2026-10-17 and reflected here. **`acting_member` in `create_post`, decided by Isaac on 2026-10-21 (Tolu to confirm, section 1):** it is a shared-phone guard only (EC-61), never a way to post as someone else. The app sends the member it believes is posting, for example from an offline queue. The server rejects the call unless it equals the signed-in member from the token, and the author is always taken from the token, never from this field. On a mismatch the app keeps the post queued and shows "1 unsent post from another account". Team accounts post as themselves and get the "NOW team" badge (FR-PROF-11); no account can post for another. SEC-16 tests the mismatch. Public place summaries use public posts only; a friends' view may include friends-only posts the viewer can see. "Been here" taps and saves do not affect public summaries or ranking. `place_stats` remains inaccessible to API roles and functions return only view-appropriate values. **Change control:** Isaac, Tolu or Junior on their instruction ([CONTRIBUTING](../../CONTRIBUTING.md) §2); a change to a contract needs **both** founders (section 1).

A contract is the fixed shape of something one founder builds and the other uses: a database function, a shared table read, a server endpoint or an app component. Agreeing them first lets both founders build at the same time: each writes against the contract, with stubs or mock data, and nobody waits for the other's code, only for the agreed shape. The design behind every function is in [system architecture](../engineering/system-architecture.md) §4.3; the tasks that build them are in the [workstreams](plan.md#2-workstreams-and-who-owns-what). Sections: 1 rules, 2 database helpers between owners, 3 who owns which table, 4 functions the app and web call, 5 shared app components, 6 server endpoints.

## 1. Rules
1. **The provider owns the contract** and builds it; the user builds against it and never reaches past it (no reading the other's tables directly).
2. **Signatures here are the target,** written in plain terms. The exact SQL types are set in the provider's first migration and copied back here.
3. **Stubs first.** Where one founder's M1 code calls the other's helper, the provider ships a stub with the final signature first (DB-17, DB-18), and replaces it later without changing the signature.
4. **Every member-facing function** checks the session, the member's status and the community rules; answers "not found" for anything a block, an inactive member or a missing row hides; returns dates, never times; uses encrypted cursors; caps pages at 100 rows (system architecture §4.3).
5. **Changes:** a change to a signature or a behaviour another task relies on needs both founders' approval in the pull request. A breaking change gets a new name (`get_place_v2`), and the old one stays until no supported app version uses it.
6. **Freeze per milestone** (CON-02): from the start of each milestone, its contracts change only to fix a bug.

## 2. Database helpers between owners
These live in the `private` schema and are never exposed to the app.

| Helper | Provider (task) | Used by | Signature and behaviour | Stub at M1 |
|---|---|---|---|---|
| `private.require_edge()`, `private.require_edge_or_member()` | Isaac (DB-19) | Every guest function (Tolu's place reads, search, weekend strip; Isaac's pins) | `require_edge() → void` raises "not found" unless the request carries a current key in the `x-now-edge-key` header, has the guest (`anon`) role and no member token. A guest-only function starts with `PERFORM private.require_edge();`; a function open to members too starts with `v_member := private.require_edge_or_member();` (a guest through the edge gets null; a member must have a live session, and gets `require_member`'s checks once DB-10 adds them). The DB-03 test fails the build if a function guests can execute doesn't call one of them, unless it is on its named exemption list (today only `get_app_config`). No function logs `request.headers` or passes it to `log_event` or error details. Keys are Vault secrets named `edge_key:<YYYYMMDDHHMM>` (64 to 256 characters); every listed key is accepted, so a rotation runs with two. The first key is made by the migration; a founder copies it into the `edge` function's Parameter Store entry at BE-23. **Built (DB-19).** | No, real at M1 |
| `private.is_friend(a, b)`, `is_blocked(a, b)`, `is_muted(viewer, author)`, `followers_of(author)` | Isaac (DB-21) | Tolu's place reads (friends first), feeds, search, the publish step's inbox rows | Booleans, and a set of member IDs; never exposed | No, real at M1 |
| `private.log_revocation(kind, ids, new_value)` | Isaac (DB-06) | Every task that takes access away, both founders | `(p_kind text, p_ids uuid[], p_new_value text default null) → void`; appends to `app.revocation_log` in the caller's transaction; no content. Kinds and `ids` (the count is checked): `post_deleted`, `post_removed`, `post_hidden` [post]; `photo_removed` [photo]; `comment_deleted`, `comment_hidden` [comment]; `account_deleted`, `account_purged`, `account_banned`, `all_sessions_revoked`, `phone_changed`, `recovery_email_changed`, `staff_role_removed`, `went_private` [member]; `session_revoked` [member, session]; `push_token_removed` [member, token row]; `place_rejected` [place]; `invite_revoked` [invite]; `list_deleted` [list]; `blocked` [blocker, blocked]; `unfollowed` [follower, followed]; `follower_removed` [member, removed follower]; `list_member_removed` [list, member]; `audience_narrowed` [post] with `new_value` `friends`, `picked` or `only_me`, or [post, new list] with `list`; **and every narrowing that takes named people out of a list or picks audience also logs `audience_members_removed` [post, member, ...]** (up to 999 members a row), so a replay removes exactly them. Only NOW's own functions call it (they run as the owner); Supabase Auth's own writes don't, since a restore revokes every session anyway and phone and email changes go through NOW's api functions. `sign_in_unlinked` [member, identity] is added when Google or Apple sign-in returns (EC-108). A new kind is added to the table's check in the migration that first logs it. Replay runs in `ORDER BY at, id`. Append-only. The export (BE-15) reads `private.revocations_to_export()` (finished transactions only, so nothing commits behind it) and confirms with `private.mark_revocations_exported(xact)`; `private.purge_revocation_log()` removes rows after 40 days (the 35-day dumps, AD-20) and only once exported. **Built (DB-06).** | No, real at M1 |
| `private.can_view(viewer, post)` | Isaac (DB-21) | Every read of a post: Tolu's place reads, feeds, search; Isaac's pins and photo signer | `(viewer uuid or null for a guest, post uuid) → boolean`, exactly system architecture §7.1 | No, real at M1 |
| Public projection | Isaac (DB-21) | Tolu's Near-you feed, weekend strip, guest search; Isaac's pins and share pages | Public posts by public, active accounts at live or closed places | No |
| `private.take_audience_snapshot(post)` | Isaac (DB-26) | Tolu's `private.publish_post` (DB-34) | `(post uuid) → void`; writes `post_audience` for lists and picks, trimmed to current friends, locking follow rows first | Yes (DB-18): does nothing, since Public, Friends and Only me need no snapshot |
| `private.signal_weight(member, place)` | Isaac (DB-63) | Tolu's `refresh_place_stats` (DB-37) and rankings (DB-45) | `(member uuid, place uuid) → numeric` between 0 and 1: 0 for held signals, 0.5 for young accounts, 1 otherwise | Yes (DB-18): returns 1 |
| `private.check_risky_text(text)` | Isaac (DB-62) | Tolu's post and comment triggers (DB-32, DB-35, DB-39) | `(text) → boolean`, true when the text must be held | Yes (DB-18): returns false |
| `private.verify_receipt(receipt, member)` | Isaac (DB-51) | Tolu's `create_post` (DB-32) | `(receipt text, member uuid) → photo uuid or error`; a receipt is valid once, for its owner; the photo's location result (matches, far away or unknown) travels beside it | No, real at M1 |
| `private.sign_photo_url(viewer, photo, size)` | Isaac (DB-50) | Tolu's place, post and feed reads | `(viewer uuid, photo uuid, 's' or 'l') → text or null`; null when the viewer may not see the post holding the photo | No, real at M1 |
| `private.notify(member, type, ref)` | Tolu (DB-44) | Isaac's follow functions (DB-22), audience changes (DB-27), place decisions (DB-68) | `(member uuid, type text, ref uuid) → void`; respects switches and quiet hours; push text generic. **Never used for safety alerts.** | Yes (DB-17): does nothing |
| `private.alert_founders(kind, ref)` | Tolu (DB-44) | Isaac's reports in safety categories (DB-60), stalled jobs | Pushes **and** emails both founders at once, ignoring quiet hours and switches | No |
| `private.log_event(name, props)` | Tolu (DB-46) | Every feature's server facts | `(name text, props jsonb) → void`; no free text, no exact location | Yes (DB-17): does nothing |
| `private.seed_inbox(follower, author)` | Tolu (DB-41) | Isaac's `follow` (DB-22) | `(follower uuid, author uuid) → void`; puts the author's newest 20 visible posts in the inbox | Yes (DB-17): does nothing |
| `private.drop_from_inbox(member, author)` | Tolu (DB-41) | Isaac's unfollow, remove follower and block (DB-22, DB-23) | `(member uuid, author uuid) → void` | Yes (DB-17): does nothing |
| `private.publish_post(post)` | Tolu (DB-34) | Isaac's "clear a hold" staff function (DB-61) | `(post uuid) → void`; the one way a post goes live; refuses a once-live post | No, real at M1 |
| `private.merge_places(from, into)` | Tolu (DB-48) | Isaac's staff merge (DB-61) | `(from uuid, into uuid) → void` | No |
| `place_stats` read for pins | Tolu (DB-37) | Isaac's `get_pins_tile` (DB-55) | Isaac reads `public_pin`, `category`, verdict and price fields derived from public posts only and **already past their thresholds**; `place_stats` itself is never readable by API roles. Friend-specific place reads may include friends-only posts the viewer can see. Saves and "Been here" taps do not affect public results. | No |
| `private.check_rate(key, action)` | Isaac (DB-04) | Every write that has a limit, and `send-sms` (per number, per country) | `(p_key text, p_action text) → void or "too many" error`; the key is a member ID or a keyed hash (64 hex characters), never a raw number; each action needs a row in `app.rate_limits` (max count, window in seconds), added by the task that adds the action; an action without one fails closed. **The count is part of the caller's transaction:** any error the caller raises afterwards undoes it. So a function whose failed attempts must count (guesses such as invite codes, lookups, code sending, AI search) must not raise after `check_rate`; it returns a uniform failure result so the count commits. `send-sms` (service role, no rights in `private`) calls it through a wrapper that takes an HMAC with the FND-11 key and a fixed action, never a raw number or a plain hash. `private.purge_rate_buckets() → integer` is for the daily clean-up (DB-15). **Built (DB-04).** | No |
| Standard errors | Isaac (DB-04) | Every `api` and `admin_api` function | `private.signed_out()` (HTTP 401), `private.not_found()` (404), `private.too_many()` (429), `private.bad_request()` (400): PostgREST turns SQLSTATE `PTxyz` into status `xyz`. Use these, never your own wording, so a block, an inactive member and a missing row give the same answer. **Built.** | No |
| `private.lagos_date(at)` | Isaac (DB-04) | Publishing, totals, anything that shows a date | `(p_at timestamptz default now()) → date`, Lagos time (UTC+1). **Built.** | No |
| `private.encode_cursor(kind, position)`, `private.decode_cursor(kind, cursor)` | Isaac (DB-04) | Every paged list (feeds, place posts, followers) | `(p_kind text, p_position jsonb) → text` and `(p_kind text, p_cursor text) → jsonb`; null cursor means the first page. A cursor is bound to its viewer (the signed-in member, or none for a guest) and to its `kind`, so `kind` names the list **and what it lists** (`'place_posts:' || place_id`). A changed cursor, one for another kind or viewer, or one made with a deleted key gives "bad request"; callers still check the type of every field in the returned position. Format: key ID, OpenPGP ciphertext, HMAC checked before decrypting. Keys are Vault secrets named `cursor_key:<YYYYMMDDHHMM>` of at least 64 characters (AD-28). **Built.** | No |
| `private.erase_member_social(member)`, `private.delete_member_photos(member)`, `private.delete_post_photos(post)` | Isaac (DB-65) | Tolu's account and post purges (DB-14, DB-35) | Delete the rows, log each to `revocation_log`, queue the file deletions | No |
| `private.queue_review(kind, ref, note)` | Isaac (DB-60) | Tolu's import when a match isn't clear (DB-47), place corrections | Adds an item to the moderation queue | No |
| `private.set_post_state(post, action)`, `approve_held_edit(target, text_hash)`, `hide_comments_between(a, b)`, `set_member_status(member, status)`, `mark_cohort(member, cohort, is_team)`, `apply_sanction(member, kind, until)`, `set_rating_status(rating, status)`, `set_app_config(key, value)`, `add_place_name(place, name)`, `health_facts()` | Tolu (DB-57, DB-53) | Isaac's staff functions (DB-61, DB-64, DB-68), blocks (DB-23), rating integrity (DB-63), `health` (BE-11) | The only way Isaac's code changes Tolu's tables; "keep" in `set_post_state` is the publish trigger's one exception | No |
| `private.require_member()`, `private.require_staff()` | Isaac (DB-04, DB-07) | Every `api` and `admin_api` function | Raise the standard error, or return the member. **Session half built (DB-04):** `private.require_session() → uuid` refuses with "signed out" unless the token's `session_id` is a live session of the caller in `auth.sessions` (AD-21). The member half is added when `members` exists (DB-10): status `active`, and **the accepted rules version equal to the current version in `app_config` (`rules_version`)** (Tolu, 2026-10-21): exact equality, and a member with no `member_private` row is refused. The accepted version lives in `member_private.rules_version`, as the architecture (§4.2) has it (Tolu, 2026-10-21, on Junior's recommendation, replacing his earlier `members`). *Proposed by Junior, for Tolu to confirm in DB-10:* below the current version, `require_member` refuses with a distinct "rules" error (PT403) so the app shows the rules screen, and `api.accept_rules` (DB-11) is the one function a member below the current version may call. | No |

## 3. Who owns which table
Each table has one owner, who writes its migration and its rules. The other founder reads or changes it only through a helper in section 2.

| Owner | Tables |
|---|---|
| Isaac | `follows`, `follow_requests`, `block_pairs`, `mutes`, `audience_lists`, `audience_list_members`, `post_audience`, `post_audience_pending`, `photos`, `upload_tickets`, `rate_buckets`, `revocation_log`, `staff`, `audit_log`, `reports`, `moderation_items`, `moderation_actions`, `legal_requests`, `abuse_signals` |
| Tolu | `members` (except `is_private`, which only Isaac's `set_private` writes), `member_private` (strikes, pauses and restrictions written only through `apply_sanction`), `invites`, `age_refusals`, `beta_testers`, `places`, `areas`, `place_names`, `search_terms`, `posts`, `post_photos`, `ratings`, `place_stats`, `likes`, `comments`, `saves`, `been_here`, `feed_items`, `ranking_comparisons`, `notifications`, `notification_prefs`, `push_tokens`, `app_config`, `ai_query_cache`, the `analytics` schema |

## 4. Functions the app and the web call
"Guest" means through the `edge` function only (AD-27); every guest function calls `private.require_edge()`. "M" is the milestone it is first needed.

| Group | Function | Caller | Inputs → returns | Owner (task) | M |
|---|---|---|---|---|---|
| Config | `get_app_config()` | Guest, member | → switches, limits, minimum app version | Tolu (DB-05) | M1 |
| Profile | `create_profile(username, display_name, dob, invite_code, rules_version, account_type, interests)`, `accept_rules(rules_version)` | Member without profile; `accept_rules`: member whose rules are out of date | → `{status}`: `created` (with `member_id`), `exists`, `under_18`, `rules_changed`, `invite_invalid`, `username_invalid`, `username_not_allowed`, `username_taken`, `display_name_invalid`; these are answers, not errors, so every attempt counts against the 10-an-hour limit; malformed input is "bad request". Under 18 refused and remembered 30 days. **Built (DB-11).** | Tolu (DB-11) | M1 |
| Profile | `create_invite()` | Member | → invite link and code | Tolu (DB-16) | M2 |
| Profile | `update_profile(...)`, `get_settings()` | Member | → own profile, settings | Tolu (DB-12) | M2 |
| Profile | `get_profile(username)`, `get_profile_places(username)` | Guest, member | → public fields, counts, places been; "not found" when hidden | Isaac (DB-24) | M2 |
| Profile | `set_private(on)` | Member | → account type | Isaac (DB-24) | M2 |
| Account | `register_device(install_id)`, `change_phone(...)`, `add_recovery_email(email)`, `log_out_all_devices()` | Member | Same answer whatever the email's owner | Tolu (DB-13) | M2 |
| Account | `request_account_deletion()`, `restore_account()` | Member | → status | Tolu (DB-14) | M2 |
| Social | `follow(username)`, `unfollow(username)`, `respond_request(username, accept)`, `remove_follower(username)` | Member | → relationship state; "not found" for blocked or inactive | Isaac (DB-22) | M1 |
| Social | `block(username)`, `unblock(username)`, `mute(username)`, `unmute(username)` | Member | → state | Isaac (DB-23) | M2 |
| Social | `get_followers(username, cursor)`, `get_following(username, cursor)` | Member | → usernames; a private account's lists only for itself and approved followers | Isaac (DB-24) | M2 |
| Social | `get_suggestions()` | Member | → usernames from public posts only | Isaac (DB-29) | M2 |
| Lists | `create_list`, `rename_list`, `set_list_members`, `delete_list`, `get_lists` | Member (owner) | → lists, friends only | Isaac (DB-25) | M2 |
| Map | `get_pins_tile(z, x, y, category)` | Guest (cached) | → GeoJSON: place, category, totals past threshold, nothing attributable | Isaac (DB-55) | M1 |
| Map | `get_follow_pins(bbox, category)` | Member | → pins from people the member follows, blocks and mutes applied; **held in memory only on the phone** (EC-100) | Isaac (DB-55) | M1 |
| Map | `get_weekend_strip(lat, lng)` | Guest, member | → top places, public projection | Tolu (DB-45) | M2 |
| Places | `get_place(public_id)`, `get_place_preview(place)`, `get_place_posts(place, order, cursor)` | Guest, member | → per-viewer content; signed photo links | Tolu (DB-38) | M1 |
| Places | `add_place(name, category, lat, lng)`, `find_same_place(name, lat, lng)` | Member | → pending place; matches only from places the member may see | Tolu (DB-36) | M2 |
| Photos | `request_photo_uploads(count)` | Member | → photo IDs and 10-minute tickets | Isaac (DB-51) | M1 |
| Posts | `create_post(acting_member, place, photos[{receipt, location_result}], verdict, price, tags, text, audience, list, picks, timer, post_now, visited_month)` | Member | → post ID, status `scheduled` or `held` | Tolu (DB-32) | M1 |
| Posts | `move_post(post, new_place)` (FR-POST-21, accepted by Isaac 2026-10-17) | Member (author) | → post at the new place; within 7 days | Tolu (DB-54) | M2 |
| Posts | `get_post(id)`, `update_post(...)`, `delete_post(id)` | Member | → post; held edit keeps old text | Tolu (DB-35) | M2 |
| Posts | `change_audience(post, audience, list, picks, post_now)` | Member (author) | → current and waiting audience | Isaac (DB-27) | M2 |
| Feed | `get_following_feed(cursor)`, `get_near_feed(lat, lng, cursor)` | Member (Near you also guest) | → posts, date only | Tolu (DB-41) | M1 |
| Reactions | `like`, `unlike`, `comment`, `update_comment`, `delete_comment`, `set_comments_off` | Member | → state | Tolu (DB-39) | M2 |
| Saves | `save_place`, `unsave_place`, `mark_been_here`, `answer_did_you_go`, `get_saved` | Member | → owner-only state | Tolu (DB-40) | M2 |
| Search | `search(text, lat, lng)` | Guest, member | → places, areas, usernames | Tolu (DB-42) | M2 |
| Search | `search_with_filters(filters)` | The `ai-search` function as the member | → places | Tolu (DB-42) | M2 |
| Notifications | `get_notifications(cursor)`, `set_notification_prefs(...)`, `register_push_token(token)` | Member | → inbox, prefs | Tolu (DB-44) | M2 |
| Reports | `report(target_type, target_id, reason, note)` | Member | → received; 20 a day | Isaac (DB-60) | M2 |
| Analytics | `log_ui_events(batch)` | Member, guest | → accepted count; capped | Tolu (DB-46) | M2 |
| Analytics | `log_share_page_open()` | The `edge` function | → nothing; no identity | Tolu (DB-46) | M2 |
| Staff | Every `admin_api` function (queues, actions, place approval, legal log, identity lookup, burst mode, team marking) | Staff login with multi-factor | → items, results; every call in `audit_log` | Isaac (DB-61, DB-63, DB-64) | M2 |

## 5. App components shared between owners

| Component or module | Provider (task) | Used by | Props or calls |
|---|---|---|---|
| `requireAccount(action)` and `useSession()` | Tolu (APP-03, APP-10) | Every screen with a member-only action | Runs sign-in when needed, then the action; the session, the member ID, sign-out |
| API client and query keys | Tolu (APP-04) | Every screen | Typed calls to the functions in section 4; per-member cache keys; the wipe |
| Design kit | Tolu (APP-02) | Every screen | Tokens and components from DES-01 |
| `uploadPhotos(files, { checkLocation })` and `<Photo id size />` | Isaac (APP-27) | Posting (APP-33, APP-34), edit profile (APP-14), every photo on screen | `files → [{ receipt, locationResult }]` with progress and retries; `checkLocation` (Tolu's, APP-34) runs on each original before anything is stripped, and only its three-way result is kept; the photo component renews signed links itself |
| `<AudiencePicker value onChange allowLists />` | Isaac (APP-23, APP-29) | Posting (APP-33), settings default audience (APP-13) | `{ audience, listId?, picks? }` |
| `<NowMap mode filters onPinPress />` | Isaac (MAP-06) | Map home (MAP-08), profile map tab (MAP-12) | Draws the base map and pins; reports a tapped place |
| `<PlacePreviewCard pin />` | Tolu (APP-30) | Map home (MAP-08, MAP-13) | Takes the tapped pin's data (place ID, name, category, totals) and shows it at once, then fetches the preview |
| `<WeekendStrip location />` | Tolu (APP-37) | Map home (MAP-08) | The rounded location or the chosen area |
| `<ReportButton target />` | Isaac (APP-50, APP-52) | Post, comment, photo, profile and place screens | `{ type, id }`; places get "Something's wrong with this place", posts get "Wrong place" (FR-PLC-13 and FR-MOD-10, accepted by Isaac 2026-10-17) |
| `<FollowButton username />` | Isaac (APP-21) | Profile, suggestions, place page | Shows and changes the relationship |

## 6. Server endpoints

| Endpoint | Provider (task) | Caller | Contract |
|---|---|---|---|
| `send-sms` hook | Tolu (BE-02) | Supabase Auth only | Signed webhook in; the same answer for every number; sends in the background |
| `send-email` hook | Tolu (BE-05) | Supabase Auth only | Recovery verification only |
| `ai-search` | Tolu (BE-08) | Member | `question → { filters, places, unsupported }`; keyword results are the app's fallback |
| `share-in` | Tolu (BE-10) | Member | `link → { cleaned_link, suggestions }`; TikTok oEmbed only |
| `account` | Tolu (BE-06) | Member | Export once a day; new-device notices |
| `jobs`, `health` | Tolu (BE-07), Isaac (BE-11) | Scheduler, uptime monitor | Secret header; `health` returns an error when anything has stalled |
| `img` upload route | Isaac (BE-20) | The app's photo module | `PUT /u/{photo_id}` with ticket and SHA-256 → signed receipt |
| Photo export links and deletion | Isaac (BE-26) | `account` (BE-06), `jobs` (BE-07), erase helpers (DB-65) | Own-photo links valid 7 days under the export key; a delete call for photo files |
| `backup-feed` | Isaac (BE-15) | The scheduled export Lambda only | Ed25519-signed requests; returns new `revocation_log` rows (kinds, IDs, times; no content) |
| Photo links | Isaac (BE-21) | Every photo on screen | `https://img.<domain>/v1/{photo_id}/{s|l}?e=…&k=…&s=…`, valid 30–60 minutes |
| `edge` guest reads | Isaac (BE-23) | Guests, pins, share pages | Only allowlisted guest functions; cached GETs; rate-limited |
| Tiles | Isaac (MAP-03) | The map | `/{version}/{z}/{x}/{y}.mvt`, zoom 0–15 |
| Public pages | Isaac (BE-24, BE-25) | Anyone | `/p/{public_id}`, `/i/{code}`, `account.<domain>/delete`, legal pages |
