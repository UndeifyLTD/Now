# NOW implementation plan: how to read it

**Owner:** Isaac. **Status:** Draft v1 by Junior for Isaac, 2026-10-15. **Change control:** Isaac, Tolu or Junior on their instruction ([CONTRIBUTING](../../CONTRIBUTING.md) §2).

This folder is the plan for building NOW's private beta: every piece of work, who owns it, what it waits for, and how it is reviewed. It is split so no file is a wall of text:

| File | What it holds |
|---|---|
| [plan.md](plan.md) | **Start here.** How the work is split, who owns each feature, the milestones, what waits for what, spikes, design, beta operations, review gates, load |
| [contracts.md](contracts.md) | The fixed shapes one founder builds and the other uses, so both can work at once |
| [workstreams/foundations.md](workstreams/foundations.md) | Repo, CI, environments, accounts, secrets |
| [workstreams/database.md](workstreams/database.md) | Tables, the visibility rule, API functions, jobs, in build order |
| [workstreams/backend.md](workstreams/backend.md) | Supabase Edge Functions and the AWS services |
| [workstreams/map.md](workstreams/map.md) | The base map, tiles, pins and the map home, step by step |
| [workstreams/app.md](workstreams/app.md) | The phone app screen by screen, and the admin console |
| [workstreams/security.md](workstreams/security.md) | Security review, test suites, detection, red team, sign-off |
| [workstreams/testing-release.md](workstreams/testing-release.md) | App testing, devices, builds and the beta entry check |

The plan builds what the [system architecture](../engineering/system-architecture.md) designs and the [SRS](../requirements/srs.md) requires. It links to them instead of repeating them, so each fact lives in one place.

## How to read a task row
Every task is one row in a table with the same ten columns:

| Column | Meaning |
|---|---|
| **ID** | Prefix and number, for example `DB-21`. **IDs are permanent:** never reused or renumbered; a dropped task is marked ⏸️ or struck through, never deleted. |
| **Task** | What to build, in plain words; "Done when" says how we know it's finished, where that isn't obvious. |
| **Owner** | Isaac, Tolu, or Both. The owner builds it and keeps its status current. |
| **Reviewer** | Always the other founder (Both for joint tasks). Nobody approves their own work. |
| **Depends on** | Task IDs that must be done first. A task doesn't start until these are ✅, unless it builds against a contract stub (contracts.md §1). |
| **Delivers** | The requirement IDs it satisfies. When the task is done, those rows in the SRS move to Built, then Verified once a test proves them. |
| **M** | The milestone it belongs to: M0 to M4, or Later (after the beta). |
| **Size** | S (up to a day), M (about 2–3 days), L (about 4–5 days). |
| **Gate** | How it is reviewed: Code, Code + Security, Docs, or — (no review needed). See [plan.md](plan.md) §8. |
| **Status** | ⬜ not started · 🔄 in progress · 🟡 waiting on someone · ⛔ blocked · ✅ done · ⏸️ deferred |

**Prefixes:** FND foundations · DB database · BE backend · MAP map · APP app and console · SEC security · QA testing and release · SPK spikes · CON contracts · DES design · OPS beta operations.

## Rules
1. **No work without a task ID.** New work is added as a new row with the next free number in its file, in the same pull request as the first code, or by the founders first if it changes scope.
2. **Every pull request names its task ID(s)** and updates their status. When a task is done, the SRS rows it delivers are updated in the same pull request (NFR-MAINT-03).
3. **Waiting is explicit.** If a task is blocked, its status says ⛔ and the reason goes in the task text.
4. **Contracts before code across owners** ([contracts.md](contracts.md)): never reach into the other founder's tables or components.
5. **Proposed is not decided.** Tolu's assignments are proposals until he agrees. The architecture is accepted by both founders except AD-20 (open question E16). Tasks marked 🟡 build requirements still waiting for a founder.
6. **The trace check** (`python -I .claude/skills/now-trace-check/check.py`) checks this folder too: every ID is unique, every dependency exists, every owner and reviewer is valid and different, no task depends on one in a later milestone, there are no dependency loops, and every Must or Should requirement for the beta is delivered by at least one task that isn't Later. It can't tell when a task delivers only part of a requirement; [plan.md](plan.md) §9 lists those.
