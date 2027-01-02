"""PriorityKit's reference helper for apps that write their the task manager feed from a script (SPEC F13, F15, F16).

Why:
20 apps write `<App> priorities.json` from their own Tools/foremost-feed.py, and none said which SDK rules it follows, so ICG
Foremost could not hold a damaged or older copy of their lists. `stamp(path)` adds what the Swift SDK adds, after the script wrote:

    import foremost_feed
    foremost_feed.stamp("/path/to/App priorities.json", by="Tools/foremost-feed.py")

or from a shell: `python3 foremost_feed.py "/path/to/App priorities.json" --by Tools/foremost-feed.py`.

It writes: sdk (route "script"), seq, count, checksum, protocolVersion and capabilities. It never adds, drops or changes an item.
A file that is not a priority-feed-v1 list, or whose items break F2 or F3, is left alone and stamp() says why (F8: a bad list
is never dressed up as a good one). Standard library only, Python 3.8 or newer.
"""
import hashlib, json, os, sys, time

SDK_VERSION = "1.19.0"  # this kit's own version, the same as its tag sdk/PriorityKit/v1.19.0 (Tools/tag-python-check.sh); checked by Tools/python-helper-test.sh
FORMAT = "priority-feed-v1"


def problems(feed):
    """The F2 and F3 rules a script most often breaks; empty when fine."""
    out = []
    if not isinstance(feed, dict) or feed.get("format") != FORMAT:
        return ["not a priority-feed-v1 list"]
    if not isinstance(feed.get("app"), str) or not feed["app"]:
        out.append("F1: app missing")
    items = feed.get("items")
    if not isinstance(items, list):
        return out + ["items missing"]
    seen = set()
    for i in items:
        iid = i.get("id") if isinstance(i, dict) else None
        if not isinstance(iid, str) or not iid or iid in seen:
            out.append("F2: an item has no id, or the same id twice")
        seen.add(iid)
        if not isinstance(i, dict) or not isinstance(i.get("title"), str) or not i["title"].strip():
            out.append(f"F2: item {iid} has no title")
        if not isinstance(i, dict) or i.get("priority") not in (1, 2, 3, 4, 5):
            out.append(f"F3: item {iid} has no priority 1 to 5")
        if isinstance(i, dict) and i.get("group") is not None and i["group"] not in ("A", "B", "C", "1", "2", "3", "AA", "BB", "CC"):
            out.append(f"F5: item {iid} group must be text, A, B, C, 1, 2, 3, AA, BB or CC")
    # F16: this helper writes protocol 1. A list that says another number was made for another protocol and is never stamped as 1.
    pv = feed.get("protocolVersion")
    if pv is not None and "OFP_PLANT_WIRE_ANYPROTOCOL" not in os.environ and (isinstance(pv, bool) or pv != 1):
        out.append("F16: protocolVersion must be 1")
    return out


def stamped(feed, by=None, previous_seq=0, now=None):
    """The feed with F13, F15 and F16 filled in. Pure: no files."""
    f = dict(feed)
    ids = [i["id"] for i in f["items"]]
    sdk = {"name": "PriorityKit", "version": SDK_VERSION, "route": "script"}
    if by:
        sdk["by"] = by
    f["sdk"] = sdk
    # seq: time in seconds, never below one past the last, so no state file is needed.
    f["seq"] = max(int(previous_seq or 0) + 1, int(now if now is not None else time.time()))
    f["count"] = len(ids)
    f["checksum"] = hashlib.sha256("\n".join(ids).encode()).hexdigest()
    # Never a lower protocol number over a higher one: a list made for a later protocol keeps its number, and `problems` refuses it.
    pv = f.get("protocolVersion")
    later = isinstance(pv, (int, float)) and not isinstance(pv, bool) and pv > 1 and "OFP_PLANT_WIRE_ANYPROTOCOL" not in os.environ
    f["protocolVersion"] = pv if later else 1
    caps = set(f.get("capabilities") or []) | {"feed"}
    if "readDoneAt" in f or "doneSeen" in f:
        caps.add("done")
    if f.get("finishedHere"):
        caps.add("finishedHere")
    f["capabilities"] = sorted(caps)
    if f.get("open", 0) < len(ids):
        f["open"] = len(ids)  # F7: never fewer than listed
    return f


