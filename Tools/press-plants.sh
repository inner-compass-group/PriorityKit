#!/bin/bash
# Turns each planted mistake of the press-release rule (H15, ForemostTwoWay) on, one at a time, and checks that a test fails.
# Build first: swift build --build-tests
cd "$(dirname "$0")/.." || exit 2
F='(PressReleaseTests|TaskIntakeTests.MarksTests)'
run() { ${PRESS_SWIFT:-swift} test --skip-build --filter "$F" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
bad=0; out=$(run); echo "$out" | grep -q 'Test run with .* passed' || { echo "none planted: FAIL, tests fail without a mistake"; echo "$out" | grep -E 'error|failed|Expectation' | head -20; exit 1; }
echo "none planted: all pass ($(echo "$out" | grep -oE 'Test run with [0-9]+ tests' | tail -1))"
for p in OLDRELEASE REFILEUNSAID ANYRELEASE ANYDEVICE MOVEDGOES HELDGOES SILENTGOES NEWSENDEROLDRULE OLDLISTSPEAKS LISTSREMEMBER; do
  caught=$(export "OFP_PLANT_$p=1"; run | grep -oE 'Test [A-Za-z0-9_]+\([a-z:]*\)( with [0-9]+ test cases?)? failed' | awk '{print $2}' | sed 's/(.*//' | sort -u | paste -sd' ' -)
  if [ -n "$caught" ]; then echo "$p: caught by $caught"; else echo "$p: NOT CAUGHT"; bad=1; fi
done
exit $bad
