#!/bin/bash
# Turns each planted mistake of TaskIntake on, one at a time, and checks that a test fails. Build first: swift build --build-tests
# "random" as the first word also runs the random orders with each, which takes minutes.
cd "$(dirname "$0")/.." || exit 2
F='TaskIntakeTests.(MergeTests|RoundTests|StoreTests|DetailsTests|EveryPartTests|DecideTests|MarksTests|NextTurnTests|FilesTests)'; [ "$1" = random ] && F='TaskIntakeTests.RandomOrderTests'
run() { ${INTAKE_SWIFT:-swift} test --skip-build --filter "$F" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
bad=0; out=$(run); echo "$out" | grep -q 'Test run with .* passed' || { echo "none planted: FAIL, tests fail without a mistake"; exit 1; }
echo "none planted: all pass"
for p in SAYSSAVED EMPTYBOOK TITLEWIPES OLDPRESS DROPSMOVED NOLISTCLEARS KEEPSALL TAKESTWICE BACKAFTERMOVE EXTRASLOST HALFSAVE UNKNOWNLOST NEWPARTSLOST NOSTEPNAMES STALEPARTS NAMESUNDECIDED NOWAIT ASKSALWAYS DECIDESINTIME UNSUREISYES SILENTCOUNTS ANYMARK PARTIALLEAVES DONEBYID OLDLISTOPENS ANYDATEOPENS DEVICESDISAGREE FILESPROMISED TAKESFILESALWAYS OLDPROOF ONLYGOES EDITEDGOES; do
  caught=$(export "OFP_PLANT_INTAKE_$p=1"; run | grep -oE 'Test [A-Za-z0-9_]+\([a-z:]*\)( with [0-9]+ test cases?)? failed' | awk '{print $2}' | sed 's/(.*//' | sort -u | paste -sd' ' -)
  if [ -n "$caught" ]; then echo "$p: caught by $caught"; else echo "$p: NOT CAUGHT"; bad=1; fi
done
exit $bad
