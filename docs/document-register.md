# NOW document register

**Owner:** Isaac. **Status:** Living register, started by Junior on 2026-10-14.

The list of every NOW project document: what it is for, who owns it, where it stands, and, for documents that would be premature today, the event that means it is time to write them. Junior checks this register at the start of NOW sessions and reminds Isaac or Tolu when a trigger arrives.

## Change control (decided by Isaac, 2026-10-14)
- Only **Isaac, Tolu or Junior** (on Isaac's or Tolu's instruction) may change these documents.
- Document changes are committed straight to `main` by Isaac or Tolu, and the other reviews the history after the fact; code goes through a pull request approved by the other founder (CONTRIBUTING.md section 2, Isaac's change of 2026-10-15, agreed by Tolu on 2026-10-16). `.github/CODEOWNERS` names them; GitHub enforces code review once branch protection requiring it is switched on, the day the first code is pushed.
- Junior never commits or pushes to this repo unless Isaac or Tolu explicitly says so.
- Each document carries a status line; a change that alters meaning adds a line to that document's change log.

## Written

| Document | Purpose | Owner | Status |
|---|---|---|---|
| [README](../README.md) | Entry point and reading order | Isaac | Current |
| [roadmap.md](roadmap.md) | Master plan and progress tracker | Isaac | Draft v2 |
| [open-questions.md](open-questions.md) | Undecided questions with owners | Isaac | Living |
| [decisions/](decisions/) | Decision records 0001–0013 | Isaac, Tolu | See each record |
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
| [implementation/](implementation/README.md) | The build plan: who builds what, in what order, how it is reviewed; contracts between the builders; deep plans for foundations, database, backend, map, app, security and release | Isaac | Draft v1 (2026-10-15); Tolu's assignments proposed |
| [legal/legal-action-list.md](legal/legal-action-list.md) | Every legal item | Isaac | Living |
| [legal/privacy-notice.md](legal/privacy-notice.md) | Privacy notice, private beta version (legal item 16); full version before public launch | Isaac | Draft v1, for the lawyer |
| [legal/terms-of-service.md](legal/terms-of-service.md) | Terms of service, private beta version (legal item 17); full version before public launch | Isaac | Draft v1, for the lawyer |
| [legal/dpia.md](legal/dpia.md) | Data protection impact assessment (legal items 7, 20); finished before public launch | Isaac | Draft v1, for the lawyer |
| [engineering/cost-model.md](engineering/cost-model.md) | Monthly cost by stage, SMS, one-off fees | Tolu | Draft v1; real prices after the spikes |

## Planned: not written yet, on purpose

| Document | Why it waits | Trigger: remind when… | Who |
|---|---|---|---|
| **Technical design** (system diagram, components, environments, stack decision records) | Drafted early at Isaac's request: [system architecture](engineering/system-architecture.md), v6, accepted by Isaac and Tolu on 2026-10-15 except backups in a separate AWS account (E16) | Tolu chooses the tech stack (**arrived 2026-10-15:** decision 0008 accepted; the system architecture accepted by Isaac the same day) | Tolu writes; Junior drafts on request |
| **App store submission checklist** | Apple and Google rules change; best written against the current rules | About 2 weeks before the first test build goes to TestFlight or Play internal testing | Tolu, with Junior |
| **Beta cut line (release plan)** | Proposed by Junior (risk R-30); not requested yet | Tolu has a build estimate after choosing the stack (**arrived 2026-10-15:** the [implementation plan](implementation/plan.md) §10 estimates about 510 ideal working days to the beta; cut after M1, OPS-23) | Isaac, Tolu |
| **Device and account policy** (own machine or Windows account, own Git identity, multi-factor sign-in) | Proposed by Junior (risk R-16); not requested yet | Next time a founder works on another's machine, or before the build starts | Isaac |
