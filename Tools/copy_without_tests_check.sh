#!/bin/zsh
# SDK 1.12.2.
# Copies the kit the way apps do (Package.swift and Sources, no Tests) and checks SwiftPM accepts it. Plant: COPY_CHECK_PLANT=1 forces the test target on; must fail.
K="${0:A:h:h}"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
rsync -a --exclude Tests --exclude .build --exclude python "$K/" "$T/"
[[ "$COPY_CHECK_PLANT" == 1 ]] && sed -i '' 's/(hasTests ? \[/(true ? [/' "$T/Package.swift"
cd "$T" && out=$(/opt/homebrew/bin/timeout 300 swift package describe 2>&1); rc=$?
if (( rc != 0 )) || print -r -- "$out" | grep -q "Name: PriorityKitTests"; then print "FAIL: a copy without Tests is refused or still declares PriorityKitTests"; print -r -- "$out" | grep error | head -2; exit 1; fi
print "ok: a copy without Tests builds its manifest and declares no test target"
