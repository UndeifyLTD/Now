"""NOW docs trace check.

Checks the NOW project documents for broken cross-references:
- duplicate requirement IDs (FR-/NFR-/OUT-), risk IDs (R-) and threat IDs (T-);
- requirement IDs cited in the risk register, threat model, test strategy and
  other docs that don't exist in the SRS;
- decision numbers (0001, D0007) with no matching decision file;
- relative Markdown links that don't resolve;
- change-log counts in the SRS and risk register that don't match the tables;
- the implementation plan (docs/implementation): task IDs unique, every
  dependency exists, owners and reviewers valid and different, no dependency
  on a later milestone, no dependency loops, and every Must or Should beta
  requirement delivered by at least one task.

Usage:
  python -I check.py            # full report, exit 1 if errors
  python -I check.py --load     # print the plan's load table (ideal days)
  python -I check.py --hook     # PostToolUse hook: reads the tool payload on
                                # stdin, runs only for NOW docs, stays silent
                                # when clean, exits 2 with the problems if not
Standard library only.
"""
import io
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
SRS = os.path.join(ROOT, "docs", "requirements", "srs.md")
RISKS = os.path.join(ROOT, "docs", "requirements", "risk-register.md")
THREATS = os.path.join(ROOT, "docs", "security", "threat-model.md")
DECISIONS = os.path.join(ROOT, "docs", "decisions")

REQ_ROW = re.compile(r"^\| ((?:FR|NFR)-[A-Z]+-\d+|OUT-\d+) \|", re.M)
REQ_REF = re.compile(r"\b((?:FR|NFR)-[A-Z]+-)(\d+)(?: to (\d+))?")
RISK_ROW = re.compile(r"^\| (R-\d+) \|", re.M)
THREAT_ROW = re.compile(r"^\| (T-\d+) \|", re.M)
DECISION_REF = re.compile(r"\b(?:D|decision |decisions? )?(00\d\d)\b")
LINK = re.compile(r"\]\(([^)#\s]+)(?:#[^)]*)?\)")


def read(path):
    with io.open(path, encoding="utf-8") as f:
        return f.read()


def md_files():
    out = [os.path.join(ROOT, n) for n in os.listdir(ROOT) if n.lower().endswith(".md")]
    for base, dirs, files in os.walk(os.path.join(ROOT, "docs")):
        if "external" in base.replace("\\", "/").split("/"):
            continue  # filed third-party material, not ours to check
        out += [os.path.join(base, n) for n in files if n.lower().endswith(".md")]
    return out


def rel(path):
    return os.path.relpath(path, ROOT).replace("\\", "/")


def run():
    errors, warnings = [], []

    srs = read(SRS)
    req_ids = REQ_ROW.findall(srs)
    seen = set()
    for rid in req_ids:
        if rid in seen:
            errors.append("SRS: duplicate requirement ID %s" % rid)
        seen.add(rid)

    for path, row in ((RISKS, RISK_ROW), (THREATS, THREAT_ROW)):
        if not os.path.exists(path):
            continue
        ids = row.findall(read(path))
        dup = {i for i in ids if ids.count(i) > 1}
        for i in sorted(dup):
            errors.append("%s: duplicate ID %s" % (rel(path), i))

    decisions = {m.group(1) for m in (re.match(r"(\d{4})-", n) for n in os.listdir(DECISIONS)) if m}

    for path in md_files():
        text = read(path)
        name = rel(path)
        # requirement references (skip the SRS's own table rows)
        for m in REQ_REF.finditer(text):
            prefix, start, end = m.group(1), int(m.group(2)), m.group(3)
            nums = range(start, int(end) + 1) if end else [start]
            for n in nums:
                rid = "%s%02d" % (prefix, n)
                if rid not in seen:
                    errors.append("%s: cites %s, which is not in the SRS" % (name, rid))
        # decision references
        for m in re.finditer(r"\b(?:D(00\d\d)|(?:decision|decisions|Decision) (00\d\d))\b", text):
            num = m.group(1) or m.group(2)
            if num not in decisions:
                errors.append("%s: cites decision %s, which has no file in docs/decisions" % (name, num))
        # relative links
        for m in LINK.finditer(text):
            target = m.group(1)
            if re.match(r"^[a-z]+:", target):
                continue
            full = os.path.normpath(os.path.join(os.path.dirname(path), target))
            if not os.path.exists(full):
                errors.append("%s: broken link %s" % (name, target))

    # change-log counts
    fr = len([i for i in req_ids if i.startswith("FR-")])
    nfr = len([i for i in req_ids if i.startswith("NFR-")])
    m = re.search(r"Now (\d+) functional and (\d+) non-functional", srs)
    if m and (int(m.group(1)), int(m.group(2))) != (fr, nfr):
        warnings.append("SRS change log says %s functional and %s non-functional; the tables have %d and %d"
                        % (m.group(1), m.group(2), fr, nfr))
    if os.path.exists(RISKS):
        rtext = read(RISKS)
        rows = RISK_ROW.findall(rtext)
        m = re.search(r"Now (\d+) risks", rtext)
        if m and int(m.group(1)) != len(rows):
            warnings.append("Risk register change log says %s risks; the table has %d" % (m.group(1), len(rows)))
        for line in rtext.split("\n"):
            r = re.match(r"\| (R-\d+) \|", line)
            if r and line.count(" | ") != 10:
                errors.append("risk-register.md: %s row has the wrong number of columns" % r.group(1))

    plan_errors, plan_warnings = check_plan(srs)
    errors += plan_errors
    warnings += plan_warnings

    return errors, warnings, fr, nfr


