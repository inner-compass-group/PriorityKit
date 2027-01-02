#!/bin/zsh
# Going back one version loses nothing (release rule 6). An app on the NEW kit takes made-up tasks with every part, then runs on the OLD kit,
# then on the NEW one again, on the same saved book. Pass: every task is there exactly once after each step, none that was not there appears,
# and each task's parts, read by the NEW kit, are the same before and after the OLD kit had the book (the new words it does not know too).
# Usage, from a checkout that has both refs: Tools/back-one-version.sh OLD-REF NEW-REF     Made-up tasks only, in a temporary folder.
# PLANT=1 takes one task out of the book while the OLD kit has it, so the check is seen to fail.
OLD="$1" NEW="$2"; [ -n "$NEW" ] || { echo "usage: back-one-version.sh OLD-REF NEW-REF"; exit 2; }
cd "${0:A:h}/../.." || exit 2
TO=/opt/homebrew/bin/timeout; [ -x $TO ] || TO=/opt/homebrew/bin/gtimeout; [ -x $TO ] || { echo "no timeout tool"; exit 3; }
T=$(mktemp -d /tmp/sdkback.XXXXXX); trap 'rm -rf "$T"' EXIT
for v in old new; do
  ref="$OLD"; [ $v = new ] && ref="$NEW"
  mkdir -p "$T/$v" "$T/app-$v/Sources/back"; git archive "$ref" PriorityKit | tar -x -C "$T/$v" || { echo "no $ref"; exit 1; }
  rm -rf "$T/$v/PriorityKit/Tests"
  cat > "$T/app-$v/Package.swift" <<PKG
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "back", platforms: [.macOS(.v14)],
  dependencies: [.package(path: "$T/$v/PriorityKit")],
  targets: [.executableTarget(name: "back", dependencies: [.product(name: "TaskIntake", package: "PriorityKit"), .product(name: "PriorityKit", package: "PriorityKit")])])
PKG
  cat > "$T/app-$v/Sources/back/main.swift" <<'SW'
import Foundation
import PriorityKit
import TaskIntake
let a = CommandLine.arguments
let store = IntakeFileStore(file: URL(fileURLWithPath: a[3]))
switch a[1] {
case "round":   // round <shared> <book> <seconds since 1970>
    let shared = URL(fileURLWithPath: a[2])
    let r = IntakeRound.run(app: "Back", shared: shared, receipts: shared.appendingPathComponent("Back"), store: store,
                            shows: [.note, .links, .flagged, .priority, .due, .start, .planned, .minutes, .repeats, .tags],
                            now: Date(timeIntervalSince1970: Double(a[4])!), make: { _, _ in })
    print("round: taken \(r.taken) held \(r.held) dropped \(r.dropped) left \(r.left) stopped \(r.stopped.map { "\($0)" } ?? "no")")
    if r.stopped != nil { exit(1) }
case "show":    // show - <book>: one line for each task, its id and every part as this kit saves it
    guard case .book(let b) = try store.load() else { print("no book"); exit(1) }
    let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; e.dateEncodingStrategy = .iso8601
    for r in b.records.sorted(by: { $0.id < $1.id }) { print(r.id + "\t" + String(data: try e.encode(r.item), encoding: .utf8)!) }
    print("#\tgivenBack \(b.givenBack.count) refused \(b.refused.count) letGo \(b.letGo.count)")
default: exit(2)
}
SW
  ( cd "$T/app-$v" && $TO -k 10 800 swift build -q 2>&1 | grep -E "error" | head -8 )
  [ -x "$T/app-$v/.build/debug/back" ] || { echo "step 0: the $v app did not build"; exit 1; }
