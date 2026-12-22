#!/bin/bash
# Fails on secrets or personal details in the tree: gitleaks, plus a generic check (home folder paths, email addresses).
# PRIVATE_WORDS_FILE=<file outside this repo> adds your own extended-regex word list (one pattern line) to the check.
# PRIVATE_SCAN_PLANT=1 plants a home folder path to prove the check catches it.
cd "$(dirname "$0")/.." || exit 2
W='/Users/[A-Za-z]|/home/[A-Za-z]|[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
[ -n "$PRIVATE_WORDS_FILE" ] && W="$W|$(tr -d '\n' < "$PRIVATE_WORDS_FILE")"
if [ -n "$PRIVATE_SCAN_PLANT" ]; then echo "planted: /Users/someone/x" > .plant.txt; trap 'rm -f .plant.txt' EXIT; fi
hits=$(grep -rnIE "$W" --exclude-dir=.git --exclude-dir=.build --exclude=private-scan.sh . | grep -v 'noreply@' || true)
bad=0
if [ -n "$hits" ]; then echo "$hits"; echo "private-scan: found"; bad=1; fi
if command -v gitleaks >/dev/null; then gitleaks detect --no-git --source . --redact --no-banner --log-level error || { echo "private-scan: gitleaks found a secret"; bad=1; }
else echo "private-scan: gitleaks not installed; generic check only"; fi
[ $bad = 0 ] && echo "private-scan: ok"
exit $bad
