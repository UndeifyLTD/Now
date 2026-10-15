# NOW document register

**Owner:** Isaac. **Status:** Living register, started by Junior on 2026-10-14.

The list of every NOW project document: what it is for, who owns it, where it stands, and, for documents that would be premature today, the event that means it is time to write them. Junior checks this register at the start of NOW sessions and reminds Isaac or Tolu when a trigger arrives.

## Change control (decided by Isaac, 2026-10-14)
- Only **Isaac, Tolu or Junior** (on Isaac's or Tolu's instruction) may change these documents.
- Document changes are committed straight to `main` by Isaac or Tolu, and the other reviews the history after the fact; code goes through a pull request approved by the other founder (CONTRIBUTING.md section 2, Isaac's change of 2026-10-15, Tolu to agree). `.github/CODEOWNERS` names them; GitHub enforces code review once branch protection requiring it is switched on, the day the first code is pushed.
- Junior never commits or pushes to this repo unless Isaac or Tolu explicitly says so.
- Each document carries a status line; a change that alters meaning adds a line to that document's change log.

## Written

| Document | Purpose | Owner | Status |
|---|---|---|---|
| [README](../README.md) | Entry point and reading order | Isaac | Current |
| [roadmap.md](roadmap.md) | Master plan and progress tracker | Isaac | Draft v2 |
| [open-questions.md](open-questions.md) | Undecided questions with owners | Isaac | Living |
| [decisions/](decisions/) | Decision records 0001–0011 | Isaac, Tolu | See each record |
| [product/user-walkthrough.md](product/user-walkthrough.md) | The app from install to everyday use | Tolu | Accepted |
| [product/following-and-friends.md](product/following-and-friends.md) | Follows, friends, audiences, visibility rules | Tolu | Accepted |
| [requirements/srs.md](requirements/srs.md) | Functional and non-functional requirements | Tolu | Living |
| [requirements/risk-register.md](requirements/risk-register.md) | NOW risks, scored and owned | Isaac | Living |
| [security/threat-model.md](security/threat-model.md) | Who attacks NOW, how, and what stops them | Tolu | Draft v1 |
| [engineering/data-model.md](engineering/data-model.md) | Logical data model and data map (legal item 19) | Tolu | Draft v1 |
| [../CONTRIBUTING.md](../CONTRIBUTING.md) | Engineering rules: branches, reviews, secrets, done | Tolu | Draft v1 |
| [engineering/analytics-plan.md](engineering/analytics-plan.md) | Events and exact definitions behind the beta measures | Isaac | Draft v1 |
| [engineering/test-strategy.md](engineering/test-strategy.md) | How NOW is tested, traced to requirement IDs | Tolu | Draft v1 |
| [operations/moderation-playbook.md](operations/moderation-playbook.md) | What gets removed, how fast, escalation | Isaac | Draft v1 |
| [operations/seeding-guide.md](operations/seeding-guide.md) | How the team visits, photographs and writes seeded posts | Isaac | Draft v1 |
| [operations/incident-runbook.md](operations/incident-runbook.md) | What to do when something goes wrong | Isaac | Draft v1 |
| [validation/tester-pack.md](validation/tester-pack.md) | Participant notice, community rules, interview script, invites | Isaac | Draft v1 |
| [validation/beta-plan.md](validation/beta-plan.md) | The private beta | Isaac, Tolu | Accepted; pass marks open |
| [legal/legal-action-list.md](legal/legal-action-list.md) | Every legal item | Isaac | Living |

## Planned: not written yet, on purpose

| Document | Why it waits | Trigger: remind when… | Who |
|---|---|---|---|
| **Technical design** (system diagram, components, environments, stack decision records) | Drafted early at Isaac's request: [system architecture](engineering/system-architecture.md), Draft v6, not decided | Tolu chooses the tech stack (**arrived 2026-10-15:** decision 0008 accepted; the system architecture is the draft to accept next) | Tolu writes; Junior drafts on request |
| **Privacy notice and terms of service** | Depend on the chosen hosting, vendors and data actually collected, and need the lawyer | Hosting and main vendors are chosen (**arrived 2026-10-15:** 0008 accepted), and before the beta build goes to testers (tester version), then before public launch (full version) | Junior drafts, lawyer reviews (legal items 16, 17) |
| **Data protection impact assessment (DPIA)** | Needs the final data map, hosting and vendors | Same as above; must be finished before public launch | Junior drafts, lawyer reviews (legal item 7) |
| **App store submission checklist** | Apple and Google rules change; best written against the current rules | About 2 weeks before the first test build goes to TestFlight or Play internal testing | Tolu, with Junior |
| **Beta cut line (release plan)** | Proposed by Junior (risk R-30); not requested yet | Tolu has a build estimate after choosing the stack | Isaac, Tolu |
| **Monthly cost model** | Needs prices for the chosen map, sign-in, AI and hosting services | The stack and providers are chosen (**arrived 2026-10-15** for the stack; the SMS provider waits for 0009's spike) | Tolu |
| **Device and account policy** (own machine or Windows account, own Git identity, multi-factor sign-in) | Proposed by Junior (risk R-16); not requested yet | Next time a founder works on another's machine, or before the build starts | Isaac |