done
S="$T/shared"; L="$S/D1/Task Manager"; mkdir -p "$L" "$S/Back"; B="$T/book.json"
cat > "$L/For Back.json" <<'J'
{"format": "omnifocus-handoff-v1", "app": "Back", "written": "2027-01-01T12:00:00Z", "count": 4, "kit": "1.19.0",
 "items": [
  {"id": "h1", "name": "Made-up task moved whole", "note": "Two lines\nof made-up note", "links": ["https://example.com/a"], "omnifocus": "omnifocus:///task/h1",
   "flagged": true, "priority": 2, "priorityFrom": "title", "movedAt": "2027-01-01T11:00:00Z", "due": "2027-01-05T17:00:00Z", "start": "2027-01-02T09:00:00Z",
   "planned": "2027-01-03T09:00:00Z", "minutes": 25, "tags": ["made-up"], "project": "Made-up project", "folders": ["One", "Two"],
   "reminders": [{"minutesFromDue": -30}], "steps": [{"id": "h1s1", "name": "A made-up step", "place": 0}],
   "added": "2026-12-20T09:00:00Z", "changed": "2026-12-30T09:00:00Z"},
  {"id": "h2", "name": "Made-up plain task"},
  {"id": "h3", "name": "Made-up task with a file", "movedAt": "2027-01-01T11:30:00Z", "note": "See the picture",
   "files": [{"name": "picture.png", "bytes": 12, "sha256": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "noteAt": [3]}]},
  {"id": "h4", "name": "Made-up repeating task with a word from the future", "repeats": "FREQ=WEEKLY", "repeatFrom": "dates", "due": "2027-01-08T17:00:00Z",
   "wordFromTheFuture": {"kept": [1, 2, 3]}}],
 "moved": [{"id": "h9", "at": "2026-12-27T08:00:00Z"}]}
J
new="$T/app-new/.build/debug/back"; old="$T/app-old/.build/debug/back"
ids() { grep -v '^#' "$1" | cut -f1 | paste -sd, -; }
step() { # name, binary, seconds: a round, then the book as that kit reads it
  "$2" round "$S" "$B" "$3" > "$T/$1.round" 2>&1 || { echo "$1: the round stopped: $(tail -2 "$T/$1.round" | paste -sd' ' -)"; exit 1; }
  "$2" show - "$B" > "$T/$1.show" 2>&1 || { echo "$1: the book does not open: $(tail -2 "$T/$1.show" | paste -sd' ' -)"; exit 1; }
  local got; got=$(ids "$T/$1.show"); [ "$got" = "h1,h2,h3,h4" ] || { echo "$1: the tasks are now: $got (wanted h1,h2,h3,h4, each once)"; exit 1; }
  echo "$1: $(cat "$T/$1.round"); tasks $got"
}
step "1 new kit takes them" "$new" 1798804800
"$new" show - "$B" > "$T/before.show" || exit 1
step "2 back on the old kit" "$old" 1798808400
[ "$PLANT" = 1 ] && python3 -I - "$B" <<'PY'
import json, sys
p = sys.argv[1]; b = json.load(open(p)); b["records"] = [r for r in b["records"] if r.get("item", {}).get("id") != "h4" and r.get("id") != "h4"]; json.dump(b, open(p, "w"))
PY
"$old" show - "$B" > "$T/mid.show" 2>&1; [ "$(ids "$T/mid.show")" = "h1,h2,h3,h4" ] || { echo "2: after the old kit the tasks are: $(ids "$T/mid.show")"; exit 1; }
"$new" show - "$B" > "$T/after.show" || { echo "3: the new kit can not open the book the old kit saved"; exit 1; }
cmp -s "$T/before.show" "$T/after.show" || { echo "3: a part changed while the old kit had the book:"; diff "$T/before.show" "$T/after.show" | cut -c1-400 | head -8; exit 1; }
step "3 forward again on the new kit" "$new" 1798812000
"$new" show - "$B" > "$T/last.show" || exit 1
cmp -s "$T/before.show" "$T/last.show" || { echo "3: a part changed after going forward again:"; diff "$T/before.show" "$T/last.show" | cut -c1-400 | head -8; exit 1; }
step "4 and back once more" "$old" 1798815600
echo "BACK ok: $OLD opens what $NEW saved, and $NEW what $OLD saved; 4 tasks, each once, every part the same"
