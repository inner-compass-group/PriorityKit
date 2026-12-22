#!/usr/bin/env python3
"""Every rule in SPEC.md (F1, D3, C2, L1, G4 ...) has a test naming it. --plant adds a rule with no test and must fail."""
import glob, os, re, sys
here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
spec = open(os.path.join(here, "SPEC.md")).read()
if "--plant" in sys.argv: spec += "\n* **Z9.** a planted rule\n"
rules = sorted(set(m.group(1) for m in re.finditer(r"\*\*([A-Z]\d+)\.(\*\*)? ?(\(?)", spec) if not m.group(3)))  # "(... duty ...)" rules are tested by that side
tests = "".join(open(f).read() for f in glob.glob(os.path.join(here, "Tests", "**", "*.swift"), recursive=True))
missing = [r for r in rules if not re.search(r"\b" + r + r"\b", tests)]
print(f"spec rules: {len(rules)}, untested: {', '.join(missing) or 'none'}"); sys.exit(1 if missing else 0)
