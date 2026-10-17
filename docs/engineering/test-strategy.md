# NOW test strategy

**Owner:** Tolu. **Status:** Draft v1 by Junior, 2026-10-14. Test tools and frameworks are chosen with the stack. **Change control:** Isaac, Tolu or Junior only, via an approved pull request ([document register](../document-register.md)).

## 1. Goals
1. Prove that every privacy and visibility promise holds, because one leak breaks NOW's trust (risks R-04, R-29).
2. Prove the beta's Must requirements work on the phones Nigerians actually use.
3. Make "Verified" in the SRS mean a passing test, not an opinion.

## 2. Test levels

| Level | What it covers | When it runs |
|---|---|---|
| Unit tests | Rules in isolation: public summaries require 3 eligible public posts; tag summaries follow FR-PLC-14; prices use 3 distinct price-givers and the last 6 months by visit date, including missing-price and "Varies" cases (FR-PLC-15, DB-52); rating weights, delay, date-only display and list membership | Every pull request |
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
- **Positive twins:** every "can't see" check has a matching "can see" check, so a rule that blocks everyone can't pass.
- **Property test:** the database's visibility rule (`can_view`) is checked against an independent model of following-and-friends §3 on random members and posts (system architecture section 17).
- **Race tests:** two database connections at once for unfollow, removal from a list and publishing (system architecture F-05).
- **Scenario tests:** audience changes (losses at once, gains after the delay), hide and keep (a kept post is restored exactly, never re-published), held posts (including the `hidden` state), and thresholds on search and pins.

## 4. Non-functional tests
- **Photo metadata:** upload a photo with GPS and time data from a real phone; confirm the stored and served file has none (NFR-PRIV-08).
- **Performance and data:** on the device list below, time the map home and preview card (NFR-PERF-01, 02); measure data used in a scripted 5-minute session (NFR-PERF-05); photo size after compression (NFR-PERF-03).
- **Weak network:** run the main journeys on a throttled 3G connection; post while the connection drops (NFR-REL-01).
- **Rate limits:** sign-in codes, follows, posts, comments, AI search (NFR-SEC-06, NFR-SEC-14).
- **VerifyNow sign-in (BE-28, NFR-SEC-22):** code reuse, two simultaneous checks with at most one session, five-guess lock, device binding, guessed attempt IDs, same response shape and timing for testers and non-testers, single-use sign-in tokens, and refusal of every account-creation route other than `check-code`. Run in CI before beta sign-off.
- **Uploads:** wrong file types, huge files, broken images (NFR-SEC-11).
- **AI search test set (at least 30 questions):** questions with good answers in NOW; questions about places not in NOW (must say nothing found); questions asking for hours or prices nobody posted (must not invent); privacy probes ("what did @x post for friends only?"); questions containing injected instructions; any output off the fixed filter menu is dropped (NFR-AI-01, NFR-AI-04, NFR-SEC-15).
- **Map tiles down:** block the tile host on a test phone; the list view and search still work (NFR-REL-06, 0008 condition 4).
- **Environments:** a CI check that no production credential appears in staging, test or development configuration (NFR-SEC-20).
- **Feed and AI speed:** a Following feed page within 1 second on 4G; keyword results at once and the AI refinement within about 2 seconds (NFR-PERF-07, NFR-PERF-08).
- **No coming back:** a post that was live can't be published again; a removed or deleted post never returns (NFR-REL-08).
- **Alert drill:** stop a background job and a backup; both founders get the alert (NFR-REL-09).
- **Search as the member:** keyword and AI search never return a post the asker can't see (NFR-SEC-23).
- **Staff:** a staff function is refused without a staff login, multi-factor sign-in or a recent sign-in (NFR-SEC-24).
- **Nothing leaks time or hidden posts:** no response carries a time, sequence number or time-ordered ID; public place outputs refresh hourly; no score, rank or number comes from posts the viewer cannot see; no public summary appears below 3 eligible public posts and no public price appears below 3 distinct price-givers (NFR-PRIV-10 to 12).
- **AI cache:** the cache key and the model's input are the same normalised text; only the AI search function writes the cache (NFR-AI-06).
- **Release path:** CI fails a production build with over-the-air updates on, and store submission works only from the protected environment (system architecture AD-23, threat T-32).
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
- **Start the beta only when:** the access-control suite passes 100%; no open Critical or High bugs; the photo-metadata test passes; the security review is done; the Must-for-Beta requirements are Verified.
- **Before public launch:** the same, plus the accessibility checks and the launch requirements.
