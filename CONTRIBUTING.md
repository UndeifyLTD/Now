# Contributing to NOW

**Owner:** Tolu. **Status:** Draft v1 by Junior, 2026-10-14. **Change control:** Isaac, Tolu or Junior only, via an approved pull request ([document register](docs/document-register.md)).

The rules for how work gets into this repo. They apply to the founders, to any helper, and to every AI assistant, including Junior.

## 1. Who may change what
- **Documents in `docs/` and this file:** only Isaac, Tolu, or Junior on Isaac's or Tolu's instruction.
- **Code:** Isaac, Tolu, and helpers they add. Every change is reviewed (section 3).
- **Junior** prepares changes and may open pull requests when asked, but never commits, pushes or merges in this repo unless Isaac or Tolu explicitly says so in that conversation. Section 2 does not change this.

## 2. Branches
Changed by Isaac on 2026-10-15 to match how the founders work; agreed by Tolu on 2026-10-16.
- **`main` is never force-pushed or deleted.** Branch protection on GitHub enforces this, so history can't be rewritten.
- **Documents** (`docs/`, `README.md`, this file, `CLAUDE.md`, `.claude/`, `.github/`): Isaac and Tolu may commit straight to `main`. The commit message says what changed and whose decision or instruction it records. The other founder reviews after the fact by reading `main`'s history; anything they disagree with is fixed in a new commit, never by rewriting history. Proposed is still not decided: a decision is in force only when its named founder accepts it.
- **Code** (everything else, once code exists): short-lived branches (`feature/<what>`, `fix/<what>`), merged into `main` only through a pull request approved by the other founder (section 3).
- **Trigger:** the day the first code is pushed, Isaac switches on branch protection for `main` that requires a pull request and code-owner review. Junior reminds the founders when that day comes.

## 3. Pull requests and review (code)
- Every pull request needs approval from Isaac or Tolu, and not from its own author. **This includes Dependabot's pull requests**: a dependency or CI update is a code change (added by Tolu after the FND-06 review; accepted by Isaac on 2026-10-17).
- The shared UndeifyIT account never merges or approves anything (SR-013).
- `.github/CODEOWNERS` lists them; GitHub enforces it once branch protection requires code-owner review.
- A pull request says what changed, why, which requirement IDs it touches (for example `FR-POST-07`), and how it was tested.
- The reviewer checks the security points in section 6 for anything touching accounts, posts, visibility, uploads, payments or personal data.

## 4. Commits
- Small and focused; one logical change each.
- Message: what changed and why, with requirement IDs where relevant (for example `FR-AUD-04: revoke list access on friend removal`).
- **Each person commits as themselves**, from their own machine or Windows account, with their own Git name and email. Never commit under someone else's identity (risk R-16).
- Multi-factor sign-in on GitHub for everyone with access.

## 5. Secrets
- No passwords, API keys, tokens or `.env` files in the repo, ever. They live in the password manager and the hosting platform's secret store; the repo only says where.
- Install the secret-scan hook on every clone before your first commit:
  `powershell -ExecutionPolicy Bypass -File "$HOME\Undeify\08 - Resources\Onboarding\kit\repo-guard.ps1" -Repo <path to your clone>`
- If a secret is ever committed or pushed, treat it as leaked: rotate it first, then clean up, and follow the [incident runbook](docs/operations/incident-runbook.md).

## 6. Security checklist for reviews
- Is every read and write checked on the server against the viewer's permissions (NFR-SEC-01)?
- Could this show a friends-only, list, picked or Only-me post, or a member's identity, to the wrong person? Is there an access-control test for it?
- Does it accept a file, link or text from a member? Then it is validated, size-limited and treated as data (NFR-SEC-05, NFR-SEC-11, NFR-SEC-15).
- Does it touch personal data? Then the [data map](docs/engineering/data-model.md) is updated in the same pull request.
- Does it add a dependency? Pinned version, maintained project, licence checked.
- Does it log anything? No post content, no personal details, no tokens.

## 7. Definition of done
A change is done when:
1. The code is reviewed and merged through a pull request.
2. Tests pass, including the access-control suite ([test strategy](docs/engineering/test-strategy.md)).
3. The SRS rows it touches are updated (Built, then Verified once a test proves them).
4. The data map, threat model or risk register is updated if the change affects them.
5. Nothing new is left at High risk without an owner and a mitigation.

## 8. Environments and data
- Separate development, test and live environments (names set in the technical design).
- Never use real members' data in development or test.
- App store builds are made only from `main`.

## 9. Decisions and documents
- A decision goes in `docs/decisions/` as a numbered record, with options, the reason and who decided.
- Undecided questions go in `docs/open-questions.md`.
- The [document register](docs/document-register.md) lists every document and when the planned ones are due.
