"""NOW docs trace check.

Checks the NOW project documents for broken cross-references:
- duplicate requirement IDs (FR-/NFR-/OUT-), risk IDs (R-) and threat IDs (T-);
- requirement IDs cited in the risk register, threat model, test strategy and
  other docs that don't exist in the SRS;
- decision numbers (0001, D0007) with no matching decision file;
- relative Markdown links that don't resolve;
- change-log counts in the SRS and risk register that don't match the tables.

Usage:
  python -I check.py            # full report, exit 1 if errors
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

    return errors, warnings, fr, nfr


def main():
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
        sys.stderr.reconfigure(encoding="utf-8")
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
