# NOW repo: rules for Claude

NOW is Undeify's social map of places, starting in Lagos. This repo holds its decisions, requirements, plans and (later) code. Start with `docs/roadmap.md` ("Start here") and `docs/document-register.md`.

**When Isaac pulls, or anyone asks "what is next":** first show the "Waiting on Isaac" list in `docs/roadmap.md` ("Start here"). It holds the decisions and tasks that block Tolu. Keep it up to date as items clear.

## Hard rules
- **Never commit or push** unless Isaac or Tolu explicitly says so in this conversation. Approving content is not approval to commit. Leave changes in the working tree and report them.
- **Documents may be changed only by Isaac, Tolu, or Claude on their instruction**, through a pull request approved by Isaac or Tolu (`CONTRIBUTING.md`, `.github/CODEOWNERS`).
- **IDs are permanent.** Requirement (FR-/NFR-/OUT-), risk (R-), threat (T-), open-question and decision numbers are never reused or renumbered; dropped items are marked Dropped, not deleted (`docs/requirements/srs.md` §1.4).
- **Proposed is not decided.** A decision or requirement marked Proposed or "Waiting for" is not in force until the named founder accepts it. Never present it as final.
- **No secrets** in files, commits or logs. The secret-scan hook must be installed on every clone (`CONTRIBUTING.md` §5).
- **Privacy rules come first**: the visibility rules in `docs/product/following-and-friends.md`, safety rules in decisions 0002 and 0006, and the threat model. Flag anything that would weaken them.

## How work is done here
- A new decision: `/new-decision` (founders only), using `.claude/skills/new-decision/template.md`.
- After changing any document: the trace check runs automatically (PostToolUse hook); run `python -I .claude/skills/now-trace-check/check.py` for a full report.
- Before a founder locks a change: use the `docs-consistency-reviewer` agent.
- Any code change touching accounts, posts, visibility, uploads, AI search or personal data: use the `now-security-reviewer` agent.
- Undecided questions go in `docs/open-questions.md`; legal items in `docs/legal/legal-action-list.md`.
- Planned documents wait for their trigger (`docs/document-register.md`); remind the founders when one arrives.
- Plain language in every document: short sentences, explain any new term once, dates as YYYY-MM-DD.
