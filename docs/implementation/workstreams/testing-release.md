# Testing, devices and release (QA)

**Owner:** Tolu, with Isaac on devices and the beta entry check. **Status:** Draft v1 by Junior for Isaac, 2026-10-15. Tolu's tasks are proposed until he agrees. **Change control:** Isaac, Tolu or Junior on their instruction ([CONTRIBUTING](../../../CONTRIBUTING.md) §2).

How the app is tested outside the security suites (which are in [security.md](security.md)), on which phones, and how builds reach testers. Its source is the [test strategy](../../engineering/test-strategy.md), [system architecture](../../engineering/system-architecture.md) §4.13 and AD-23, and open question E11 (Google Play internal testing first; TestFlight when the Apple fee is affordable).

**Waits on:** APP-01 (the Expo project) and FND-07 (CI).
**Waited on by:** the beta entry check (QA-13), which is the last gate before testers.

## 1. Rules
1. **Every test names the requirement IDs it proves,** so a report can show which Beta requirements still have no test.
2. **The other founder explores each feature** for 30 minutes without a script before it is called done.
3. **Builds reach testers only from `main`,** through the protected GitHub environment that needs the other founder's approval (AD-23).

## 2. Tasks

| ID | Task | Owner | Reviewer | Depends on | Delivers | M | Size | Gate | Status |
|---|---|---|---|---|---|---|---|---|---|
| QA-01 | **App test setup:** unit and component tests (Jest and React Native Testing Library) running in CI. **Done 2026-10-17 (Tolu with Claude):** Jest 29 with jest-expo 57 and React Native Testing Library 13.3 (the version expo-router's test helpers are built for); test functions imported from `@jest/globals`; `pnpm test` from the root; CI runs the tests on every pull request and push to `main`. | Tolu | Isaac | APP-01, FND-07 | — | M1 | S | Code | ✅ |
| QA-02 | **End-to-end smoke tests on a device** (Maestro): the M1 journey (sign in, map, post, a friend sees it, a stranger doesn't), extended at M2 to every main journey. | Tolu | Isaac | APP-33, MAP-08 | NFR-COMP-01 | M2 | M | Code | ⬜ |
| QA-03 | **Device lab** (test strategy §5): a recent low-end Android with 3 GB RAM (Tecno or Infinix), a mid-range Android, a recent iPhone and an older iPhone on the chosen minimum iOS version; SIMs on MTN, Airtel, Glo and 9mobile, and numbers from each allowlisted country, for the SMS spike. | Isaac | Tolu | — | NFR-COMP-02 | M0 | S | — | ⬜ |
| QA-04 | **Speed and data budgets on the devices:** photos about 200 KB, a 5-minute session under 10 MB, the feed within 1 second; the map's own budget is MAP-14 and the preview card's is APP-30. | Tolu | Isaac | QA-03, APP-27, APP-36, MAP-14 | NFR-PERF-03, NFR-PERF-05, NFR-PERF-07 | M3 | M | Code | ⬜ |
| QA-05 | **Weak network:** the main journeys on throttled 3G; posting while the connection drops leaves one post, not two. | Tolu | Isaac | APP-05 | NFR-REL-01 | M3 | S | Code | ⬜ |
| QA-06 | **Requirement coverage report:** CI lists every Beta requirement with no test that names it. **Built 2026-10-29 (Claude for Tolu), uncommitted on `feature/qa-06-requirement-coverage`:** `pnpm requirements:coverage` (`scripts/requirement-coverage.mjs`, with its own tests) reads the SRS, searches `supabase/tests` and every `*.test.*` or `__tests__` file, and writes the untested Beta requirements by priority, plus any ID a test names that the SRS lacks, to the CI run summary. Report only; QA-13 adds `--fail-on-must`. First run: 53 of 203 Beta requirements named by a test (119 Must untested). | Tolu | Isaac | QA-01, DB-02 | NFR-MAINT-03 | M2 | M | Code | 🔄 |
| QA-07 | **Build and submission path** (AD-23): EAS profiles; Play App Signing and managed publishing on; the App Store Connect key and the Play service account only in the protected GitHub environment, never in EAS; CI fails a production build with over-the-air updates on. | Tolu | Isaac | APP-01, FND-07, OPS-05 | NFR-COMP-01 | M2 | M | Code + Security | ⬜ |
| QA-08 | **Google Play internal testing:** the track with up to 100 testers added by email (from the invite page, BE-24); the first internal build. | Tolu | Isaac | QA-07, BE-24 | NFR-COMP-01 | M3 | S | Code | ⬜ |
| QA-09 | **TestFlight** once the yearly Apple fee is affordable (E11). | Tolu | Isaac | QA-07 | NFR-COMP-01 | Later | S | Code | ⏸️ |
| QA-10 | **App store submission checklist** (document register trigger: about 2 weeks before the first test build): content rules, account deletion, data-safety form from the data map. | Tolu | Isaac | QA-07 | NFR-COMP-04 | M3 | S | Docs | ⬜ |
| QA-11 | **Release checklist and minimum version:** version numbers, release notes, the minimum supported app version in `app_config` so a broken old build can be stopped. | Tolu | Isaac | DB-05, QA-07 | NFR-MAINT-01 | M3 | S | Docs | ⬜ |
| QA-13 | **Beta entry check** (test strategy §8): the access-control suite at 100%; no open Critical or High bugs; the photo-metadata test passing; the security review signed (SEC-33); every Must-for-Beta requirement Verified in the SRS. | Tolu | Isaac | SEC-33, SEC-17, QA-04, QA-06 | NFR-SEC-02 | M4 | S | Docs | ⬜ |
