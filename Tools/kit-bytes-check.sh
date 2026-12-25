#!/bin/bash
# The Python helper is byte-for-byte the newest released tag's copy, or it carries a version above that tag. Unreleased changes wait on a branch until
# Monday's tag. PLANT=1 adds a line to a scratch copy to prove the check fails.
cd "$(dirname "$0")/.." || exit 2
tag=$(git tag -l 'sdk/PriorityKit/v*' | sed 's#.*/v##' | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)
[ -n "$tag" ] || { [ "$PLANT" = 1 ] && { echo "kit bytes: plant (no tag)"; exit 1; }; echo "kit bytes: no tag here (a copied kit or a clone without tags), skipped"; exit 0; }
f=python/foremost_feed.py; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; cp "$f" "$T/now.py"
# The plant is an edited copy that still carries the tag's version, whatever version the helper says now.
[ "$PLANT" = 1 ] && { echo "# planted edit" >> "$T/now.py"; sed -i '' "s/^SDK_VERSION = \"[0-9.]*\"/SDK_VERSION = \"$tag\"/" "$T/now.py"; }
git show "sdk/PriorityKit/v$tag:PriorityKit/$f" > "$T/tag.py" 2>/dev/null || { echo "kit bytes: FAIL no $f in v$tag"; exit 1; }
cmp -s "$T/now.py" "$T/tag.py" && { echo "kit bytes: ok (same as v$tag)"; exit 0; }
v=$(grep -o 'SDK_VERSION = "[0-9.]*"' "$T/now.py" | grep -o '[0-9][0-9.]*[0-9]')
[ "$(printf '%s\n%s\n' "$tag" "$v" | sort -t. -k1,1n -k2,2n -k3,3n | tail -1)" = "$v" ] && [ "$v" != "$tag" ] && { echo "kit bytes: ok ($v above v$tag)"; exit 0; }
echo "kit bytes: FAIL $f differs from v$tag but still says $v; keep the change on a branch until the tag, or raise the version"; exit 1
