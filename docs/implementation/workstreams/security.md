# Security, review and threat hunting (SEC)

**Owner:** Isaac. Reviewer: Tolu. **Status:** Draft v1 by Junior for Isaac, 2026-10-15. **Change control:** Isaac, Tolu or Junior on their instruction ([CONTRIBUTING](../../../CONTRIBUTING.md) §2).

Isaac's own track, alongside the features he builds. It has four parts: **review** (nothing sensitive merges without a security look), **proof** (the test suites that show privacy holds), **detection** (seeing abuse while it happens) and **attack** (trying to break NOW before testers arrive). Its source is the [threat model](../../security/threat-model.md), the [test strategy](../../engineering/test-strategy.md) and [system architecture](../../engineering/system-architecture.md) §6 and §7.

**Waits on:** FND-01 and FND-07 (the review and CI machinery), then each feature as it lands.
**Waited on by:** every task with the "Code + Security" gate, and the beta itself (SEC-33 is a gate on M3).

## 1. How security review works
Every pull request names its task ID. The task's **Gate** column decides the review:
- **Code:** the other founder reviews.
- **Code + Security:** the other founder reviews, **and** the `now-security-reviewer` agent runs on the diff, **and** Isaac does a security review against the checklist in CONTRIBUTING §6. When Isaac is the author, Tolu reviews and the agent runs; Isaac never approves his own code.
- **Docs:** the `docs-consistency-reviewer` agent runs before the change is locked.

A security review asks, at least:
1. Is every read and write checked in the database against the viewer (NFR-SEC-01)? Is there a "can't see" test **and** its "can see" twin?
2. Could this reveal a time, a sequence, a hidden post, a list member or whether a number uses NOW?
3. Does it take a file, link or text from a member? Then it is validated, size-capped and treated as data.
4. Does it touch personal data? Then the [data map](../../engineering/data-model.md) changes in the same pull request (NFR-PRIV-01).
5. Does it log anything? No post content, personal details or tokens.
6. Does it add a dependency or an outside call? Pinned, maintained, licence checked, allowlisted host.
7. Does the threat model need a new or changed threat?

## 2. Tasks

### Review and supply chain

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| SEC-01 | **Review machinery:** a pull request template with the task ID and the security checklist; CODEOWNERS paths for each feature folder; how and when to run `now-security-reviewer`; a label for "Code + Security" pull requests. | Isaac | Tolu | FND-01 | NFR-SEC-10 | M0 | S | Docs | ⬜ |
| SEC-02 | **Data-map and privacy check in every review:** the checklist item, and a CI warning when a migration adds a column to a personal table without a data-map change. | Isaac | Tolu | SEC-01, FND-07 | NFR-PRIV-01 | M1 | S | Code | ⬜ |
| SEC-03 | **Supply chain:** Dependabot on, `npm audit` blocking critical findings, lockfiles committed, licence check on new dependencies. | Isaac | Tolu | FND-07 | NFR-SEC-08 | M0 | S | Code | ⬜ |

