---
name: new-decision
description: Start a new numbered NOW decision record from the template and wire it into the README, roadmap, open questions and document register. Use only when Isaac or Tolu asks for a new decision.
disable-model-invocation: true
argument-hint: "<short title> (who proposes it)"
---

# New NOW decision record

Only Isaac or Tolu starts a decision. If the request doesn't say who proposes it, ask.

## Steps
1. Find the next number: the highest `NNNN-*.md` in `docs/decisions/`, plus one. Never reuse a number.
2. Create `docs/decisions/NNNN-<short-kebab-title>.md` from [template.md](template.md). Fill in what the conversation has settled; leave the rest as clearly marked questions, never invented content.
3. Status line: `Proposed by <Isaac|Tolu> on <YYYY-MM-DD>, with Junior. Waiting for <the other founder> to accept or challenge it.` Check the date with the system first.
4. If it answers an open question, update that entry in `docs/open-questions.md` (point to the record; delete the question only once both founders accept).
5. If it changes an earlier decision, add a short "Amended by NNNN" note at the top of that record. Never rewrite the earlier record's history.
6. If it adds or changes requirements, add or edit rows in `docs/requirements/srs.md` (Status **Proposed**, Source `DNNNN`) and add a change-log line.
7. Add it to the reading list in `README.md`, the progress tracker in `docs/roadmap.md` (status 🟡), and the decision count in `docs/document-register.md`.
8. Run `python -I .claude/skills/now-trace-check/check.py` and fix anything it reports.
9. Do not commit or push. Report the files changed and wait for Isaac's or Tolu's explicit instruction.