PLAN = os.path.join(ROOT, "docs", "implementation")
TASK_ROW = re.compile(r"^\| ([A-Z]{2,3}-\d{2}) \|.*$", re.M)
TASK_ID = re.compile(r"\b[A-Z]{2,3}-\d{2}\b")
PEOPLE = {"Isaac", "Tolu", "Both"}
MILESTONES = {"M0": 0, "M1": 1, "M2": 2, "M3": 3, "M4": 4, "Later": 5}
SIZES = {"S": 1.0, "M": 2.5, "L": 4.5}
GATES = {"Code", "Code + Security", "Docs", "—"}
STATUSES = {"⬜", "🔄", "🟡", "⛔", "✅", "⏸️"}


def plan_tasks():
    """Every task row in docs/implementation as (file, cells)."""
    rows = []
    if not os.path.isdir(PLAN):
        return rows
    for base, dirs, files in os.walk(PLAN):
        for n in sorted(files):
            if n.lower().endswith(".md"):
                path = os.path.join(base, n)
                for m in TASK_ROW.finditer(read(path)):
                    cells = [c.strip() for c in m.group(0).split("|")[1:-1]]
                    rows.append((rel(path), cells))
    return rows


def check_plan(srs):
    errors, warnings = [], []
    rows = plan_tasks()
    if not rows:
        return errors, warnings
    tasks = {}
    for name, cells in rows:
        tid = cells[0]
        if len(cells) != 10:
            errors.append("%s: task %s has %d columns, not 10" % (name, tid, len(cells)))
            continue
        if tid in tasks:
            errors.append("%s: duplicate task ID %s (also in %s)" % (name, tid, tasks[tid]["file"]))
            continue
        _, _, owner, reviewer, deps, delivers, mile, size, gate, status = cells
        tasks[tid] = {"file": name, "owner": owner, "reviewer": reviewer, "mile": mile, "size": size,
                      "status": status, "deps": [] if deps == "—" else TASK_ID.findall(deps),
                      "delivers": delivers}
        if owner not in PEOPLE or reviewer not in PEOPLE:
            errors.append("%s: %s owner or reviewer is not Isaac, Tolu or Both" % (name, tid))
        elif (owner == "Both") != (reviewer == "Both") or (owner != "Both" and owner == reviewer):
            errors.append("%s: %s must be reviewed by the other founder" % (name, tid))
        if mile not in MILESTONES:
            errors.append("%s: %s milestone %r is not M0 to M4 or Later" % (name, tid, mile))
        if size not in SIZES:
            errors.append("%s: %s size %r is not S, M or L" % (name, tid, size))
        if gate not in GATES:
            errors.append("%s: %s gate %r is not Code, Code + Security, Docs or —" % (name, tid, gate))
        if status not in STATUSES:
            errors.append("%s: %s status %r is not a status mark" % (name, tid, status))

    for tid, t in tasks.items():
        for d in t["deps"]:
            if d not in tasks:
                errors.append("%s: %s depends on %s, which is not a task" % (t["file"], tid, d))
            elif MILESTONES.get(tasks[d]["mile"], 9) > MILESTONES.get(t["mile"], 9):
                warnings.append("%s: %s (%s) depends on %s, which is in a later milestone (%s)"
                                % (t["file"], tid, t["mile"], d, tasks[d]["mile"]))

    # dependency loops
    state = {}

    def visit(tid, path):
        state[tid] = 1
        for d in tasks[tid]["deps"]:
            if d not in tasks:
                continue
            if state.get(d) == 1:
                errors.append("plan: dependency loop %s" % " -> ".join(path + [d]))
            elif not state.get(d):
                visit(d, path + [d])
        state[tid] = 2

    for tid in tasks:
        if not state.get(tid):
            visit(tid, [tid])

    # every Must or Should beta requirement is delivered by a task
    delivered = set()
    for t in tasks.values():
        if t["mile"] == "Later":
            continue  # work after the beta doesn't deliver a beta requirement
        for m in REQ_REF.finditer(t["delivers"]):
            prefix, start, end = m.group(1), int(m.group(2)), m.group(3)
            for n in (range(start, int(end) + 1) if end else [start]):
                delivered.add("%s%02d" % (prefix, n))
    for line in srs.split("\n"):
        m = re.match(r"^\| ((?:FR|NFR)-[A-Z]+-\d+) \|", line)
        if not m:
            continue
        cells = [c.strip() for c in line.split("|")[1:-1]]
        if len(cells) < 6:
            continue
        priority, release, status = cells[2], cells[3], cells[-1]
        if release == "Beta" and priority in ("Must", "Should") and not status.startswith("Dropped") \
                and m.group(1) not in delivered:
            warnings.append("plan: %s (%s, Beta) is not delivered by any task" % (m.group(1), priority))
    return errors, warnings


