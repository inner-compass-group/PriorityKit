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

SDK_VERSION = "1.9.0"  # the newest RELEASED SDK (tag sdk/PriorityKit/v1.9.0); checked by Tools/python-helper-test.sh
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
    f["protocolVersion"] = 1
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
