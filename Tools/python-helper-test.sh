#!/bin/bash
# The Python helper's output passes foremost-check (an older-than-code SDK is only a notice), keeps every item, refuses a bad
# list, and its version matches the Swift SDK's. PLANT=1 breaks the checksum to prove the test can fail. Run after `swift build`.
cd "$(dirname "$0")/.." || exit 2
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# The helper claims only a RELEASED SDK: the newest sdk/PriorityKit/v* tag (or, without git, the app's ReleasedSDK).
swiftv=$(git tag -l 'sdk/PriorityKit/v*' 2>/dev/null | sed 's#.*/v##' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)
[ -n "$swiftv" ] || swiftv=$(grep -o 'version = "[0-9.]*"' ../Sources/Exports/ReleasedSDK.swift | grep -o '[0-9.]*[0-9]')
pyv=$(grep -o 'SDK_VERSION = "[0-9.]*"' python/foremost_feed.py | grep -o '[0-9.]*[0-9]')
# A version still being made has no tag yet: then the helper must say what the Swift SDK itself says, and Tools/tag-python-check.sh
# checks the tag once it is there. PLANT_VERSION=1 gives the helper another number, which must fail.
nowv=$(grep -oE 'version = "[0-9]+\.[0-9]+\.[0-9]+"' Sources/PriorityKit/Conformance.swift | grep -oE '[0-9.]+' | head -1)
[ "$PLANT_VERSION" = 1 ] && pyv=0.0.1
if [ -n "$nowv" ] && ! git rev-parse -q --verify "refs/tags/sdk/PriorityKit/v$nowv" >/dev/null 2>&1; then swiftv=$nowv; fi
[ "$swiftv" = "$pyv" ] || { echo "python helper: FAIL version $pyv, Swift SDK $swiftv"; exit 1; }
printf '{"format":"priority-feed-v1","app":"Sample App","written":"2026-12-22T10:00:00-07:00","open":2,"readDoneAt":"2026-12-22T09:00:00-07:00","items":[{"id":"a","title":"First","priority":2},{"id":"b","title":"Second","priority":3}]}' > "$T/Sample App priorities.json"
python3 -I python/foremost_feed.py "$T/Sample App priorities.json" --by Tools/foremost-feed.py || { echo "python helper: FAIL stamp"; exit 1; }
[ "$PLANT" = 1 ] && python3 -I -c "import json,sys;p=sys.argv[1];d=json.load(open(p));d['checksum']='0'*64;open(p,'w').write(json.dumps(d))" "$T/Sample App priorities.json"
.build/debug/foremost-check "$T/Sample App priorities.json" | grep -v "follows\|update available" && { echo "python helper: FAIL check"; exit 1; }
.build/debug/foremost-check "$T/Sample App priorities.json" >/dev/null || { echo "python helper: FAIL check"; exit 1; }
python3 -I -c "import json,sys;d=json.load(open(sys.argv[1]));assert [i['id'] for i in d['items']]==['a','b'] and d['sdk']['route']=='script' and 'done' in d['capabilities']" "$T/Sample App priorities.json" || { echo "python helper: FAIL items"; exit 1; }
printf '{"format":"priority-feed-v1","app":"Sample App","written":"2026-12-22T10:00:00-07:00","open":1,"items":[{"id":"a","title":"","priority":2}]}' > "$T/bad.json"
python3 -I python/foremost_feed.py "$T/bad.json" >/dev/null && { echo "python helper: FAIL stamped a bad list"; exit 1; }
grep -q '"sdk"' "$T/bad.json" && { echo "python helper: FAIL changed a bad list"; exit 1; }
sed 's/"title":""/"title":"First","group":7/' "$T/bad.json" > "$T/group.json"; python3 -I python/foremost_feed.py "$T/group.json" >/dev/null && { echo "python helper: FAIL stamped a group that is a number"; exit 1; }
# The protocol number (F16): the helper's own tests, the same lists through foremost-check, and the planted fault.
FOREMOST_CHECK=.build/debug/foremost-check python3 -I python/test_foremost_feed.py > "$T/own.txt" 2>&1 || { cat "$T/own.txt"; echo "python helper: FAIL its own tests"; exit 1; }
echo "python helper: ok"
