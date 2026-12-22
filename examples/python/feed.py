#!/usr/bin/env python3
"""A source app's feed from Python, following SPEC.md by hand (the "script route").

Usage: python3 feed.py <folder>
Writes "<folder>/Sample Script priorities.json". Check it with: swift run priorityctl validate <file>
"""
import datetime, hashlib, json, os, sys

APP = "Sample Script"
SDK_VERSION = "1.8.0"  # the PriorityKit rules this script follows

def now():
    return datetime.datetime.now(datetime.timezone.utc).astimezone().isoformat(timespec="seconds")

def main(folder):
    path = os.path.join(folder, f"{APP} priorities.json")
    items = [
        {"id": "backup-photos", "title": "Back up the photo library", "priority": 3, "flagged": False, "minutes": 20},
        {"id": "renew-domain", "title": "Renew the domain", "priority": 2, "flagged": False,
         "due": (datetime.datetime.now().astimezone() + datetime.timedelta(days=5)).isoformat(timespec="seconds")},
    ]
    old_seq = 0
    if os.path.exists(path):
        try:
            old_seq = int(json.load(open(path)).get("seq", 0))
        except (ValueError, OSError):
            pass
    # D8/F14 and D9: echo the task manager's check and notice a newer SDK.
    done_path = os.path.join(folder, f"Done for {APP}.json")
    ping, latest = None, None
    if os.path.exists(done_path):
        done = json.load(open(done_path))
        ping, latest = done.get("ping"), (done.get("latestSdk") or {}).get("version")
    ids = [i["id"] for i in items]
    feed = {
        "format": "priority-feed-v1", "app": APP, "written": now(), "items": items, "open": len(items),
        "sdk": {"name": "PriorityKit", "version": SDK_VERSION, "route": "script", "by": "Examples/python/feed.py"},
        "seq": old_seq + 1, "count": len(items), "checksum": hashlib.sha256("\n".join(ids).encode()).hexdigest(),
        "protocolVersion": 1, "capabilities": ["feed", "done"],
    }
    if ping:
        feed["pingEcho"] = ping
    with open(path, "w") as f:  # whole file, in place (G5)
        json.dump(feed, f, indent=2, sort_keys=True)
    print(f"wrote {path}")
    if latest and tuple(map(int, latest.split("."))) > tuple(map(int, SDK_VERSION.split("."))):
        print(f"PriorityKit {latest} is available (this script follows {SDK_VERSION})")

if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: feed.py <folder>")
    main(sys.argv[1])
