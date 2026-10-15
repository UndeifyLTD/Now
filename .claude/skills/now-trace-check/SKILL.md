---
name: now-trace-check
description: Check the NOW project docs for broken cross-references after any docs change - requirement IDs (FR-/NFR-) cited in the risk register, threat model and other docs, duplicate requirement/risk/threat IDs, decision numbers with no file, broken relative links, and change-log counts that don't match the tables; and the implementation plan's task IDs, dependencies, owners, milestones and requirement coverage.
---

# NOW trace check

Run the bundled script from the repo root:

```
python -I .claude/skills/now-trace-check/check.py
```

- Exit 0 with "All references, links and counts check out" means clean.
- `ERROR` lines are broken references or duplicate IDs: fix them before the change is reviewed.
- `WARNING` lines are change-log counts that no longer match the tables (update the change-log line), a plan task that depends on one in a later milestone, or a Must or Should beta requirement that no task delivers.
- `--load` prints the implementation plan's load table (ideal days per owner and milestone) for `docs/implementation/plan.md` §10.

The same script runs automatically after every Edit or Write in this repo (`.claude/settings.json`, PostToolUse hook, `--hook` mode). It stays silent when everything is clean and only reports problems; it never blocks an edit.

When you fix a problem, keep the ID rules in `docs/requirements/srs.md` section 1.4: IDs are never reused or renumbered, and dropped rows are marked Dropped, not deleted.
