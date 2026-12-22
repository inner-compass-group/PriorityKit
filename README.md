# PriorityKit

**One shared folder, two apps, and every to-do a person has ends up ranked in one place.**

PriorityKit is a small, dependency-free Swift package and an open file protocol. A **source app** (a music app, a budget app, a course tool, anything that creates work for its user) writes its open to-dos into a folder. A **task manager** reads every app's list there, ranks it all together, and writes back what the person finished, so each source app marks it done too. No server, no account, no network calls.

* Works on macOS 14+ and iOS 17+. No dependencies.
* Any language can join: the protocol is plain JSON files ([SPEC.md](SPEC.md), [JSON Schemas](schemas/), good and bad [examples](examples/)).
* Reference task manager: ICG Foremost by Inner Compass Group. Any task manager can implement the same protocol.

## Setup for the person using both apps: one step

**Pick the same folder in both apps.** On a Mac, each app asks once with a folder picker and keeps a security-scoped bookmark (`PriorityKit.SharedFolder`). On iPhone and iPad, pick the same iCloud Drive folder. Apps from one developer can instead share an App Group container and skip the step.

When a task manager sees a list from an app it doesn't know yet, it should ask the person first ("New app found: Sample App. Show its tasks?"), and show nothing from that app until they allow it.

## Add it to a source app

```swift
// Package.swift
.package(url: "https://github.com/inner-compass-group/PriorityKit.git", from: "1.8.0")
// target dependency
.product(name: "ForemostSDK", package: "PriorityKit")
```

```swift
import ForemostSDK

let folder = PriorityKit.SharedFolder.url()!          // the folder the person picked

// 1. Hand over your open to-dos. Priority 1 is the most important.
let items = [Foremost.Item(id: "invoice-42", title: "Send invoice 42", priority: 2,
                           deadline: dueDate, minutes: 10, link: URL(string: "myapp://invoice/42"))]
try Foremost.writeFeed(app: "Sample App", items: items, to: folder, capabilities: ["done"])
Foremost.ping(.appChanged("Sample App"))

// 2. Hear what the person finished in the task manager, and act on each once.
if let done = Foremost.readDoneList(app: "Sample App", macs: folder) {
    let todo = Foremost.actions(done.items, alreadyHandled: handledKeys)
    todo.finish.forEach(markDone); todo.reopen.forEach(markOpen)
}

// 3. Tell the person when a newer SDK exists.
if let line = Foremost.sdkUpdateLine { print(line) }
```

The SDK checks every list against the spec before it writes (a bad list never replaces a good one), numbers and seals each write (`seq`, `count`, `checksum`), never waits on a stuck disk longer than 10 seconds, and echoes the task manager's round-trip check so both sides can show "two-way OK".

Runnable samples: `swift run sample-source <folder>` writes a sample list, `swift run sample-reader <folder>` reads every list as a task manager would. Python: [Examples/python/feed.py](Examples/python/feed.py).

## Check any app's files

```sh
swift run priorityctl validate "<folder>/Sample App priorities.json"
swift run priorityctl doctor "<folder>"     # every shared file in the folder
swift run priorityctl versions "<folder>"   # each app's SDK version
```

`foremost-check FILE...` does the same as `validate`, for build scripts.

## What's in the package

| Product | What it does |
|---|---|
| `PriorityKit` | Feeds, done files, calendar requests, the rules and their checks |
| `ForemostLinks` | Instant actions by URL (open, finish, reopen, add), always confirmed by the person |
| `ForemostTwoWay` | Pings between apps (Darwin notifications, no data), hand-offs, ranks sent back |
| `ForemostSDK` | All of the above, also as `Foremost` |
| `priorityctl`, `foremost-check` | Command-line checks |

Field meanings: [PROTOCOL-SEMANTICS.md](PROTOCOL-SEMANTICS.md). Who owns which field: [DATA-OWNERSHIP.md](DATA-OWNERSHIP.md). Changes: [CHANGELOG.md](CHANGELOG.md).

## License

MIT, © 2026 Inner Compass Group LLC. See [LICENSE](LICENSE).
