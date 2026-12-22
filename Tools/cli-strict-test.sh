#!/bin/bash
# An older SDK that still follows the spec passes foremost-check (a notice), and fails only with --strict.
# Run after `swift build`. PLANT=1 swaps the expectations to prove the test can fail.
cd "$(dirname "$0")/.." || exit 2
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
printf '{"format":"priority-feed-v1","app":"X","written":"2026-12-22T10:00:00-07:00","open":0,"items":[],"sdk":{"name":"PriorityKit","version":"1.6.0"}}' > "$T/f.json"
want_plain=0 want_strict=1; [ "$PLANT" = 1 ] && want_plain=1
.build/debug/foremost-check "$T/f.json" >/dev/null; a=$?
.build/debug/foremost-check --strict "$T/f.json" >/dev/null; b=$?
[ $a = $want_plain ] && [ $b = $want_strict ] && { echo "cli strict: ok"; exit 0; }
echo "cli strict: FAIL (plain exit $a, strict exit $b)"; exit 1