def stamp(path, by=None, previous_seq=None):
    """Stamps the file in place (whole file, no temporary file: G5). Returns a list of problems; empty when stamped."""
    try:
        with open(path, encoding="utf-8") as fh:
            feed = json.load(fh)
    except (OSError, ValueError) as e:
        return [f"cannot be read: {e}"]
    p = problems(feed)
    if p:
        return p
    prev = previous_seq if previous_seq is not None else feed.get("seq", 0)
    data = json.dumps(stamped(feed, by=by, previous_seq=prev), ensure_ascii=False, indent=1).encode("utf-8")
    with open(path, "r+b") as fh:
        fh.write(data)
        fh.truncate()
    return []


# --- Requests from the task manager (SDK 1.9 A1 to A9; Python side added in 1.9.1) ---
KINDS = {"complete", "reopen", "snooze", "plan", "estimate"}


def _when(text):
    import datetime
    try:
        return datetime.datetime.fromisoformat(str(text).replace("Z", "+00:00"))
    except ValueError:
        return None


def read_changes(app, macs):
    """The newest "Actions for <App>.json" for this app: from each device folder's "Task Manager" folder, or straight in `macs`.
    Returns the list of requests (dicts), or [] when there is none. A file for another app or with a bad format is skipped."""
    import os
    name = f"Actions for {app}.json"
    paths = [os.path.join(macs, d, home, name) for d in sorted(os.listdir(macs)) if os.path.isdir(os.path.join(macs, d)) for home in ("OmniFocus" + " Priority", "Task" + " Manager")] if os.path.isdir(macs) else []
    paths.append(os.path.join(macs, name))
    best = None
    for p in paths:
        try:
            with open(p, encoding="utf-8") as fh:
                f = json.load(fh)
        except (OSError, ValueError):
            continue
        w = _when(f.get("written"))
        if f.get("format") != "priority-action-v1" or f.get("app") != app or w is None or not isinstance(f.get("changes"), list):
            continue
        if best is None or (w, p) > (best[0], best[1]):
            best = (w, p, f["changes"])
    return best[2] if best else []


def planned_day(change):
    """A9: the planned day as a date, from `day` when sent (the sender's own calendar day), else the day `date` falls on here."""
    import datetime
    d = change.get("day")
    if isinstance(d, str):
        try:
            return datetime.date.fromisoformat(d)
        except ValueError:
            pass
    w = _when(change.get("date")) if change.get("date") else None
    return w.astimezone().date() if w else None


def answer(changes, answered, current, apply, now=None):
    """The app's side, all rules at once, as PriorityKit.answer does. `answered`: acks already sent. `current(id)`: None when the app has
    no such item, else {"rev": ...}. `apply(change)`: None when applied, else the reason it could not be. Returns the acks for "acks"."""
    import datetime
    at = now or datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    old = {a.get("op"): a for a in answered or []}
    out, seen = [], set()
    for c in changes:
        op = c.get("op")
        if op in seen:
            continue
        seen.add(op)
        if op in old:
            out.append(old[op]); continue
        kind = c.get("kind")
        bad = None
        if kind not in KINDS:
            bad = f"unknown kind {kind}"
        elif kind == "snooze" and not c.get("date"):
            bad = "snooze needs a date"
        elif kind == "estimate" and not (isinstance(c.get("minutes"), int) and c["minutes"] > 0):
            bad = "estimate needs minutes above 0"
        if bad:
            out.append({"op": op, "result": "rejected", "at": at, "reason": bad}); continue
        item = current(c.get("id"))
        if item is None:
            out.append({"op": op, "result": "rejected", "at": at, "reason": f"no item {c.get('id')}"}); continue
        if c.get("baseRev") is not None and item.get("rev") != c["baseRev"]:
            out.append({"op": op, "result": "conflict", "at": at, "reason": "changed in the app since it was read", "rev": item.get("rev")}); continue
        why = apply(c)
        out.append({"op": op, "result": "applied", "at": at} if why is None else {"op": op, "result": "rejected", "at": at, "reason": why})
    return out


if __name__ == "__main__":
    args = sys.argv[1:]
    by = None
    if "--by" in args:
        k = args.index("--by"); by = args[k + 1]; del args[k:k + 2]
    if not args:
        print("usage: foremost_feed.py FEED.json [--by Tools/foremost-feed.py]"); sys.exit(2)
    bad = False
    for a in args:
        p = stamp(a, by=by)
        for x in p:
            print(f"{a}: {x}")
        bad = bad or bool(p)
    sys.exit(1 if bad else 0)
