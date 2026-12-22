#!/usr/bin/env python3
"""The Python helper reads the task manager's requests and answers them by the same rules as PriorityKit.answer. Made-up items only. Usage: python-changes-test.py [path/to/helper.py] [--plant]
--plant makes a copy that skips the conflict check (A6) and must fail."""
import importlib.util, json, os, sys, tempfile, datetime
here = os.path.dirname(os.path.abspath(__file__))
args = [a for a in sys.argv[1:] if a != "--plant"]
src = args[0] if args else os.path.join(here, "..", "python", "foremost_feed.py")
tmp = tempfile.mkdtemp()
if "--plant" in sys.argv:
    text = open(src).read().replace('if c.get("baseRev") is not None and item.get("rev") != c["baseRev"]:', 'if False:')
    src = os.path.join(tmp, "planted.py"); open(src, "w").write(text)
spec = importlib.util.spec_from_file_location("helper", src); h = importlib.util.module_from_spec(spec); spec.loader.exec_module(h)
bad = []
def want(ok, what):
    if not ok: bad.append(what)
macs = os.path.join(tmp, "Macs"); os.makedirs(os.path.join(macs, "Device1", "Task Manager"))
def actions(path, written, changes, app="Sample App"):
    json.dump({"format": "priority-action-v1", "app": app, "written": written, "count": len(changes), "changes": changes}, open(path, "w"))
actions(os.path.join(macs, "Device1", "Task Manager", "Actions for Sample App.json"), "2026-12-22T10:00:00Z", [{"op": "old"}])
actions(os.path.join(macs, "Actions for Sample App.json"), "2026-12-22T11:00:00Z", [
    {"op": "op-1", "kind": "plan", "id": "a", "at": "2026-12-22T11:00:00Z", "date": "2026-12-24T07:00:00Z", "day": "2026-12-24"},
    {"op": "op-2", "kind": "snooze", "id": "a", "at": "2026-12-22T11:00:00Z", "baseRev": "r1"},
    {"op": "op-3", "kind": "complete", "id": "gone", "at": "2026-12-22T11:00:00Z"},
    {"op": "op-4", "kind": "complete", "id": "a", "at": "2026-12-22T11:00:00Z", "baseRev": "r0"},
    {"op": "op-5", "kind": "dance", "id": "a", "at": "2026-12-22T11:00:00Z"},
    {"op": "op-6", "kind": "complete", "id": "a", "at": "2026-12-22T11:00:00Z", "baseRev": "r1"},
    {"op": "op-1", "kind": "plan", "id": "a", "at": "2026-12-22T11:00:00Z", "day": "2026-12-24"}])
actions(os.path.join(macs, "Actions for Other.json"), "2026-12-22T12:00:00Z", [{"op": "x"}], app="Other")
changes = h.read_changes("Sample App", macs)
want([c["op"] for c in changes][:2] == ["op-1", "op-2"], "read_changes picks the newest file for this app")
want(h.planned_day(changes[0]) == datetime.date, "planned_day uses day")
applied = []
acks = h.answer(changes, [{"op": "op-6", "result": "applied", "at": "2026-12-22T10:30:00Z"}], lambda i: {"rev": "r1"} if i == "a" else None,
                lambda c: applied.append(c["op"]), now="2026-12-22T11:05:00Z")
got = {a["op"]: a["result"] for a in acks}
want(got == {"op-1": "applied", "op-2": "rejected", "op-3": "rejected", "op-4": "conflict", "op-5": "rejected", "op-6": "applied"}, f"answers {got}")
want(applied == ["op-1"], f"applied only the good new one, not the answered op-6 again: {applied}")
want(len(acks) == 6, "one answer per op, duplicates once")
want(h.read_changes("Nobody", macs) == [], "no file means no requests")
failed = bool(bad)
for b in bad: print("python changes: FAIL", b)
if "--plant" in sys.argv:
    print("python changes: plant caught" if failed else "python changes: FAIL the plant was not caught"); sys.exit(0 if failed else 1)
print("python changes: ok" if not failed else ""); sys.exit(1 if failed else 0)