def load_table():
    """Ideal days per owner and milestone; a joint task counts half for each."""
    days = {}
    for name, cells in plan_tasks():
        if len(cells) != 10 or cells[7] not in SIZES or cells[6] not in MILESTONES:
            continue
        owner, mile, size = cells[2], cells[6], SIZES[cells[7]]
        for person, share in (([("Isaac", 0.5), ("Tolu", 0.5)]) if owner == "Both" else [(owner, 1.0)]):
            days[(person, mile)] = days.get((person, mile), 0) + size * share
    order = ["M0", "M1", "M2", "M3", "M4", "Later"]
    out = ["| Owner | " + " | ".join(order) + " | Total to the beta (M0–M4) |",
           "|---|" + "---|" * (len(order) + 1)]
    for person in ("Isaac", "Tolu"):
        vals = [days.get((person, m), 0) for m in order]
        out.append("| %s | %s | **%g** |" % (person, " | ".join("%g" % v for v in vals), sum(vals[:5])))
    return "\n".join(out)


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
        sys.stderr.reconfigure(encoding="utf-8")
    if "--load" in sys.argv:
        print(load_table())
        return 0
    hook = "--hook" in sys.argv
    if hook:
        try:
            payload = json.load(sys.stdin)
        except ValueError:
            return 0
        fp = (payload.get("tool_input") or {}).get("file_path") or ""
        fp = os.path.abspath(fp).replace("\\", "/").lower()
        root = ROOT.replace("\\", "/").lower()
        if not (fp.startswith(root + "/") and fp.endswith(".md")):
            return 0
    errors, warnings, fr, nfr = run()
    if hook:
        if not errors and not warnings:
            return 0
        sys.stderr.write("NOW trace check found problems in the docs:\n")
        for e in errors + warnings:
            sys.stderr.write("- %s\n" % e)
        return 2
    print("NOW trace check: %d functional, %d non-functional requirements" % (fr, nfr))
    for e in errors:
        print("ERROR   %s" % e)
    for w in warnings:
        print("WARNING %s" % w)
    if not errors and not warnings:
        print("All references, links and counts check out.")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
