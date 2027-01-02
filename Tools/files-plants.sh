#!/bin/bash
# Turns on each of the ten planted mistakes, one at a time, and checks that a test fails. Start it in the PriorityKit folder, after: swift build --build-tests
# On Linux set SWIFT_TEST to the stand-ins' script with the word test after it.
run() { ${SWIFT_TEST:-swift test} --skip-build --filter 'HandedFiles|FilesTests' 2>&1 | sed $'s/\x1b\\[[0-9;]*m//g'; }
bad=0; run | grep -q 'Test run with .* passed' || { echo "none planted: a test fails without any mistake"; exit 1; }
echo "none planted: all pass"
for p in LEFTOUTGOES ANYFILENAME NOREADBACK REMOVESBYNAME FILESUNPROVEN ANYPROOF WRITESOVER KEEPSHALF FILESSILENT PLACELOST; do
  caught=$(export "OFP_PLANT_$p=1"; run | grep -oE 'Test [A-Za-z0-9_]+\([a-z_:]*\) failed' | awk '{print $2}' | sed 's/(.*//' | sort -u | paste -sd' ' -)
  if [ -n "$caught" ]; then echo "$p: caught by $caught"; else echo "$p: NOT CAUGHT"; bad=1; fi
done
exit $bad
