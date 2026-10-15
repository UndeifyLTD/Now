# NOW incident runbook

**Owner:** Isaac. **Status:** Draft v1 by Junior, 2026-10-14. Legal deadlines and contacts are to be **confirmed by the lawyer** (legal items 21, 32, 33). **Change control:** Isaac, Tolu or Junior only, via an approved pull request ([document register](../document-register.md)).

What to do, in order, when something goes wrong. **Contain first, then investigate, fix, tell the people who must be told, and record the lesson.**

## 1. What counts as an incident

| Severity | Examples |
|---|---|
| **SEV-1** | Members' private data exposed (friends-only posts, identities, photos with location); an account-takeover wave; a member's physical safety at risk because of NOW; illegal images; a leaked key with access to member data |
| **SEV-2** | App or API down for more than an hour; a cost spike (for example SMS pumping or AI abuse); a leaked key with no access to member data; a legal demand letter |
| **SEV-3** | A feature broken for some members; a moderation backlog past its targets |

## 2. Roles
- **Incident lead: Isaac.** Decides, communicates, keeps the timeline.
- **Technical lead: Tolu.** Contains and fixes.
- **Junior:** keeps the log, drafts notices and messages, and checks the steps against this runbook.
- If one founder is unreachable, the other takes both roles.

## 3. First 30 minutes (SEV-1 and SEV-2)
1. **Start the log:** time noticed, who noticed, what was seen. Every action gets a time.
2. **Contain:**
   - turn off the affected feature (NFR-MAINT-01)
   - revoke or rotate exposed keys
   - sign out affected accounts
   - take down exposed content
   - put the app into maintenance mode if needed
3. **Preserve evidence:** logs, affected records, screenshots of what the app showed. Don't delete anything you may need to explain later.
4. **Decide the severity** and who must be told (section 4).

## 4. Who must be told

| Who | When | How |
|---|---|---|
| **NDPC (Nigeria Data Protection Commission)** | Personal data breach likely to put members at risk: **within 72 hours** of becoming aware (NDPA; lawyer to confirm) | NDPC's breach reporting channel (to be recorded here) |
| **Affected members** | When the breach is likely to put them at high risk: without undue delay, in plain language: what happened, what data, what we did, what they should do | In-app message and email |
| **ngCERT** | Cyber incidents under the Cybercrimes Act (the team and deadline to be confirmed by the lawyer, legal item 7) | To be recorded here |
| **Police** | Someone's physical safety is at risk | Local police; the member's safety comes first |
| **The lawyer** | Every SEV-1, every legal demand, every police or government request | Phone, then email |
| **Apple and Google** | If store rules require it, or if the app must be pulled | Developer consoles |

**Contacts to fill in before the beta:** lawyer, NDPC breach channel, ngCERT, hosting provider's security contact.

## 5. Scenarios

**A key or password leaked (repo, chat, screenshot)**
1. Rotate the key first.
2. Check the provider's logs for misuse since the leak.
3. Remove it from the repo history only after rotating.
4. If member data could have been reached, treat it as SEV-1.

**A bug showed private posts to the wrong people**
1. Turn off the affected surface.
2. Find exactly who could see what, and when.
3. Fix the bug and add an access-control test that would have caught it.
4. Tell the NDPC and the affected members if the exposure was real (section 4).

**An account-takeover wave**
1. Force sign-out of the affected accounts and lock their recovery.
2. Tighten rate limits.
3. Contact the members through a channel the attacker doesn't control.
4. Review how the accounts were taken (SIM swap, phishing, reused passwords).

**A member reports being stalked or found through NOW**
1. Believe them and act at once.
2. Help them make the account private, remove posts and block.
3. Check what was visible and whether a bug or a feature caused it.
4. Preserve evidence for the police if they want to report.

**Illegal images**
Follow section 6 of the [moderation playbook](moderation-playbook.md).

**A cost spike (SMS pumping, AI abuse)**
1. SMS or AI search: the cap pauses it; pause it by hand if needed. AWS or Supabase (for example a scraper): tighten the `edge` brake and the firewall, because these are never stopped automatically (0010).
2. Block the source.
3. Check the provider's fraud tools.
4. Review the rate limits.

**A venue's legal demand or police contact over a review**
1. Don't remove honest opinions and don't give identities.
2. Log it and call the lawyer (decision 0004, [moderation playbook](moderation-playbook.md) section 7).

**Outage**
1. Post a short status message where testers will see it.
2. Map tiles down: the list view keeps working (NFR-REL-06); check S3 and CloudFront.
3. `edge` function down or its secret doesn't match: map pins, guest browsing and share pages fail, signed-in use carries on; check AWS status, rotate the secret with both old and new accepted (system architecture section 9).
4. Restore from backup only if data is lost, in this order: restore; **revoke every session and refresh token**; replay every `revocation_log` event since the backup time; run `consistency_check`; only then let members back in (system architecture section 9).
5. Record the cause.

**Direct database access (break-glass, EC-59)**
1. Switch the break-glass role on for this incident only, and write why in the incident log.
2. Every read of personal tables and every write is logged by `pgaudit`.
3. Switch it off when the incident ends, and note the time.

## 6. After the incident (within 7 days)
- A short review, without blame: what happened, why, how it was found, what fixed it, and what stops it happening again.
- Add or update risks in the [risk register](../requirements/risk-register.md), and requirements and tests in the [SRS](../requirements/srs.md).
- Record the lesson in the vault (NOW notes).
