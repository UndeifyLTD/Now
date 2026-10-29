# NOW moderation playbook

**Owner:** Isaac. **Status:** Draft v1 by Junior, 2026-10-14. Response times and the strike policy are **proposals** to confirm (open question O1), except the accepted requirement to review flagged FR-POST-13 and FR-POST-17 rating bursts within 24 hours. Legal points marked "lawyer" wait for the lawyer. **Change control:** Isaac, Tolu or Junior only, via an approved pull request ([document register](../document-register.md)).

How the team decides what stays, what goes, and how fast. Members agree to the community rules in the [tester pack](../validation/tester-pack.md) (later, in the app).

## 1. Principles
1. **Honest opinions stay.** "Mid for the price", "slow service, cold food" and "not worth ₦30k" are what NOW is for. A venue disliking a review is not a reason to remove it.
2. **Reports never remove anything automatically.** A person decides, so a venue can't mass-report honest reviews away (threat T-16).
3. **Safety first.** Anything that could lead to someone being found, hurt or exploited is handled before everything else.
4. **Same rules for everyone,** including friends of the founders and the NOW team's own posts.
5. **Write down every decision** in the moderation log.

## 2. Who and when (proposed, O1)
- During the beta both founders take shifts (rota to set). Check the queue at least **three times a day** (morning, afternoon, evening).
- A **safety alert** (threats, home addresses, child safety, illegal images) is acted on as soon as it is seen, day or night.

## 2a. Adding or removing a staff login (proposed)
Staff work from a **separate staff login**, never from their own NOW account. The database refuses a login that is both: a member login can't be made staff, and a staff login can't make a profile, post, follow or rate.

**Adding a moderator** (a founder does this):
1. Make a new login for them in Supabase Auth (the dashboard), separate from any account they use in the app and with no phone number. How a staff login signs in at the first step is still open ([open question E20](../open-questions.md)).
2. They sign in to the staff console and set up **one** authenticator app. An SMS code doesn't count as the second step, because a SIM swap would then give someone staff power.
3. Over a direct database connection, run `select private.add_staff('<login ID>', 'moderator', '<why, in a few words>');`. Use `'founder'` only for a founder. No app or API key can do this step. It is refused unless the login has exactly one verified authenticator app, and the role is tied to that app: if the app is removed or swapped (on a lost phone, or by someone with a stolen key), the role stops working until a founder makes a new staff login.

**Removing someone**, the same day they leave or a login may be stolen: run `select private.remove_staff('<login ID>', '<why>');`. This deletes the staff login itself, with every session and authenticator on it, so their role stops working on their next action. A login can't be made staff again: to change a role or bring someone back, make a new login.

Both steps go in the audit log. A removal also goes in the revocation log, so restoring a backup can't bring the role back. Staff are asked for their authenticator code again every 12 hours. **Reasons** are a few words with no phone numbers, emails or names (the database refuses 10 or more digits in a row, an @ and new lines); put the IDs of members and posts in the targets, not the reason. The audit log is kept 12 months, then deleted by a daily job.

## 3. Queues and target times (proposed)

| Queue | Target |
|---|---|
| Safety: threats, doxxing, home addresses, child safety, illegal images, stalking reports | Immediately when seen |
| "I'm in this photo and didn't agree" | Within 24 hours |
| Held posts and comments (risky words) | Within 24 hours |
| Other reports | Within 24 hours |
| Under-18 reports | Within 24 hours |
| New member-added places | Within 48 hours |
| Suspicious rating bursts | Within 24 hours in the private beta, because FR-POST-13 and FR-POST-17 ratings stay visible and in totals while flagged (T17, EC-78); within 48 hours once hold mode is on |

## 4. Decisions by type

