# NOW data protection impact assessment (DPIA)

**Owner:** Isaac. **Status:** Draft v1 by Junior, 2026-10-15, **for the lawyer** (legal items 7, 20). Started when hosting and vendors were chosen (decision 0008, accepted 2026-10-15). Must be finished before public launch; this version covers the private beta. **Change control:** Isaac, Tolu or Junior only ([document register](../document-register.md)).

A DPIA is a written check, required by the NDPA (s.28) when processing is likely to put people's rights at high risk, that describes what we do with personal data, whether it is necessary, what could harm people, and what we do about it. We assume one is required, because NOW shows where people go and lets friends follow each other's visits (legal item 7 asks the lawyer to confirm). Sources: the [data map](../engineering/data-model.md), [threat model](../security/threat-model.md), [risk register](../requirements/risk-register.md) and [system architecture](../engineering/system-architecture.md).

## 1. What the processing is
- **The service:** a social map of places in Lagos. Members post photos, verdicts (Worth it, Mid, No) and an optional price per head about places they've been, choose who sees each post, follow each other, and save places. Guests can browse public content.
- **Who:** adults (18+) only. The private beta is about 60 invited testers for 4 weeks (beta plan).
- **What data:** see the data map, section 2. The sensitive parts are phone numbers, where and when members went (posts, "Been here", saves), photos that may show people, the social graph (follows, friends, lists, blocks) and abuse signals (IP address, device ID).
- **No special-category data is sought.** Photos and free text could reveal some (health, religion); members are told not to post it about others.
- **Where:** Supabase and AWS in London; vendors in the UK, EU and US (data map; privacy notice).
- **How long:** data map and privacy notice.

## 2. Is it necessary and proportionate?
| Question | Answer |
|---|---|
| Purpose | Help people find places through people they trust, with honest ratings |
| Could we do it with less? | Already cut: no live or background location; dates, never times; a post timer delays posts; photo location stripped on upload; the photo-location check sends one of three words, not coordinates; contacts only by choice and not kept; AI search sends only the question; abuse signals hashed and deleted at 90 days; phone numbers never shown |
| Lawful bases | Contract for the service; legitimate interests for abuse detection, safety, security and analytics (each needs a balancing test, lawyer); consent for contacts and the phone's location permission |
| Transparency | Participant notice and privacy notice in plain language, before sign-up |
| Rights | Access, correction, download (FR-SET-02) and deletion (FR-SET-03) in the app; others by email |
| Processors | Data processing agreements with every vendor before real tester data (legal item 24, 0008 condition 3) |
| Transfers | Basis set by the lawyer (legal item 12) before real tester data |

## 3. Risks to people, and what we do

Likelihood and severity: Low, Medium, High. "Left" is the risk after the measures.

| # | Risk to people | Before | Measures | Left |
|---|---|---|---|---|
| D1 | **Stalking or targeting from location clues:** a post, photo or pin reveals where someone lives or that they are somewhere now (Lagos kidnap and wealth fears; R-15, R-29) | High | No live or background location; three allowed uses only (NFR-PRIV-02); photo metadata stripped and tested (NFR-PRIV-08); date never time and a post timer (FR-POST-07, FR-POST-19); new places private until checked, homes rejected and erased within 30 days (FR-PLC-07, 0011); the same-place prompt never shows others' pending places (FR-PLC-11) | Medium |
| D2 | **A private post reaches the wrong person** through a bug in audiences, lists, blocks or a public surface (R-04) | High | Visibility enforced in the database (RLS, NFR-SEC-01); an automated access-control suite that must pass 100% before the beta (test strategy); security review of every change touching visibility | Medium |
| D3 | **A reviewer's identity is exposed** to an angry venue or the police (R-05) | High | Phone numbers never shown (FR-AUTH-15); founder lookups logged (NFR-SEC-17); identity only on a court order or a lawyer-checked request, and the member is told (0004) | Medium |
| D4 | **Account takeover** by SIM swap or code theft, exposing friends' posts and lists (R-09) | Medium | New-device notice, a fresh code before sensitive changes, recovery email or a logged support check (FR-AUTH-18, 19); code limits (NFR-SEC-21) | Medium |
| D5 | **Illegal images**, including child sexual abuse material (R-32) | Medium | Reports, fast removal, bans in the invite-only beta; a known-image hash check (PhotoDNA or Arachnid Shield, applied for 2026-10-15) required before sign-ups open beyond invites (Isaac, 2026-10-15; EC-49); reporting and preservation route set with the lawyer (EC-48, legal item 35) | Medium in the beta |
| D6 | **People in photos who didn't agree** (R-19) | Medium | Community rule 4; removal on request; [blurring or takedown duty: lawyer, legal item 10] | Low |
| D7 | **Children's data** from under-18s who lie about their age (R-10) | Medium | 18+ at sign-up; age refusal remembered 30 days; accounts found to be under 18 closed and deleted | Low |
| D8 | **Data sent abroad** without a valid transfer basis (R-14) | Medium | London hosting; vendors listed; basis from the lawyer before real tester data (legal item 12) | [after the lawyer] |
| D9 | **Vendors misuse or keep data** | Medium | Minimal data to each (AI: question only; push: no content; Sentry: scrubbed); agreements and deletion terms (legal item 24) | Low |
| D10 | **The beta participant sheet leaks** (names and numbers; R-28) | Medium | Founders only, two-factor sign-in, fixed deletion date (T9, legal item 2) | Low |
| D11 | **Abuse signals become tracking** (IP and device used for more than fake-rating detection) | Medium | Purpose limited (NFR-PRIV-09); keyed hash; 90 days rolling | Low |
| D12 | **A breach** of the database, photos or backups (R-33) | Medium | Encryption in transit and at rest; least-privilege staff access with multi-factor sign-in; backups in a separate account that production can't reach (proposed; open question E16); breach runbook (NDPC within 72 hours, legal item 21) | Low |
| D13 | **Unfair moderation** removes honest opinions or bans wrongly | Low | Written playbook; reasons given; every action logged (FR-MOD-09) | Low |

## 4. Still open before this DPIA can be signed
1. The lawyer confirms a DPIA is required and reviews this draft (legal item 7).
2. Transfer basis (legal item 12) and vendor agreements (legal item 24).
3. The reporting and preservation route for illegal images (lawyer, EC-48, legal item 35).
4. Balancing tests for each legitimate-interest use (abuse signals, analytics, security logs).
5. Retention periods confirmed (legal items 10, 19).
6. NDPC registration tier and whether we need a data protection officer (legal item 15).
7. Re-run before public launch, and before any live or near-live location feature (legal item 29).

## 5. Sign-off
| Role | Name | Date | Decision |
|---|---|---|---|
| Founder (CEO) | Isaac | | |
| Founder (engineering) | Tolu | | |
| Lawyer | | | |
