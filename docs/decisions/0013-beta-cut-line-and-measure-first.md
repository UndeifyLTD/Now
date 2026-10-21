# 0013: Beta cut line, and measure first

**Status:** Proposed by Isaac on 2026-10-21, with Junior. Waiting for Tolu to accept or challenge it. **Not in force until Tolu accepts**: the cut line (OPS-23) and any change to a requirement need both founders. Nothing in the requirements or the task tables has been changed yet.

## Decision
1. **Measure the real pace first, then decide the beta cut line.** The plan's estimates assume ordinary coding. The founders will code with AI, and nobody knows yet how much that shortens the work. Time the first Isaac tasks (DB-04, DB-06, DB-18) against their sizes, and decide the cut line from that, not at the end of M1.
2. **Move the candidates in the table below from "Beta" to "Launch"** unless Tolu shows one of them feeds a pass mark. Each move keeps its ID; the requirement is marked moved, not deleted (SRS section 1.4).
3. **Do not change the stack.** The stack check (below) found no stack-level reason for the overrun and no reason to change decision 0008.
4. **Measure first.** Before testers exist, all six pass-mark queries (analytics plan section 3) run on a simulated cohort whose right answers are known. A pass mark that cannot be computed on day 1 is not a pass mark.
5. **Put the visibility rule under a size test in M1**, when it is first written, not in M3.

## Context
- **The estimate** (plan section 10, counted 2026-10-15): about 510 ideal working days to the beta: Isaac about 278, Tolu about 231. Tolu is about 10 weeks behind Isaac, at his 40 hours a week.
- **Isaac's capacity (corrected 2026-10-21).** Plan section 11 and T1 say Isaac's 10-hour days run to the end of November. **Isaac says that is wrong: they do not end then.** The new end date is not known, and plan section 11 and T1 still show November until Isaac gives it. The founders will also code with AI, so the plan's sizes are probably too high for code tasks. Both points are unmeasured. They do not touch Tolu's side of the gap: his work is also AI-assisted, so the ratio between the two may not move.
- **"Cut the Shoulds and Coulds" is not enough.** 108 of the 135 beta requirements are Must. Tasks tagged only Should or Could add up to about 22 ideal days. Method: each task takes the highest priority among its requirements; sizes S=1, M=2.5, L=4.5 days; the count is Junior's, 2026-10-21, and has not been checked by Tolu. Risk R-30 already says the answer is to keep only what the six measures need as Must. That was never done.
- **What the six measures need:** activation (follow, save or post), posting, following (3 follows), saves (3 saves), repeat use, referral by invite (analytics plan section 3). The guest map, the place page, posting with a photo, follow, save, invites and the safety set serve these.
- **The safety set stays.** 18+ check, recovery that survives a SIM swap, reports, photo takedown, the moderation queue, account deletion and the visibility rules (decisions 0002 and 0006) are not candidates. Cutting a feature is allowed; weakening a protection is not.

## Candidates to move to Launch
Days are the tasks that serve only that requirement. Tasks shared with other requirements are not counted, so every figure is a minimum.

| Candidate | Requirements | Days (min) | Owner of the work | Does it feed a pass mark? | Also touches |
|---|---|---|---|---|---|
| Saved lists and "Choose people" (beta audiences become Public, Friends, Only me) | FR-AUD-02 to 06 | 8.5 | Isaac | No. A smaller audience set also shrinks the leak surface. | Decision 0002, [following and friends](../product/following-and-friends.md): both founders must read it |
| Place-review proposals | FR-PLC-13 to 21, FR-POST-21 to 23, FR-MOD-10 | 18.5 | Isaac 7.5, Tolu 11 | No | Accepted 2026-10-17 as Must; this reverses a 4-day-old accept, so it is Tolu's call first |
| AI search (the gate in 0008 stays; this removes the build effort) | FR-SRCH-02, NFR-AI-* | 3.5 | Tolu | No ("track" line only) | Decision 0006 includes it; 0008 already allows launching without it |
| People suggestions | FR-SOC-08 | 3.5 | Isaac | **Maybe**: could help "follows 3 people". Tolu to say. | |
| "Tonight / This weekend" strip | FR-MAP-08 | 2 | Isaac 1, Tolu 1 | Maybe repeat use. Tolu to say. | |
| Private ranked list | FR-POST-10 | 2 | Tolu | No | |
| Data export | FR-SET-02 | 1 | Isaac | No | Needed before launch; check legal item first |
| "Posted near you" push | FR-NOT-04 | not isolated | Tolu | No. Keep follower and comment pushes: they drive repeat use. | |
| TikTok and Instagram share-in | FR-SHR-02 | not isolated | Tolu | No ("track" line only) | Already a Should |