### Proof: the test suites

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| SEC-10 | **Access-control suite** (test strategy §3): every viewer, every kind of content, every surface, as real members through the API and directly against tables; following-and-friends §9 and decision 0002 §6; every check with its "can see" twin; ported from the prototype's scenario tests and grown with every feature; required on `main`. Starts with M1's surfaces. | Isaac | Tolu | DB-02, DB-21 | NFR-SEC-01, NFR-SEC-02 | M1 | L | Code + Security | ⬜ |
| SEC-11 | **Property test** of `can_view` against an independent model written from following-and-friends §3, F-07 and F-15 (never copied from the SQL); runs in CI on every change to a permission rule, small in each pull request and full-size nightly. | Isaac | Tolu | SEC-10 | NFR-SEC-01 | M1 | M | Code + Security | ⬜ |
| SEC-12 | **Signing and key tests:** upload tickets, photo links, receipts, cursors; tampered, expired, re-targeted, unknown-key and retired-key cases refused; rotation keeps open cursors working. | Isaac | Tolu | DB-50, BE-21 | NFR-SEC-16 | M1 | S | Code + Security | ⬜ |
| SEC-13 | **Race tests on real Postgres** with two connections: unfollow against publish, list edits and audience changes (F-05's locks), two posts at one place at once. | Isaac | Tolu | DB-22, DB-26, DB-34 | FR-AUD-04, FR-POST-11 | M2 | M | Code + Security | ⬜ |
| SEC-14 | **Guest and enumeration tests:** guests get public data only, through the `edge` function; a direct anonymous call to a guest function without the edge secret is refused (DB-19); the edge cache never serves one member's answer to another (EC-84); every action that needs an account is refused; sign-in, recovery email and follow give the same answer whether or not a number or member exists. | Isaac | Tolu | BE-23, BE-28, DB-13, DB-19 | NFR-SEC-12, NFR-SEC-22 | M2 | M | Code + Security | ⬜ |
| SEC-15 | **Time and threshold leak tests:** no time, sequence number or time-ordered ID in any response; totals move only at the hourly refresh and ignore anything under an hour old; nothing below its threshold of 3 and nothing computed from hidden posts reaches any response. | Isaac | Tolu | DB-37, DB-41, DB-55 | NFR-PRIV-10, NFR-PRIV-11, NFR-PRIV-12 | M2 | M | Code + Security | ⬜ |
| SEC-16 | **Shared-phone tests** (EC-61): sign-out, "log out of all devices", a ban and an expired session each wipe the member's cache before anything shows; the guest cache holds public data only; another member's queued post can't be sent as them. | Isaac | Tolu | APP-04, APP-05 | NFR-SEC-13 | M2 | M | Code + Security | ⬜ |
| SEC-17 | **Upload abuse and photo-metadata tests:** real phone photos with GPS and time come out clean (NFR-PRIV-08); wrong types, oversized files, decompression bombs and animated images refused. | Isaac | Tolu | BE-20, APP-27 | NFR-PRIV-08, NFR-SEC-11 | M2 | S | Code + Security | ⬜ |
| SEC-18 | **AI red-team questions** for the test set (BE-09): instructions hidden in questions, invisible characters, attempts to get friends-only posts, off-menu output; all must end as menu-only filters or nothing. | Isaac | Tolu | BE-08 | NFR-SEC-15, NFR-AI-04 | M3 | S | Code + Security | ⬜ |
| SEC-19 | **AWS guardrail checks:** IAM Access Analyzer shows nothing shared outside the account; a direct S3 address for a photo is refused (threat T-30); the organisation's policies refuse turning off CloudTrail or Block Public Access. | Isaac | Tolu | FND-09, BE-21 | NFR-SEC-04 | M2 | S | Code + Security | ⬜ |
| SEC-24 | **Simulated SIM swap** (decision 0009 condition 5, threat T-11, open question E4): a tester's number moved to a new SIM; the new-device notice reaches the old device and the recovery email; a fresh code is needed before changing the number or deleting; recovery through the verified email; the logged support check otherwise. | Isaac | Tolu | DB-13, APP-12, DB-61 | FR-AUTH-09, FR-AUTH-18, FR-AUTH-19 | M3 | M | Code + Security | ⬜ |
| SEC-25 | **Rate-limit tests** (test strategy §4): sign-in codes, follows (threat T-17), posts, comments, reports, AI search (T-26), and guest scraping of pins and pages through the `edge` function (T-20). | Isaac | Tolu | DB-04, BE-23, BE-08, DB-60 | NFR-SEC-06, NFR-SEC-19, FR-SOC-10, NFR-AI-02 | M2 | M | Code + Security | ⬜ |

### Detection and threat hunting

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| SEC-20 | **Uptime and health alerts:** an uptime monitor on the `health` function; every alert reaches both founders by email and push. | Isaac | Tolu | BE-11 | NFR-REL-04, NFR-REL-09 | M2 | S | Code | ⬜ |
| SEC-22 | **Detection and alerting:** SMS spend and code-volume alerts per country (from BE-03); rating bursts and flags reviewed daily (DB-63); root sign-in and IAM-change alerts (FND-09); the daily `pgaudit` export read weekly (DB-08); Supabase Auth anomalies; WAF blocked and allowed counts; a one-page weekly security digest for both founders. | Isaac | Tolu | FND-09, BE-03, DB-63, DB-08 | NFR-SEC-09, NFR-SEC-14 | M3 | L | Code + Security | ⬜ |
| SEC-23 | **Threat model upkeep:** each feature's pull request adds or changes threats; the "How we test" column points at real tests; re-run before the security review. | Isaac | Tolu | SEC-01 | NFR-SEC-10 | M2 | M | Docs | ⬜ |

### Attack and sign-off

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| SEC-30 | **Red-team pass** on staging with M2 complete: see a friends-only or list post as the wrong person; find out whether a number uses NOW; run up SMS costs; get a sub-threshold count or a posting time; upload a file that escapes the checks; scrape pins and pages past the limits; reach the console without staff rights; read another member's data on a shared phone. Every finding gets a test before it is fixed. | Isaac | Tolu | SEC-10, SEC-14, SEC-15, SEC-16, APP-51 | NFR-SEC-10 | M3 | L | Code + Security | ⬜ |
| SEC-31 | **Incident drills:** rotate a key with two active; switch AI search, share-in and posting off without an update; ban a network of fake accounts; break-glass access on and off with the log checked; **restore staging from a backup and replay the exported revocation log** before letting members back in (incident runbook). | Isaac | Tolu | DB-08, DB-05, FND-11, BE-15 | NFR-MAINT-01, NFR-REL-08 | M3 | M | Docs | ⬜ |
| SEC-32 | **Vendor console review** (threat T-31): every console's users, multi-factor sign-in, recovery codes and API keys checked; repeated every quarter. | Isaac | Tolu | FND-12 | NFR-SEC-07 | M3 | S | Docs | ⬜ |
| SEC-33 | **Pre-beta security review and sign-off** (NFR-SEC-10, test strategy §8): threat model walk-through; every suite green; no open Critical or High findings; Supabase advisors and Access Analyzer clean; secret scan of the whole history; production configuration checked against this plan; no database function still tagged "contract stub:" (the stub register in `supabase/tests/db_18_contract_stubs.sql` is empty). Tolu signs it too. | Isaac | Tolu | SEC-30, SEC-31, SEC-32, SEC-19, SEC-17, SEC-24 | NFR-SEC-10, NFR-SEC-02 | M3 | M | Docs | ⬜ |
