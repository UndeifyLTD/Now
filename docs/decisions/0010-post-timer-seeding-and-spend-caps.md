# 0010: Post timer, seeding without a focus area, spend caps

**Status:** Accepted. Proposed by Tolu on 2026-10-15, with Junior; accepted by Isaac on 2026-10-15, including Tolu's answers to the shared open questions below and Junior's one refinement (abuse signals stored under a keyed hash). **It amends accepted decisions:** 0006 rows 6 and 13 (one area first; 1 hour by default), 0002 §3 (focus on Lekki Phase 1 and VI) and 0007 point 6 (a smaller area). Where it conflicts with them, this record wins.

## Decision
1. **Post timer, not a fixed hour and never live location.** A new post appears after a timer the member picks: about 1 hour by default, or 2 hours, 3 hours, tonight or tomorrow morning; "Post now" stays one tap away (FR-POST-07). (Amended 2026-10-22: a dial from 5 minutes to 24 hours replaces the 2- and 3-hour choices; see the amendment below.) A small random extra (up to about 30 minutes) is added, so when a post appears doesn't reveal when it was written. Posts still show the date, never the time. NOW does not track live location to decide when someone has left (0002, 0006; legal item 29).
2. **Seeding without a focus area.** The founders and 5–10 founding posters seed wherever they normally go, anywhere in Lagos; there is no recruiting or seeding focus area. Members could already post anywhere (0006 row 6).
3. **Spend caps only where outsiders can run up the bill.** SMS sign-in codes and AI search have hard monthly caps: when reached, codes pause (guests keep browsing) or AI search switches off (normal search still works). Database, hosting and photos are tracked, never stopped. Alerts fire at 50% and 80% of every service's budget (NFR-COST-02).
4. **Tolu accepts Isaac's system architecture** (`docs/engineering/system-architecture.md`, as finished after its review passes), except "Spend cap on in the beta (fail closed)" in section 15 C, which point 3 replaces.

## Context
- Tolu, 2026-10-15: a fixed hour doesn't guarantee the person has left; a member-set timer gives them control without location tracking.
- Tolu, 2026-10-15: the team doesn't have the people or money to seed or recruit around one area.
- Tolu, 2026-10-15: shutting core services on a cap would break the beta for everyone; but phone sign-in (0009) lets strangers trigger paid SMS (SMS pumping, threat model T-12), so those two meters keep hard caps.

## Options considered
- **Member-set timer with a random extra: chosen.** **Live location to detect leaving: rejected** (ruled out in 0002 and 0006; a new DPIA and lawyer review first, legal item 29; stalking risk if it leaked; battery and data). **"Publish when I tap" with a reminder: replaced** by the timer, at Tolu's choice.
- **Seed anywhere: chosen.** **One focus area: rejected** for lack of people and money.
- **Hard caps on SMS and AI only: chosen.** **Caps on everything (section 15 C): rejected** (an outage for everyone). **Tracking only: rejected** for SMS and AI (a bill only seen after the money is gone).

## Rules that come with it
- FR-POST-19 (timer), NFR-COST-02 (reworded), NFR-SEC-21 (Tolu's starting limit: at most 5 codes per number in 2 minutes, plus device, network and IP limits).
- **Cold start is harder:** with no focus area the map is thinner everywhere (R-01). Recruit friend groups who go out together, so their posts land on the same places; the beta leans on "People I follow" more than map density.
- **The seeding gate** becomes a count: 40–80 seeded posts and at least one post from each recruited group in week 1, instead of "the map isn't empty anywhere in the area".
- **Zone safety:** 0002's zone safety review now covers Lagos, not one zone (legal item 31).

## Tolu's answers to shared questions (agreed by Isaac, 2026-10-15)
- **T2:** no fixed area (point 2).
- **T4:** no freebies, as a written rule: founders, team and founding posters never post about a place that gave them anything free; if offered, they decline or pay.
- **T13:** both founders decide at a meeting in the week after week 4, using the locked pass marks; if they disagree, the marks decide.
- **T14:** lock the draft pass marks in the beta plan, with "active" defined as opening the app and doing at least one action that week, and at least half the testers recruited beyond close friends (R-31).
- **NFR-PRIV-09:** abuse signals kept 90 days on a rolling basis, longer only for accounts under an open investigation until it closes; stored under a keyed hash (an HMAC with a secret key held outside the database, Junior's refinement accepted by Isaac: a plain hash of an IPv4 address can be reversed in minutes because there are only about 4 billion addresses); the lawyer confirms.
- **P14:** following venues waits until after the beta; later, "follow a place" for new posts about it, and venue-written posts only ever with a label.

## Open
- The exact SMS limits, timer choices and cap amounts, in the technical design. Owner: Tolu.

## Amendment, 2026-10-22: the timer dial (Tolu; Isaac's agreement reported by Tolu)
- The member sets their own delay on a dial from 5 minutes to 24 hours, in minutes, and it is used exactly: a delay the member picks is already unpredictable to anyone watching. The untouched default (about 1 hour), "tonight" (22:00 Lagos time, offered only before 21:00) and "tomorrow morning" (08:00 Lagos time; chosen before 05:00 it means the same day) keep the random 0-30 minutes and the quarter-hour, because those are the delays a watcher could guess. "Post now" shows at once. A dialled delay under 60 minutes protects less than the default, as "Post now" does, so the app shows it the same warning ("people may know you're there"); accepted as the member's own choice (timer review, 2026-10-22). FR-POST-19 updated; built in `api.create_post` (DB-32).

## Cost and risk
- R-01 (cold start) rises with no focus area. R-18 (dollar costs) is held by the SMS and AI caps and alerts.
- A cap stopping SMS stops new sign-ups until a founder raises it; browsing is unaffected.

## Revisit when
- Week 1 of the beta shows a near-empty map for most testers.
- A cap is hit by real use, not abuse.
