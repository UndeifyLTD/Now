# NOW roadmap and progress tracker

Status: **Draft v2, updated by Junior on 2026-10-14** after Isaac accepted decision 0006. The master plan for NOW, built in the same shape as Lingora's roadmap. It becomes the locked plan once Isaac or Tolu says "lock it".

## Start here (for any person or AI picking up this project)

Read this section first. It says what is happening now and what to do next. If something is not written here or in a linked document, ask Isaac; don't guess.

- **Phase (2026-10-18):** building the private beta (milestone M0, foundations). Built so far: the repo skeleton and CI (FND-06, FND-07), the Expo app on SDK 57 (APP-01, opens on Tolu's iPhone in Expo Go), app tests (QA-01), navigation with the sign-in gate (APP-03), DB-01 schemas and roles on staging, and FND-15 shared types and validation (PR #7). DB-02 and DB-03 remain in progress. DB-05 config and DB-17 contract stubs are merged and signed off by Isaac (2026-10-22), as are DB-10, DB-11, DB-16 and DB-30. The domain **undeify.com** is bought, with email on Zoho.
- **What NOW is (since 2026-10-14):** a social map of places. Users post about places they've been (photos, their own words, Worth it / Mid / No, an optional price per head), follow each other by username, and open a map of public pins. The team seeds one area so the map isn't empty; users build the rest. Decision [0006](decisions/0006-now-as-a-social-map.md), proposed by Tolu and accepted by Isaac. The full walkthrough is in [product/user-walkthrough.md](product/user-walkthrough.md); following and friends in [product/following-and-friends.md](product/following-and-friends.md).
- **Company priority (Isaac, 2026-10-14):** NOW goes first. Lingora is on hold until further notice, to resume once there is data on whether users need it (expected end of 2026 or early 2027).
- **The test:** a 4-week private beta of the real app on Android and iOS ([validation/beta-plan.md](validation/beta-plan.md)), replacing the WhatsApp concierge test. Because the beta is a real app, **the tech stack comes first**.
- **Next actions, in order:**
  1. Stack accepted (0008, 2026-10-15). Tolu: the week-1 spike and the AWS review pass (0008 conditions 1, 4, 9, 12); E3, E4 (0009), E5, E6, E9 in the spike; E11 is Isaac's. See [open questions](open-questions.md). Owner: Tolu, with Isaac.
  2. Beta pass marks locked 2026-10-15 (T14, decision 0010); welcome screen (P13) decided 2026-10-14; phone sign-in decided by 0009 (accepted 2026-10-15), with the VerifyNow beta route accepted in 0012 on 2026-10-17. Its pre-tester conditions remain open. Owner: Isaac, Tolu.
  3. Capacity (T1); the area is settled (no focus area, 0010); seed budget decided by 0007. Owner: Isaac, Tolu.
  4. Junior drafts the participant notice (legal item 1), the community rules and the interview script. Owner: Junior.
- **Waiting on:** see **"Waiting on Isaac"** just below.
- **Where things live:** requirements in [requirements/srs.md](requirements/srs.md) and risks in [requirements/risk-register.md](requirements/risk-register.md); decisions in [decisions/](decisions/); the beta in [validation/beta-plan.md](validation/beta-plan.md); product detail in [product/](product/); undecided questions in [open-questions.md](open-questions.md); legal items in the [legal action list](legal/legal-action-list.md); research in [research/](research/).

## Waiting on Isaac (recorded by Tolu, 2026-10-17; rewritten by Junior for Tolu, 2026-10-29)

**Isaac, or Isaac's Claude: read this first when you pull or ask what is next.** Tolu's work is blocked on the items below. Clear them in this order, and update this list as you go.

**1. Code to land (every remaining Tolu database task waits on these)**
- **DB-21 part 2, DB-62, DB-60: merged 2026-10-29** (#94, #93, #95).
- **DB-63 (rating integrity): pushed 2026-10-30** on `feature/db-63-rating-integrity` (migration `20261030100000`). Isaac opens the PR; Tolu agrees the trigger and index it adds on `app.ratings` (contracts §2); both confirm the burst numbers (5 raters, 3 linked, 1 hour); Isaac decides whether likes, saves and "Been here" get burst checks before public launch (NOW-SF-182).
- **DB-07 (staff logins, audit log): merged 2026-10-29 (#73)** by Tolu after merging `main` into it, regenerating the types and adding the NOW-SF-112 fix (`20261029100000`: the daily clean-up checks `app.staff` itself); all 37 database test files pass in CI. NOW-SF-076 to 086 and 094 to 098 locked by Isaac 2026-10-29. Isaac still decides **E20** (a staff login's first sign-in step; blocks DB-61, APP-51).
- **DB-50 (photo links): pushed 2026-10-30** on `feature/db-50-photo-signing` (migration `20261030120000`), stacked on DB-64 (merge DB-63, DB-64, then DB-50). Unblocks Tolu's DB-38 (place reads); feeds show photos from the day it lands.
- **DB-55 (pins): pushed 2026-10-30** on `feature/db-55-pins` (migration `20261030130000`), stacked on DB-50 (merge DB-63, DB-64, DB-50, then DB-55). Unblocks Tolu's DB-70 (with DB-38). Tolu confirms the proposed zoom range, pin cap, box size and rate with the map screen.
- **DB-24, DB-65:** block Tolu's DB-14, DB-35, DB-42 and DB-70.
- **DB-64 (team accounts): pushed 2026-10-30** on `feature/db-64-team-accounts` (migration `20261030110000`), stacked on DB-63: merge DB-63 first, then Isaac opens this PR; Tolu agrees the analytics re-stamp on his `analytics.events` (contracts §2). Unblocks Tolu's APP-43 (the "NOW team" label).

**2. Decisions only Isaac can unblock**
- **E17:** does a block survive the blocked person deleting their account? Shapes DB-23 and DB-65, and Tolu's account purges call DB-65's erase helpers. See [open questions](open-questions.md).
- **Reviews after the fact: done.** Approved by Isaac on 2026-10-29 (Junior reviewed each for Isaac): DB-47's three contract changes (#48); the E19 picks contract (#56); the FR-POST-19 timer-dial amendment (#57); the device check DB-13 added to `require_member` (#69); `merge_places` returning the merge ID (#68); the contract changes in #36 to #38.

**3. Joint decisions (Isaac and Tolu)**
- **DES-01, the design direction:** Tolu's task; pick one from [prototypes/design-directions](../prototypes/design-directions/README.md). It blocks APP-02, DES-02 and so almost every app screen.
- **E15:** the country allowlist for phone sign-in.
- **SF-126:** auto-reject pending places nobody has checked after a while, or not.
- **GitHub Team** (about $4 per user per month): needed for FND-01 (branch protection) before any sign-in or member-data code is merged.
- **E16 / OPS-16:** backups in a separate AWS account or not.
- **Register Undeify Ltd with CAC:** unlocks our own SMS sender name and DND route, Meta (WhatsApp) verification, organisation store accounts (D-U-N-S) and the legal set-up.
- **Waiting for Tolu, not Isaac:** decisions [0013](decisions/0013-beta-cut-line-and-measure-first.md) (cut line, measure first) and [0014](decisions/0014-base-map-from-openfreemap.md) (OpenFreeMap base map). Isaac still gives the real end date of his 10-hour days so plan section 11 and T1 can be fixed.

**4. Isaac's tasks that block Tolu's spikes and backend**
| Isaac's task | Unblocks for Tolu |
|---|---|
| **QA-03** device lab (a low-end 3 GB Android) | SPK-01, the week-1 device test; SPK-03, the VerifyNow spike, and so BE-28 sign-in |
| **FND-07** CI, last steps | BE-01 (Edge Functions base) and so every backend task; switch on Dependabot alerts and security updates |
| **SPK-02** map spike | the map work (MAP-*) |
| **FND-09, FND-10** AWS | photos, tiles, backups |
| **APP-27** photo module, **APP-23** audience picker | Tolu's posting screens (APP-14, APP-33 and on) |

**5. Isaac's other M0 items**
- **OPS-02, engage the lawyer** (critical path for the whole beta).
- **OPS-03, apply for PhotoDNA and Arachnid Shield:** now possible, since undeify.com exists; vetting takes weeks.
- FND-03, FND-04, SEC-01, SEC-03, SPK-05.

**6. For Isaac's information**
- **OPS-01 done by Tolu:** undeify.com bought on Namecheap (2026-10-16, registrar lock, domain privacy, auto-renew); email on Zoho Mail Free (info@, with SPF and DMARC; check DKIM). Registered to Tolu personally until Undeify Ltd exists.
- **Pushed straight to `main` at Tolu's request:** APP-01 (5fce7e5), QA-01 and APP-03 (665ad37, with a now-security-reviewer pass: no Critical or High, four findings fixed). Reviewed after the fact and approved by Isaac on 2026-10-29.
- **Sentry:** the free plan allows one user, so Tolu signs in and Isaac gets alerts by email (FND-12).
- **UndeifyIT** is still a member of the GitHub organisation, with read access to the repo. Remove it, and require two-factor sign-in for the organisation.
- **pnpm on Windows:** pnpm hangs when it hands off to the pinned copy named in `packageManager`. Workaround: run the pinned copy directly. A likely fix is `managePackageManagerVersions: false` in `pnpm-workspace.yaml` (Isaac's call).
- **Expo:** project `@undeifyltd/now`; the old empty "Undeify LTD" project can be deleted. Isaac should use his own Expo account, invited to `undeifyltd`, not a shared one.

### Status key

| Mark | Meaning |
|---|---|
| ✅ | Done, with evidence (a document, a filing, a written answer) |
| 🔄 | In progress |
| 🟡 | Waiting on someone (a founder's decision, the lawyer, a vendor) |
| ⛔ | Blocked by something else (named in the row) |
| ⬜ | Not started |
| ⏸️ | Deferred to a later release, on purpose |

### Progress tracker

| Workstream | Status | Updated | Next step | Owner | Where |
|---|---|---|---|---|---|
| Concept research | ✅ | 2026-10-13 | Update when facts change | Junior | [research/2026-10-13-concept-research.md](research/2026-10-13-concept-research.md) |
| ChatGPT report review | ✅ | 2026-10-13 | History only | Junior | Concept research, addendum |
| Tolu's brief review | ✅ | 2026-10-13 | History only | Junior | [research/2026-10-13-tolu-brief-review.md](research/2026-10-13-tolu-brief-review.md) |
| Drop LIFE, focus on NOW (0001) | ✅ | 2026-10-14 | Accepted by Tolu | Tolu | [decisions/0001](decisions/0001-drop-life-focus-on-now.md) |
| Trust rule, area, safety (0002) | ✅ | 2026-10-14 | Accepted as amended by 0006 | Both | [decisions/0002](decisions/0002-content-trust-rule-and-launch-zone.md) |
| Home screen (0003) | ✅ | 2026-10-14 | Decided by 0006: map home with a "This weekend near you" strip | Both | [decisions/0003](decisions/0003-home-screen.md) |
| Rating rules and venue complaints (0004) | ✅ | 2026-10-14 | Accepted as amended by 0006 (free text allowed); lawyer reviews before launch | Both | [decisions/0004](decisions/0004-rating-rules-and-venue-complaints.md) |
| Working name and public copy (0005) | ✅ | 2026-10-14 | Accepted by Tolu, both parts | Tolu | [decisions/0005](decisions/0005-working-name-and-public-copy.md) |
| NOW as a social map (0006) | ✅ | 2026-10-14 | Accepted by Isaac | Both | [decisions/0006](decisions/0006-now-as-a-social-map.md) |
| User walkthrough | ✅ | 2026-10-14 | Junior's proposals accepted by Isaac; welcome screen decided by Tolu (P13) | Both | [product/user-walkthrough.md](product/user-walkthrough.md) |
| Following and friends | ✅ | 2026-10-14 | Accepted by Isaac, with saved audience lists | Both | [product/following-and-friends.md](product/following-and-friends.md) |
| Concierge test plan | ⏸️ | 2026-10-14 | Superseded by the beta; history only | — | [validation/test-plan.md](validation/test-plan.md) |
| Beta plan | ✅ | 2026-10-14 | Accepted; pass marks locked 2026-10-15 (T14, 0010) | Both | [validation/beta-plan.md](validation/beta-plan.md) |
| Tech stack | ✅ | 2026-10-15 | Decision 0008 accepted with conditions by Isaac; conditions before testers | Tolu | Track D below |
| Beta build | ⛔ | — | Blocked by the week-1 spike and Tolu's agreement to the system architecture (accepted by Isaac 2026-10-15, except E16) | Tolu | Track D below |
| Place data (Overture extract) | ✅ | 2026-10-13 | Merge duplicates before seeding | Tolu | [data/](../data/) |
| Open questions map | ✅ | 2026-10-14 | Answer and delete one by one | Everyone | [open-questions.md](open-questions.md) |
| Requirements (SRS) | ✅ | 2026-10-14 | 145 functional, 78 non-functional; Tolu confirms the Proposed items now the stack is chosen | Tolu, Isaac | [requirements/srs.md](requirements/srs.md) |
| Risk register | ✅ | 2026-10-14 | 34 risks; review weekly | Isaac | [requirements/risk-register.md](requirements/risk-register.md) |
| Engineering and operations documents | 🔄 | 2026-10-14 | Drafts written (threat model, data model, CONTRIBUTING, analytics, tests, moderation, seeding, incidents, tester pack); premature ones wait for triggers | Isaac, Tolu | [document-register.md](document-register.md) |
| Legal action list (34 items) | 🔄 | 2026-10-14 | Do the V items before the beta | Isaac | [legal/legal-action-list.md](legal/legal-action-list.md) |
| Lawyer engaged | ⬜ | — | Book one before public launch; items 3, 6 and 34 first | Isaac | Legal list, section 2 |
| Real name | ⬜ | — | "NOW" is the working name; shortlist before going public | Junior, Isaac | [decisions/0005](decisions/0005-working-name-and-public-copy.md) |
| Money from venues | ⏸️ | 2026-10-14 | Not until users and interactions are proven (0006) | — | Stage 4 below |

### Stage overview

| Stage | Status | Note |
|---|---|---|
| 1. Problem and customer | ✅ | Problem, customer and adults-only set |
| 2. Market research | 🔄 | Desk research done; hands-on competitor checks open |
| 3. Validation (private beta) | 🟡 | Beta accepted; pass marks locked and no focus area (0010, 2026-10-15); budget decided (0007); needs the build. **The critical gap** |
| 4. Business model and pricing | ⏸️ | Trust rule set; money deferred until users are proven |
| 5. Place data | 🔄 | Overture extract done; duplicates open |
| 6. Seeded content | ⬜ | Budget decided (0007); no-freebies rule decided (T4, 0010); no focus area |
| 7. Product strategy | ✅ | 0006 accepted |
| 8. MVP scope | 🔄 | Scope in 0006 and the walkthrough; release criteria after the beta |
| 9. Brand and UX | ⬜ | Own visual identity; real name before going public |
| 10–12. Engineering | 🟡 | Tech stack first, then the beta build |
| 13. Legal and privacy | 🔄 | V items before the beta |
| 14. Operations | ⬜ | Daily moderation from beta day 1 |
| 15. Go-to-market | ⬜ | Recruiting beta groups comes first |
| 16–17. Area launch and next areas | ⬜ | |

### How to keep this tracker true

- Whoever starts or finishes a piece of work updates its row (status, date, next step) **in the same change** as the work, and updates "Start here" if the focus moves.
- Mark ✅ only with evidence. If unsure, leave it 🔄 and say what is missing.
- Never delete a row; mark it ⏸️ or ✅.

## How to use this roadmap

- **Tracks run in parallel; stages inside a track run in order.**
- **Every stage ends in a gate** set before the work starts. If a gate is missed, stop or change the plan; don't move the gate.
- **The beta is a real app, built securely from day one:** no secrets in the app, permissions checked on the server, the access-control tests in 0002 section 6, minimum data. Public launch waits for the beta's "continue".
- **The trust rule** (0002): when money starts, venues pay for visibility, never the verdict. Any plan that bends it goes back to both founders.
- **Decisions** go in [decisions/](decisions/). **Undecided questions** go in [open-questions.md](open-questions.md). **Legal items** go in the [legal action list](legal/legal-action-list.md).

---

## Track A: Business

### Stage 1. Problem and customer

- ✅ The problem: Lagos discovery runs on paid influencers who often don't disclose payment; nobody shows what real visitors paid and thought ([concept research](research/2026-10-13-concept-research.md) section 3).
- ✅ The customer: young adults (18+) who go out with friends, starting in one area (0006).
- ✅ Adults only at launch (0006).

### Stage 2. Market research

- ✅ Concept research, ChatGPT report review (Niibow found), Tolu's brief review ("Kona" is Corner).
- ⬜ Hands-on check: install Niibow, Corner and On The Grid in Lagos; note what works here. Owner: Junior lists, Isaac or Tolu installs.
- ⬜ Verify Awari (5K+ downloads claimed, unverified). Owner: Junior.

**Gate:** one-page competitor sheet.

### Stage 3. Validation (the private beta)

The plan, measures and locked pass marks are in the [beta plan](validation/beta-plan.md).

**Before day 1:**
- ⬜ Tech stack chosen and the beta built (Track D). Owner: Tolu.
- ⬜ Capacity and owners (T1). Area (T2: no focus area) and no-freebies rule (T4) decided in 0010. Seed budget decided (0007). Owner: Isaac, Tolu.
- ✅ Pass marks locked (T14), 2026-10-15.
- 🟡 Participant notice drafted, waiting for the lawyer (legal item 1); deletion date 30 days after the beta ends and participant sheet set (legal item 2, T9, Isaac 2026-10-15); no material reward for testers (T11). Owner: Junior, Isaac.
- ⬜ 20–30 behaviour interviews. Owner: Isaac, Tolu.
- ⬜ Recruit 5–10 founding posters **at least 14 days before day 1**, so their ratings count in full by day 1 (0007, T16). Owner: Isaac, Tolu.
- ⬜ Recruit 8–12 friend groups; seed the area with the low-cost plan (decision 0007, accepted): about 40–80 posts. Owner: Isaac, Tolu.
- ⬜ Start date: set once the build date is known (T15). Owner: Isaac.

**Gate:** the beta plan's decision rule: continue (4+ pass, including posting and repeat use), change (2–3 pass), or kill. Signed by both founders (T13).

### Stage 4. Business model and pricing (deferred)

- ✅ Trust rule: what venues can and can't buy ([0002](decisions/0002-content-trust-rule-and-launch-zone.md)).
- ⏸️ Venue offer, prices, timing and payments (B1–B3): after the beta proves users and interactions (0006).
- ⬜ Cost per active user once the stack is chosen: SMS codes, maps, hosting, images, AI search. Owner: Tolu.

---

## Track B: Supply (places and content)

### Stage 5. Place data

- ✅ Overture extract for VI, Oniru, Lekki Phase 1 and part of Ikoyi: 8,679 places, about 691 food and drink ([data/](../data/)). Other areas need their own extract once chosen. **Decision 0011 (accepted 2026-10-15):** extract all of Lagos, since 0010 seeds anywhere. Owner: Tolu.
- ⬜ Merge duplicates (Shiro and Yellow Chilli appear twice). Owner: Tolu.

### Stage 6. Seeded content

- ✅ No-freebies rule for team posts (T4), decided 2026-10-15 in 0010; written into the seeding guide and beta plan.
- ⬜ About 40–80 honest posts from the founders and 5–10 founding posters, using the low-cost plan ([0007](decisions/0007-low-cost-seeding.md)); team posts labelled "NOW team". Owner: Isaac, Tolu.

**Gate (decision 0010):** 40–80 seeded posts and at least one post from each recruited group in week 1; there is no focus area, so the old "map isn't empty anywhere in the area" check no longer applies.

---

## Track C: Product

### Stage 7. Product strategy

- ✅ NOW as a social map ([0006](decisions/0006-now-as-a-social-map.md)); 0002–0004 accepted as amended.
- ✅ 0001 and 0005 (both parts), accepted by Tolu on 2026-10-14.

### Stage 8. MVP scope

- ✅ Scope: 0006 and the [user walkthrough](product/user-walkthrough.md).
- ✅ Junior's proposals in the walkthrough and in [following and friends](product/following-and-friends.md) accepted by Isaac on 2026-10-14; the welcome screen decided by Tolu on 2026-10-14 (P13).
- ⬜ Release criteria for public launch, after the beta. Owner: Isaac, Tolu.

### Stage 9. Brand and UX

- ✅ "NOW" is a working name; the real name is chosen before going public ([0005](decisions/0005-working-name-and-public-copy.md)).
- ⬜ Our own visual identity; Corner's screenshots are reference only. Owner: Tolu.
- ⬜ Public copy drafted (Junior) and checked by the lawyer (legal item 6). Owner: Isaac.

---

## Track D: Engineering (before the beta)

### Stages 10–12. Technical planning, build, testing and security

- ✅ Stack accepted with conditions in [decision 0008](decisions/0008-tech-stack.md) (Tolu's proposal, accepted by Isaac on 2026-10-15 with AWS hosting and AI search as a filter picker; E1, E2, E10 answered). Still open: E5, E6, E9 (checked in the spike), store accounts (E11, Isaac). Condition 12 done 2026-10-15 (review pass 4); system architecture accepted by Isaac the same day except E16. Owner: Tolu.
- 🟡 Base map from OpenFreeMap proposed in [decision 0014](decisions/0014-base-map-from-openfreemap.md) (Isaac, 2026-10-22), changing part of 0008. Waiting for Tolu. Owner: Isaac.
- 🟡 Phone and SMS code sign-in for the beta accepted in [decision 0009](decisions/0009-phone-sign-in.md) and amended by [decision 0012](decisions/0012-beta-sign-in-codes-through-verifynow.md) (VerifyNow until Undeify Ltd is registered). Next: complete 0012's staging, delivery, data, security and kill-switch conditions before tester data; E4 remains in the beta; both founders set the allowlist (E15). Owner: Tolu (E15: Isaac, Tolu).
- ⬜ Week-1 spike (0008 conditions 1, 4, 9): real Tecno or Infinix phone test (map, photo scrolling, place pages, navigation); tile-failure test with the list view; share-in on Android and iOS. Owner: Tolu.
- ⛔ Beta build: map, pins, place pages, posts with free text, follow and friends, Saved, "Been here", share link, share-in, AI search, reports and the moderation queue. Waits for the week-1 spike (0008 and the system architecture accepted by both founders on 2026-10-15, except E16).
- ⛔ The access-control tests in [0002 section 6](decisions/0002-content-trust-rule-and-launch-zone.md) and [following and friends](product/following-and-friends.md), automated before the beta.
- ⛔ Security review before the beta goes to testers.
- ⏸️ Groups, voting, chat and live location: deferred (0003, 0006).

**Gate:** access-control tests pass; security review done; data map ready (legal item 19).

---

## Track E: Legal and privacy

### Stage 13. Legal and privacy

- ⬜ V items (1–5) before the beta, plus 12, 24 and 26 (hosting, vendors and share-in, from 0008 and FR-SHR-02). Owner: Junior, Isaac, Tolu.
- ⬜ Book a lawyer before public launch; questions 3, 6 and 34 first. Owner: Isaac.
- ⬜ L items (6–34) before public launch. Owner: as listed.

The full list is in the [legal action list](legal/legal-action-list.md).

---

## Track F: Operations

### Stage 14. Operations

- ⬜ Daily moderation from beta day 1: held posts, reports, photo complaints, new places to check (O1). Owner: Isaac, Tolu.
- ⬜ Support address on a domain we control (O3). Owner: Isaac.
- ⬜ Breach runbook (legal item 21). Owner: Junior, Tolu.

---

## Track G: Go-to-market

### Stage 15. Go-to-market

- ⬜ Recruit the beta groups from the founders' own networks (stage 3). Owner: Isaac, Tolu.
- ⬜ Social accounts once the real name is chosen (0005). Free and organic only; no paid ads for now. Owner: Isaac.

---

## Stages 16–17: Area launch and next areas

### Stage 16. Public launch in the first area

- ⬜ Public launch with founder effort in the beta area; anyone anywhere can still post (0006).
- ⬜ Switch rating-burst detection from flag mode to hold mode before launch (FR-POST-17, T17). Owner: Tolu.

### Stage 17. Next areas

- ⬜ Move founder effort once the first area runs without us pushing it.
- ⏸️ Venue sales (stage 4), events, chat and live location.
