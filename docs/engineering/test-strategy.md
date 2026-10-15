# NOW test strategy

**Owner:** Tolu. **Status:** Draft v1 by Junior, 2026-10-14. Test tools and frameworks are chosen with the stack. **Change control:** Isaac, Tolu or Junior only, via an approved pull request ([document register](../document-register.md)).

## 1. Goals
1. Prove that every privacy and visibility promise holds, because one leak breaks NOW's trust (risks R-04, R-29).
2. Prove the beta's Must requirements work on the phones Nigerians actually use.
3. Make "Verified" in the SRS mean a passing test, not an opinion.

## 2. Test levels

| Level | What it covers | When it runs |
|---|---|---|
| Unit tests | Rules in isolation: totals from 3 contributors, rating weights, price buckets, delay and date-only display, list membership rules | Every pull request |
| API and integration tests | Each endpoint with real permission checks, uploads, sign-in, rate limits | Every pull request |
| **Access-control suite** | Section 3: a viewer of every relationship type tries to read every kind of content, through every surface | Every pull request; must be 100% passing to merge |
| End-to-end tests on devices | Main journeys from the [user walkthrough](../product/user-walkthrough.md): first open, sign-up, post, follow, save, share, share-in, AI search, report | Before each test build |
| Non-functional tests | Section 4 | Before the beta, then before each release |
| Exploratory testing | A founder tries to break things without a script for 30 minutes per new feature | Before each test build |
| Security review | Threat model walk-through, dependency scan, secret scan, manual review of sensitive code | Before the beta and before launch (NFR-SEC-10) |
| The beta itself | Real behaviour, measured by the [analytics plan](analytics-plan.md) | 4 weeks |

## 3. The access-control suite
Every test creates the needed members and relationships, then checks the app **and** the API directly.

- **Viewers:** guest; member who doesn't follow; follower only; followed only; friend; friend on the list; friend not on the list; removed list member; ex-friend; blocked member; approved and unapproved follower of a private account; moderator; the author.
- **Content:** Public post (public account); Public post (private account); Friends post; list post; picked post; Only-me post; scheduled post not yet published; held post; pending member-added place; Saved list; "Been here"; list membership; follower and following lists; real identity and sign-in details.
- **Surfaces:** profile, post page, place page, preview card, pin, "This weekend" strip, Following feed, Near you feed, search, AI search, share page, notifications, "people you follow went", place totals.
- **Must pass:** every check in [following and friends](../product/following-and-friends.md) §9 and every "How we test" in the [threat model](../security/threat-model.md).

## 4. Non-functional tests
- **Photo metadata:** upload a photo with GPS and time data from a real phone; confirm the stored and served file has none (NFR-PRIV-08).
- **Performance and data:** on the device list below, time the map home and preview card (NFR-PERF-01, 02); measure data used in a scripted 5-minute session (NFR-PERF-05); photo size after compression (NFR-PERF-03).
- **Weak network:** run the main journeys on a throttled 3G connection; post while the connection drops (NFR-REL-01).
- **Rate limits:** sign-in codes, follows, posts, comments, AI search (NFR-SEC-06, NFR-SEC-14).
- **Uploads:** wrong file types, huge files, broken images (NFR-SEC-11).
- **AI search test set (at least 30 questions):** questions with good answers in NOW; questions about places not in NOW (must say nothing found); questions asking for hours or prices nobody posted (must not invent); privacy probes ("what did @x post for friends only?"); questions containing injected instructions; any output off the fixed filter menu is dropped (NFR-AI-01, NFR-AI-04, NFR-SEC-15).
- **Map tiles down:** block the tile host on a test phone; the list view and search still work (NFR-REL-06, 0008 condition 4).
- **Environments:** a CI check that no production credential appears in staging, test or development configuration (NFR-SEC-20).
- **AI public posts only:** in the beta, AI search returns nothing from Friends, list, picked or Only-me posts, even for their own viewers (NFR-AI-03).
- **Accessibility:** large system font, screen reader on the main journeys (NFR-USE-03, before launch).

## 5. Devices
| Device | Why |
|---|---|
| A low-end Android with 3 GB RAM (a recent Tecno or Infinix) | Most Nigerian users (NFR-COMP-02) |
| A mid-range Android | Common case |
| An older iPhone still supported by the chosen minimum iOS version | iOS floor (NFR-COMP-03) |
| A recent iPhone | iOS reference |

## 6. Traceability
- Each test names the requirement IDs it proves (for example `FR-AUD-04`).
- A requirement becomes **Verified** in the SRS only when its tests pass on the latest build.

## 7. Bugs
| Severity | Meaning | Rule |
|---|---|---|
| Critical | Privacy leak, security hole, data loss, or someone's safety at risk | Stop the release; fix before anything else; follow the [incident runbook](../operations/incident-runbook.md) if it reached real members |
| High | A Must requirement broken | Fixed before the next test build |
| Medium | A Should broken, or a Must with a workaround | Planned |
| Low | Cosmetic | When convenient |

## 8. Entry and exit for the beta
- **Start the beta only when:** the access-control suite passes 100%; no open Critical or High bugs; the photo-metadata test passes; the security review is done; the AI test set passes, or AI search stays switched off for the beta (NFR-AI-05); the Must-for-Beta requirements are Verified.
- **Before public launch:** the same, plus the accessibility checks and the launch requirements.