| What | Decision |
|---|---|
| Honest negative opinion about a place | **Keep.** |
| A factual claim that is clearly false (wrong prices, "closed" when open) | Ask the poster to correct it; remove the false part if they don't within 48 hours |
| Accusation of a crime, intent or health risk ("scam", "they poison people", "dirty kitchen") without the poster's own evidence | Keep held; ask the poster to rewrite as their experience; remove if they don't (decision 0004) |
| Named staff criticised | Ask the poster to remove the name; remove the post if they don't |
| Harassment, hate, threats, insults aimed at a person | Remove; strike or ban (section 5) |
| Sexual content | Remove; strike |
| Someone's home address or private location | Remove immediately; ban for doxxing |
| A photo of someone who says they didn't agree | Remove the photo (FR-MOD-02) |
| Spam, promotion disguised as a review, paid review | Remove; ban |
| A member demanding freebies for a good rating | Remove the rating; ban (decision 0004 R8) |
| Impersonating the NOW team or another person | Ban |
| Member reported as under 18 | Ask for confirmation of age; remove the account on evidence (FR-MOD-07) |
| A member-added place that is a home, or not a real public place | Reject |
| A rating burst on one place: more than 5 ratings in 24 hours from accounts under 14 days old (FR-POST-13), or several coordinated signals from accounts of any age (FR-POST-17) | During the private beta, flag for review within 24 hours and leave ratings visible and in totals (T17, EC-78); before public launch, hold ratings out of totals until cleared (FR-POST-16). Check the accounts; restrict rating or ask for an extra check (FR-MOD-08); remove fakes and ban. First check the invite group (FR-TEAM-04): one recruited friend group or founding posters (0007). A burst shows as one `rating_burst` item per place, its note giving the count and the signals (`young_burst`, `joined_close`, `invite_group`, `shared_device`, `shared_network`); each flagged rating keeps its own signals. Release a held rating only once you're sure it is real. Only a founder switches flag or hold mode (`set_burst_mode`, with a reason; logged) |

## 5. Strikes (proposed)
- **First strike:** content removed and a warning that explains the rule.
- **Second strike:** content removed and posting paused for 7 days.
- **Third strike:** account banned.
- **Immediate ban, no strikes:** illegal content, threats of violence, doxxing, extortion for freebies, impersonating the NOW team, fake-account networks.

## 5a. Held edits and hide or keep
- **Approving a held edit:** the approval names the exact text the moderator read, so a later change to the edit can't ride on it.
- **Clearing a hold:** a held post goes live only through the normal publish step, never by flipping its state by hand.
- **The risky-word list** (DB-62) is the table `app.risky_terms`, one word or phrase a row in normal form (lower case, no accents, single spaces); its version is `risky_word_list_version` in the app settings and goes up with every change. Until the staff tools exist (DB-61), a founder changes it with a migration. Keep it short: every entry holds real posts for up to a day. Staff names go in only when the team is set, and never a common first name on its own. The check catches case, punctuation, accents, tone marks, full-width and look-alike letters, invisible characters and spaced-out letters; spelling tricks such as "sc4m" get through, and reports are the backstop.
- **Hide and keep:** a live post under review can be hidden; "keep" restores it exactly as it was, and a hidden post never re-publishes or notifies anyone again (system architecture, pass 3).
- **Safety hide:** a live post reported in a safety category by 2 accounts over 14 days old (on the post or its photos) is hidden until a person decides; the item shows a "safety_hide" action. Check it first: if it looks like two accounts ganging up on an honest post, "keep" it. A founder can switch the safety hide off (`safety_hide` in the app settings) if it is abused (DB-60).

## 6. Illegal images (including child sexual abuse material)
1. **Do not download, copy, forward or screenshot it.**
2. Remove it from view at once, and ban the account.
3. Keep it preserved where it is stored, for the authorities only, as the lawyer directs.
4. Report it to the authority the lawyer names, in the way the lawyer sets. **Lawyer.**
5. Log only the date, the account and what was done; never a description of the image.
6. The founder who handled it can step away and hand over; looking at such material is harmful.
7. **In the invite-only beta there is no automatic check;** reports are the only route (Isaac, 2026-10-15). Before sign-ups open beyond invites, a known-image hash check (PhotoDNA or Arachnid Shield) runs on every upload; a match is never shown or forwarded to anyone, including moderators (system architecture EC-49).

## 7. Requests from venues, the police or the government
- **Venues:** they can ask for a factual correction or report a fake review (decision 0004 R7). They never get a reviewer's identity and never get honest opinions removed.
- **Police or government:** log the request in full (incident and legal log). **Never give a member's identity or private content without a Nigerian court order or a request the lawyer has checked** (NFR-PRIV-04). Tell the member unless the law forbids it.
- **Takedown notices from an authorised agency** (NITDA's code): log them, check with the lawyer, and act within the deadline once confirmed (legal item 32). **Lawyer.**
- **If police arrive in person:** be polite, take names and the request in writing, give nothing on the spot, and call the lawyer (legal item 33).

## 8. Appeals
A member can appeal a removal or ban once, by email to the support address. The other founder, not the one who decided, reviews it within 7 days.

## 9. The moderation log
Each entry records: date, moderator, item, rule applied, action, and the reason in one line. No copies of harmful images, and no personal details beyond the account ID.

## 10. Looking after the moderators
Swap shifts after anything distressing. Nobody has to keep reviewing harmful material alone.