**Total at least about 39 ideal days.** That is not enough alone to close Tolu's 10 weeks (about 50 days). The rest has to come from the next rule.

## Rebalance
- Move whole features between owners, not parts of tasks. Plan section 10 already names two: notifications (DB-44, BE-07, APP-41, SPK-08) and sharing (BE-10, APP-40, SPK-04).
- Plan the move around Isaac's real end date for the 10-hour days (open below), once he gives it, and around the pace measured on his first tasks.
- Re-measure at the end of M1 and rebalance again. This decision sets the starting point; it does not replace that check.

## Stack check
Junior ran the four-question "deeper version" prompt (from [Rieseberg's ambition tutorial](https://felixrieseberg.com/how-to-be-more-ambitious-a-tutorial-for-humans-with-models/)) against decision 0008 and the architecture. Findings, from the documents only; nothing was run or measured:

1. **What a top team would do that we do not ask for yet:** test the visibility rule at a realistic size. The rule joins friends, lists, blocks and audiences on every read; that is where Postgres row-level-security apps usually get slow. DB-70 does the size test in M3; by then the rule has shaped everything on top of it.
2. **The rawest material:** real Lagos phones and networks. Conditions 1, 4, 7 and 9 of 0008 already ask for this (Tecno and Infinix, four-network SMS, tile coverage in known streets, Overture duplicates). Keep them as hard gates.
3. **Methods:** run `EXPLAIN ANALYZE` on the feed, place-page and map-tile queries against staging with about 100,000 posts, 20,000 members and a few hundred places with 10,000 follow edges; the independent-model property test already planned (SEC-11); the Supabase security and performance advisors at the end of each milestone (Junior has not checked whether the CLI can run them in CI; the dashboard can).
4. **Something other than us to show it is right:** the access-control suite, the property test and real devices already do. The two reviewer agents are the model checking the model, so they do not count as outside checks. The red-team pass (SEC-30) is the outside judge and is in M3; schedule it now so it is not squeezed.
- **Self-hosting on AWS is about 30 ideal days** (AWS set-up 7, photo pipeline 8, guest edge 7, own map tiles 6, backup account 2.5: Junior's count of the task tables, 2026-10-21). That is about 6% of the plan. It is not the cause of the overrun, and Isaac decided on 2026-10-16 to stay on AWS. No change proposed.
- **Not checked:** library versions and their compatibility (Expo SDK 57, MapLibre React Native, Supabase CLI), and prices. Decision 0008 records them as checked on 2026-10-14.

## Rules that come with it
- **Size test (new condition for DB-21 and SEC-11):** with the dataset above on staging, the feed page, the place page and a map tile each answer in under **200 ms at the 95th percentile**, measured in the database. 200 ms is a starting target to confirm or change with the first run; it is never relaxed to meet a date.
- **Measure-first (new acceptance for DB-46):** a script builds a simulated cohort with known answers (for example, 30% of members post in their first 14 days) and the six queries return those answers. Founders, team accounts and founding posters are excluded as in the analytics plan.
- **Beta pass marks stay as locked** (T14, 2026-10-15). Nothing here changes a pass mark or a definition.
- **Each moved requirement:** SRS priority text changes to "Launch (moved by 0013)", the task moves to Later, and the change log records it. Done only after Tolu accepts.

## Open
- **Tolu:** accept, trim or add to the candidate table. He knows which candidates feed a pass mark.
- **Both:** confirm the rebalance (which two features move to Isaac).
- ~~**Isaac:** the end date for the 10-hour days.~~ Answered 2026-10-21: there is none. Plan section 11 and T1 corrected.
- **Isaac:** book the red-team pass (SEC-30) with someone outside the two founders.

## Cost and risk
- **Risk R-30** (too much scope) is the one this answers. If this is not decided, M1 is the first place the schedule fails.
- **Risk of cutting:** a candidate that quietly feeds a pass mark makes the beta read as a fail for the wrong reason. The table's "feeds a pass mark" column is there for that.
- **Risk of not testing at size:** a visibility rule that is correct but slow forces a redesign after screens are built on top of it.
- **Estimates are unmeasured.** Every figure above comes from the plan's own sizes. AI-assisted coding speeds up writing code, but not the spikes, the real-phone tests, the reviews, the lawyer or seeding, so the saving will be smaller than the code share suggests.

## Revisit when
- After the first three Isaac tasks are done and timed, and again at the end of M1: re-measure the real pace and re-run the load table.
- Tolu shows a candidate feeds a pass mark.
- The size test fails the 200 ms target.
