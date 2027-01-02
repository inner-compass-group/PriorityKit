# PriorityKit protocol, version 1

The agreement between a **task manager** (the app that ranks everything a person has to do) and any **source app** that hands it to-dos. Follow it by hand in any language, or add the PriorityKit Swift package (`import ForemostSDK`), which follows it for you and is tested against every rule here. The reference task manager is ICG Foremost by Inner Compass Group; any task manager may implement the same protocol.

Rules are numbered (F1, D1, ...) and every rule has a test in `Tests/PriorityKitTests` that names it. `Tools/spec-rules.py` fails when a rule has no test.

| Part | Format name | Who writes it | Who reads it |
|---|---|---|---|
| 1. Feed: your open to-dos | `priority-feed-v1` | your app | the task manager |
| 2. Done file: what was finished in the task manager | `priority-done-v1` | the task manager | your app |
| 3. Calendar requests: fixed times to put on the calendar | `calendar-requests-v1` | your app | the task manager |
| 4. Links: instant actions | `icgforemost://` | your app, Shortcuts | the task manager |
| 8. Changes flow back: snooze, planned day, estimate, complete, reopen | `priority-action-v1` | the task manager | your app |

Versions: a format name never changes meaning. A new required field or a changed meaning gets a new name (`-v2`), and the task manager reads both for at least 6 months. New optional fields may be added to v1 at any time; readers ignore fields they don't know (G3). The SDK's own version is `Foremost.version`.

## Backward compatibility

- **An app on any older 1.x SDK keeps working.** the task manager reads every feed a 1.x SDK has written, oldest supported: 1.5.0.
- **Nothing is removed and nothing changes meaning** within a format name (`priority-feed-v1`, `priority-done-v1` and the rest).
- **New things are optional and off by default.** An app that never sets a new field behaves exactly as before.
- **A breaking change needs a new format name** (`-v2`), and the task manager keeps reading the old name for at least 6 months.
- **Apps never have to update.** `sdk-update --check` says "update available" and passes; only `--strict` fails.
- Proved by a test: a feed written by SDK 1.5.0 itself (`Tests/ExportsTests/Fixtures/feed-sdk-1.5.0.json`) must still read in the task manager (`OldSDKFeedTests`), with a planted fault.

## Release rhythm

- Changes collect in **NEXT.md**. One SDK release a week, on Monday, holds them all.
- The only exception: a fix for something broken ships when it is ready, and only to the app that needs it sooner.
- Apps take the new SDK with that week's normal release. No app ever ships a release just for the SDK.

## 0. General rules

* **G1. Where files live.** In one folder both apps can reach, which the user picks once: a folder in iCloud Drive or another cloud drive, with `<Mac>/<App>/` inside it for apps on several devices, or a shared App Group container for apps from one company. The SDK's calls take the folder as an argument.
* **G2. Dates** are ISO 8601 with a time zone: `2026-12-21T19:51:00-07:00` or `...Z`.
* **G3. Unknown fields are ignored**, never an error. So are unknown values of `capabilities`, `acceptsActions`, `why` and `kind` in a file written by a newer SDK (1.15.0); an unknown `kind` is answered `rejected` (A2) and the rest of the file is still read.
* **G4. Never hang.** Every read and write of a shared file has a time limit (the SDK: 10 seconds) and does its work on another thread, but the call waits for it, up to the limit: call it from a background task, never the main thread. A file that is only online is never opened (that blocks while it downloads): ask the system to download it and read it next time.
* **G5. Write whole files in place**, one writer per file, in order. No temporary file and rename in a cloud drive or iCloud (that makes conflict copies). Don't create a missing folder by default: a wrong folder name must not start a new folder. (SDK 1.16) When a write fails partway, as on a full disk, the SDK puts the earlier file back, and a piece of a file that was not there before is removed.
* **G6. Private data.** Never put passwords, passcodes or anything the user marked private in any file. Titles travel only in the feed; the done file carries ids only.
* **G7. Stuck reads are capped.** A drive that stops answering leaves each timed-out read running. At most 32 may run at once; past that a read answers "not readable" at once, never one more thread.
* **G8. Conflicted copies (SDK 1.12).** A cloud drive's conflicted copy of a shared file ("Done for X (Mac2's conflicted copy …).json") is never read as the list. `conflictedCopies(of:macs:)` finds them and Doctor reports each one, so what it holds is merged by hand rather than lost.
* **G9. A clock that is wrong (SDK 1.12).** When files from several devices are compared, one stamped more than an hour ahead of the reader's clock loses to any file with a believable time (`newer`), so one fast clock can't win for a day. It is still read when it is the only one. (SDK 1.16) The same holds for each moved task: a press more than an hour ahead never wins over one with a believable time, and for one press in two lists the newer list's words are read, whichever folder is found first.

## 1. Feed: `<App> priorities.json` (`priority-feed-v1`)

```json
{
  "format": "priority-feed-v1",
  "app": "Sample App",
  "written": "2026-12-21T19:51:00-07:00",
  "open": 37,
  "readDoneAt": "2026-12-21T19:40:00-07:00",
  "doneSeen": {"written": "2026-12-21T19:30:00-07:00", "count": 2},
  "finishedHere": [{"id": "song-41", "at": "2026-12-21T18:02:00-07:00"}],
  "items": [
    {"id": "song-42", "title": "Finish verse 2", "priority": 2, "flagged": true, "flagDate": "2026-12-23T00:00:00-07:00",
     "minutes": 45, "note": "Next: Record a rough take", "link": "spsongwriter://song/42", "group": "BB", "rank": 1},
    {"id": "aes", "title": "Submit the AES paper", "priority": 1, "flagged": false, "due": "2026-12-31T17:00:00-07:00"}
  ]
}
```

* **F1.** `format` is exactly `priority-feed-v1`; `app` is your app's name, the same everywhere (file name, store, Finder); `written` is when this file was made.
* **F2.** Every item has a non-empty `id`, unique in the file and stable for the life of the to-do, and a non-empty `title`.
* **F3.** Every item has `priority` 1 (most important) to 5 (least). Always set.
* **F4.** `due` only for a real deadline with consequences if missed. A day it would be good to do it by is `flagged: true` with `flagDate`. `flagged` is `true` or `false` (missing means `false`; the SDK always writes it); `flagDate` only with `flagged: true`; a `flagDate` after `due` is an error.
* **F5.** `group`, when present, is one of the three groups, as text (`"2"`, never the number 2): A Awareness & Action, B Bonds & Bliss, C Currency & Cognition, written `A`, `B`, `C`, `1`, `2`, `3` or `AA`, `BB`, `CC` (SDK 1.14 writes `AA`, `BB` or `CC`). the task manager places the item in that group's own time blocks and picks the block inside the group itself; an app never names a time or a block. Say what the item is in its title ("Watch Paddington 2 with the kids"). `minutes` is a positive whole number. `rank` is your app's own order, 1 first. `restricted: true` marks school work, which the task manager never sends to any AI.
* **F6.** `link` opens the item in your app (your URL scheme, `https`, or a file URL).
* **F7.** `open` (optional) is how many open to-dos your app holds in all, never fewer than the items listed.
* **F8.** A list that breaks F2 to F7 is never written: a bad list must never replace a good one.
* **F9.** (Your app's duty, tested in your app.) Rewrite the feed whenever your list changes and at least every 12 hours. the task manager marks a feed older than 24 hours stale and shows it in red.
* **F10.** (Your app's duty, tested in your app.) A to-do finished inside your app leaves your next feed and goes in `finishedHere` (F12), so the task manager shows it as done, with the time and your app's name, never as just gone. Don't echo ones the task manager closed itself (they came to you in your Done file). `Foremost.finishedHere(listedBefore:openNow:closedByForemost:earlier:)` works this out for you.
* **F12.** `finishedHere` (optional, SDK 1.5): `[{"id": "song-41", "at": "2026-12-22T06:30:00-07:00"}]`, to-dos finished inside your app, each kept 30 days from `at` and then dropped. Each `id` once, never also in `items`, each `at` an ISO 8601 time no later than `written` (the check allows 5 minutes and one day over 30, since clocks differ). Feeds without it still follow the spec.
* **F11.** `readDoneAt` and `doneSeen` (optional) say which done file you last read and how many entries it held, so both sides can match counts (D6).
* **F13.** `sdk` (SDK 1.6): `{"name": "PriorityKit", "version": "1.6.0"}`, which SDK wrote the file. The SDK always writes it; never write it by hand. `name` is exactly `"PriorityKit"`. An app that follows these rules from its own script (Python, Node) writes `{"name": "PriorityKit", "version": "1.6.0", "route": "script", "by": "Tools/foremost-feed.py"}`: `route` is `"script"` (or `"swift"`, the default when left out), `by` is optional free text naming the script. the task manager compares only `version`. A feed without it shows in the task manager as "SDK version unknown", and one behind the newest SDK as "update the SDK".
* **F14.** `pingEcho` (SDK 1.6): the `ping` (D8) from the done file your app last read, sent back unchanged. The SDK does this by itself after `readDone` or `readDoneList`. the task manager then shows "two-way OK" with the time, or red after 24 hours with no echo. It changes no one's to-dos.
* **F15.** `seq`, `count`, `checksum` (SDK 1.7, written by the SDK): `seq` is one more than the last file's (from 1), `count` is the number of items listed, and `checksum` is the SHA-256 of the item ids in order, joined by a line feed ("\n"), as lowercase hex. In Python: `hashlib.sha256("\n".join(ids).encode()).hexdigest()`. the task manager keeps the last good copy of each feed. A file whose count or checksum is wrong, or whose seq went backward, is held, and so is a feed that suddenly drops at least 5 items and at least half of them with none in `finishedHere` or `removed`. Held means the last good copy is used and the health page says why.
* **F16.** `protocolVersion` (now 1) and `capabilities` (SDK 1.7): what the app can do with what the task manager sends. Always `"feed"`; also `"done"` (reads done files), `"finishedHere"`, `"ranked"`, `"handOff"`, `"calendar"`, and from 1.8 `"actions"`. the task manager offers only what an app lists.
* **F17.** `removed` (optional, SDK 1.7): `[{"id": "song-12", "at": "...", "why": "deleted"}]`, items taken away without being finished. `why` is `deleted`, `moved` or `notMine`. Kept 30 days, each `id` once, never also open. A to-do that just vanishes from a feed is shown as gone, never as done.
* **F18.** `rev` on an item (optional, SDK 1.9): your app's revision of it, any text of 1 to 200 characters that changes whenever your app changes the item. A request based on an older `rev` is answered `conflict` (A6).
* **F19.** `acceptsActions` (optional, SDK 1.9): the kinds of request your app applies, from `complete`, `reopen`, `snooze`, `plan`, `estimate`, each once. When it lists any, `capabilities` includes `"actions"`.
* **F20.** `acks` (optional, SDK 1.9): your answers, `[{"op": "op-...", "result": "applied", "at": "...", "reason": "...", "rev": "..."}]`, one per op still in "Actions for <App>.json", `result` one of `applied`, `rejected`, `conflict`.
* **F21.** `start` and `planned` (optional, SDK 1.10.0): when your app will start the item (a snooze it applied, or its own start date) and the day it is planned for (a plan it applied), ISO 8601. the task manager shows them, so a request's result is seen on the item itself.
* **F22.** (Withdrawn before it shipped.) The task manager ignores `when`. Items from apps never go in the evening wind-down block.
* Extra top-level fields of your own are allowed (G3); the names above are reserved.

## 2. Done file: `Done for <App>.json` (`priority-done-v1`)

the task manager writes it to `<shared folder>/the task manager/Done for <App>.json` on each Mac it runs on, or straight in a picked shared folder.

```json
{
  "format": "priority-done-v1",
  "app": "Sample App",
  "written": "2026-12-21T20:00:00-07:00",
  "feedWritten": "2026-12-21T19:51:00-07:00",
  "feedCount": 2,
  "count": 2,
  "items": [
    {"id": "song-42", "at": "2026-12-21T19:58:00-07:00", "undone": false},
    {"id": "aes", "at": "2026-12-20T09:10:00-07:00", "undone": true}
  ]
}
```

* **D1.** Read every Mac's file and use the one with the newest `written` (same second: the later path in sort order). Only files whose `format` and `app` match count.
* **D2.** A missing `undone` means `false`. One broken entry is skipped; the rest of the file still counts.
* **D3.** Only each id's newest entry counts; at the same moment an undo wins.
* **D4.** Act on each entry once: remember `id|at` (milliseconds since 1970, plus `|undone`), and skip what you already handled.
* **D5.** Not undone: finish it in your app (with Undo there), or show it as finished in the task manager for the user to confirm. Undone: reopen it, but only if your app finished it because of this file.
* **D6.** Counts: show a red notice in your app when the file is more than 24 hours old, or when `feedCount` differs from the items in the feed you wrote at `feedWritten`.
* **D9.** `latestSdk` (optional, SDK 1.8): `{"version": "1.8.0", "tag": "sdk/PriorityKit/v1.8.0", "notes": "one line"}`, the newest SDK, written by the task manager into every done file. After `readDoneList`, `PriorityKit.sdkUpdate` (also `Foremost.sdkUpdate`) is that version when it is newer than your copy, else nil; show `sdkUpdateLine` in your the task manager settings. `writeFeed` also writes `<App> sdk-update.txt` beside your feed while you are behind, and removes it once you are current. `foremost-check` says "update available: SDK behind: x, newest y", and fails with it only with `--strict`, when your feed's `sdk.version` is older than its own version or the `latestSdk` in the done file beside it. Script apps read the same field and compare their own `sdk.version`. A missing `latestSdk` is ignored.
* **D8.** `ping` (optional, SDK 1.6): `{"id": "foremost-1797955200", "at": "2026-12-22T09:20:00-07:00"}`, a check mark for the round trip. Read it and send it back as `pingEcho` (F14); never act on it.
* **D7.** If a file on another Mac is still downloading and was changed after the newest one you can read, wait for it rather than act on an older list. (SDK 1.16) A copy that is here but half written is waited for in the same way when it changed after the newest whole one, and the state is `invalid`. The same holds for ranks (R2) and requests (A1).

## 3. Calendar requests: `calendar-requests.json` (`calendar-requests-v1`)

the task manager is the only app that writes to the user's calendars. Ask it for fixed times this way, in your app's folder:

```json
{"format": "calendar-requests-v1", "app": "Sample App",
 "items": [{"id": "session-7", "title": "Studio session", "start": "2026-12-22T14:00:00-07:00", "end": "2026-12-22T16:00:00-07:00",
            "place": "Studio B", "link": "https://example.com/session/7", "note": "Bring the lyric sheet"}]}
```

* **C1.** Every item has a stable `id` unique in the file, a non-empty `title`, and `end` after `start`.
* **C2.** `link`, when present, is `https`, `http` or `zoommtg`. The SDK refuses to write a list with another kind; the task manager drops such a link from a list written by hand.
* **C3.** (The task manager's duty, tested there.) A title or note mentioning a password, passcode or "private" is not placed (G6).
* **C4.** (The task manager's duty, tested there.) The file is the whole list: an item that leaves it is taken off the calendar. The task manager never places the same thing twice, nor beside the same event already there.
* **C5.** Before writing calendar-requests.json over a whole one, keep that one as `calendar-requests.json.last-good`, written in place like the list (never a temp file renamed in, G5). A reader that can't parse the list reads the last-good copy instead (SDK 1.10.2; `writeCalendarRequests` does it).
* **C6.** Optional, each right when given (SDK 1.11): `seq`, a whole number that rises with each write; `count`, the number of items; `removed`, the ids taken back on purpose since the last list (never also listed). The task manager reads a file whose count doesn't match as cut short (C5's last-good copy instead), ignores a list with a lower seq than one already read, and never counts an id in `removed` toward a sudden drop. `writeCalendarRequests(app:items:removed:to:)` writes all three.

## 4. Links: `icgforemost://`

| Link | What happens |
|---|---|
| `icgforemost://open?id=<id>` | Shows the task. No change. |
| `icgforemost://finish?id=<id>&app=<App>` | Asks "<App> asks to finish ..." with Finish It and Not Now. |
| `icgforemost://reopen?id=<id>&app=<App>` | Asks, then reopens it. |
| `icgforemost://add?title=<title>&app=<App>` | Asks, then adds it to the Inbox, noting which app asked. |

* **L1.** Anything that changes the list names the asking `app` and happens only on the user's press. There is no delete.
* **L2.** Values longer than 500 characters are refused; an unknown action does nothing.
* **L3.** `id` is the task manager's own task id (from `open` links it shows) or `feed:<App>:<your id>` for your feed's items.

## 5. Checking your app against this spec

* Swift: add the SDK and, in your tests, `#expect(Foremost.conformance(feed: data).isEmpty)` on a feed your app wrote.
* Any language: `swift run --package-path <this folder> foremost-check "<App> priorities.json"` prints each broken rule by number and exits 1 when any is broken; an older SDK that still follows the rules is printed as "update available" and fails only with `--strict` (it also checks `calendar-requests.json` and done files).
* A copy of the SDK inside your app (the whole package, added as a local Swift package): run `Tools/sdk-same.sh <your copy>`, which compares it with the SDK commit named in your copy's `SDK-VERSION` file. Your copy only fails when it was changed by hand, never just because the SDK moved on; it then says how far behind you are.

## 6. Two-way: hand-offs, receipts and pings (`omnifocus-handoff-v1`, `omnifocus-taken-v2`, `foremost-ping-v1`)

Each side tells the other the moment something changes; the task manager never has to go and pull from your app.

| Direction | What | How |
|---|---|---|
| Your app → the task manager | your open to-dos and changes | feed (part 1), then ping `appChanged` |
| Your app → the task manager | fixed times | calendar requests (part 3), then ping |
| Your app → the task manager | do it now: open, finish, reopen, add | links (part 4) |
| the task manager → your app | what was finished or reopened there | done file (part 2), then ping `foremostChanged` |
| the task manager → your app | new tasks that belong in your app | hand-off list (below), then ping `foremostChanged` |
| Your app → the task manager | which hand-offs you took, gave back or refused | receipt (below), then ping |

the task manager writes `<shared folder>/the task manager/For <App>.json`:
```json
{"format": "omnifocus-handoff-v1", "app": "Sample App", "written": "2026-12-21T20:10:00-07:00", "count": 1,
 "items": [{"id": "omnifocus-id-1", "name": "Finish the bridge of Sample Song", "project": "Songs", "folders": [], "tags": [], "why": "a song to finish", "tagged": false,
            "due": "2026-12-23T17:00:00-07:00", "start": "2026-12-22T08:00:00-07:00", "minutes": 45}],
 "removed": [{"id": "omnifocus-id-9", "at": "2026-12-21T19:00:00-07:00", "why": "wrong app"}]}
```
Your app writes `<shared folder>/<App>/omnifocus-taken.json`:
```json
{"format": "omnifocus-taken-v2", "app": "Sample App", "sentCount": 1,
 "taken": [{"id": "omnifocus-id-1", "at": "2026-12-21T20:11:00-07:00", "done": false}],
 "sentBack": [], "refused": [{"id": "omnifocus-id-5", "at": "2026-12-21T20:11:00-07:00", "why": "not a song"}]}
```

* **H1.** Read the newest hand-off list from any Mac (as D1). Take each item into your app once (keep it by its `id`), or refuse it with a reason.
* **H2.** Your receipt lists every id you took, once, with when; never an id that is not in a hand-off list (the app's own duty; `writeTaken` cannot see the list).
* **H3.** `sentCount` echoes the hand-off list's `count`, so the task manager can show a red notice when counts differ. A task leaves the task manager's store only after your receipt names it. (SDK 1.15) Each entry in `taken` carries `done`, true or false: when a task is opened again in your app, write `false` at once. With several devices the newest receipt that names the id decides, so an older `true` never holds; write from what every device knows, not only this one.
* **H4.** An id in `removed` (the user said "wrong app"): drop your copy and keep it out of `taken`. (SDK 1.15) Read it from every device's list, not only the newest, for 30 days from its `at`, and not one dated over an hour ahead (G9): another device's newer list may still offer the task in `items`, and the mark wins (`readHandOff` leaves it out), except over a task named in `moved` (H10) or sent whole (`movedAt`) in any device's list: yours may be the only copy. A device that sends a task whole speaks for it until it takes that back, clears it, or 30 days pass. So read the whole task from its list, whatever the newest list knows of it, and let a mark from another device wait for it: the task manager there sees the mark and takes the task back, or has cleared it already and names it in `moved` (`readHandOff` does all of this). Last, compare the mark with the `movedAt` saved with your own copy: one that is older never takes it, even when no list knows of the move any more. The SDK: `list.drops(id, movedAt:)`. Echo `count` as it stands. An app that shares its saved copies between devices can hold a moved copy on a device that never read the press in any list. On such a device act on `drops` only once every device's list in hand was written after the mark.
* **H5.** (Your app's duty, tested in your app.) "Send Back to the task manager" in your app puts the id in `sentBack` with a reason; it reappears in the task manager.
* **H6.** The receipt goes only in your app's own folder, `<shared folder>/<App>/omnifocus-taken.json`, never beside your feed in `<shared folder>/`: the task manager never reads it there, and every app's receipt would overwrite the others'. `writeTaken` refuses any folder whose last part is not your app's name and writes nothing (from 1.14.0). Script apps check the same.
* **H7.** (SDK 1.14) Each hand-off item may carry `due` and `start` (ISO 8601) and `minutes`, the task's own due date, start date and estimate. Use them instead of a guess; each is left out when the task has none, so treat a missing one as unknown. `minutes` of 0 or less is no estimate and reads as missing (SDK 1.15).
* **H8.** (SDK 1.15) An item the user moves to your app may carry the whole task, each part left out when the task has none: `note` (text, whole, never cut), `links` (web addresses found in the title or note), `omnifocus` (the task's own link, `omnifocus:///task/<id>`), `flagged` (true or false), `priority` (1 first to 5) with `priorityFrom`, `planned` (ISO 8601, the day the user planned to do it: its own date, never a due date and never a start date; show it as planned, and keep it apart from both), `repeats` (an iCalendar rule such as `FREQ=WEEKLY`) and `attachment` (true: a picture or file stays in OmniFocus, so that task is never cleared by a move). `movedAt` (ISO 8601) is when the user pressed Move: if your app holds the task already with an older `at`, save these parts too, never a second copy, and give it a new `at`, but never write a part over one the user changed in your app since the first press: keep theirs; the task manager counts it as moved only when your receipt repeats that `movedAt` (H13). A part of the wrong kind, the name too, reads as missing and the item still counts; an item or a move with no `id`, or a blank one, makes the list unreadable (H10), and such a mark is passed over. A list with no `items` is unreadable too; an empty `[]` is a real answer. An app on an older SDK ignores them all.
* **H9.** (SDK 1.15) `keeps` in your receipt names what your app saves and shows of a handed task: any of `note`, `links`, `flagged`, `priority`, `due`, `start`, `planned`, `minutes`, `repeats`, `tags`. the task manager offers "Move to <App>" for a task only when your app keeps everything that task has. Name an id in `taken` only after it is saved. A task with a planned date stays in OmniFocus until your `keeps` names `planned`. No `keeps` means none, so nothing is moved. The SDK: `Foremost.writeTaken(..., keeps: [.note, .links])`. What your app keeps counts for a task only from the receipt that names it: the receipt that lists the id in `taken`, says `saved` and repeats its `movedAt` must itself name every part the task has in `keeps`. Another device's receipt, however new, never stands in for it. So each device writes `keeps` for the build it is running. (SDK 1.16) Naming `planned` means you keep the day itself, exactly as sent, not only that there is one. A flag with a planned day is the user's goal day: it has no word of its own, and an app that names both `flagged` and `planned` keeps it.
* **H10.** (SDK 1.15) The hand-off list may have a top level `moved`, `[{"id", "at"}]`: the tasks that left OmniFocus because the user moved them to your app. It is written before the task is finished in OmniFocus and stays at least 60 days. Read it from every device's list, not only the newest (`readHandOff` does): one that never heard of the move may have written last. Keep a task named there, and once it is no longer in `items` put it in your own feed; while it is still in `items` leave it out, so nothing shows twice. An id that leaves `items` and is not in `moved` was finished in OmniFocus or withdrawn: drop your copy. Opened again in OmniFocus, it is back in `items` and out of `moved`. Remember for yourself, saved, that an id was named in `moved`: `moved` forgets it after a while, and your copy stays until it is done in your app. A list that is missing or can't be read says nothing: drop nothing. So does the newest one you can read while another device's is there but half written, empty or not downloaded: that one may be newer or name a move. `readHandOff` is nil then, until it can be read or has not changed for 60 days (a file date over an hour ahead is not believed: when it arrived counts); act on nothing and read again later. Times in both files are whole seconds. Your `at` is the later of now, rounded up (`writeTaken` does that), and the item's `movedAt`, so a slow clock never makes a saved task look old. The SDK: `Taken(item)`. An id you give back or refuse is not one you hold: `writeTaken` leaves it out of `taken`. An app that does not follow this rule must not send `keeps` or `saved`.
* **H11.** (SDK 1.15) `"saved": true` at the top of your receipt is a promise about every id in `taken`: it is on disk now, not only in memory, and it stays when it leaves the list as moved (H10). Write the receipt after the save is confirmed, never before. the task manager offers a move, and clears a moved task, only when the same receipt that names the task says `saved`. Left out means no: nothing is moved. The SDK: `Foremost.writeTaken(..., saved: true)`.
* **H12.** (SDK 1.15) An entry in `taken` may carry `link`, your own address for the item it became (`yourapp://item/3`; never a web page, a file or a server). It needs two slashes and a word after them: `yourapp:item/3` and `yourapp:/item/3` are left out of the receipt, and the task is then matched by its title only. Give that item's row in your feed the same `link` (F6): the task manager then knows the row and the task are one, whatever your app calls it, and never shows both. Without it the two are matched by their titles, so a title changed in your app would show twice until the task is cleared here. One link for each item, never one page for several. The SDK: `Taken(item, link: url)`.
* **H13.** (SDK 1.15) An entry in `taken` repeats `movedAt`, the press of Move that your saved copy answers: the `movedAt` that came with the parts you have on disk, exactly as it was. Save it with your copy and write that one; never copy it from the list at the moment you write, because your copy may be from before the press, with only the title. the task manager clears a moved task only on a receipt for that very press; a receipt that says nothing, or names another press, clears nothing, and the task stays open there. Leave it out for a task the user never moved. The SDK: `Taken(item)` for one you just saved whole, else `Taken(id:at:movedAt:)`.
* **H14.** (SDK 1.15) An entry in `removed` may carry `nowIn`, another app's name: the user filed the task for that app, and it has it now. Drop your copy as for any mark in `removed`, or, if the user has worked on it in your app, keep it as your own item; either way leave the id out of `taken`. Say where it went if you say anything (`HandOffList.nowIn`). Unlike a Wrong App mark it is worked out and not pressed, so it never takes a task named in `moved` or sent with `movedAt` in any device's list, and a list written after it that has the task in `items` offers it to you again. An app on an older SDK reads it as a Wrong App mark.
* **H15.** (SDK 1.16) Only the device where Move was pressed can release that press. A Wrong App entry in `removed` may carry `tookBack`, the `movedAt` of the press its device took back, and a list may say `"kit"`, its writer's SDK version. Your duty: save which device sent your copy, beside its `movedAt` (`HandOffList.pressedOn[id]`, the folder the list was read in, matched by the press's time, since two devices can each press one task), and remember for good if you ever saw the task named in `moved`. Then ask `list.drops(id, movedAt:pressedOn:sawMoved:)` and never work it out yourself. A copy never moved whole goes on any mark, as before. A moved copy goes only on a mark whose `tookBack` is its own press, or, for a device older than 1.16, once that device's own list is in hand, written after the press and at or after the mark, within 50 days of the press, with no list holding the press or the move. Device not known, its list not in hand, a list still holding a press for the task, or a task once named `moved`: the copy stays and the next read asks again. A copy that stays too long is fine; a lost one never is. An app that shares its saved copies between devices needs this most: the copy can reach a device before the list that sent it does. (SDK 1.19) A task named `moved` was cleared, and the user can take that back (Undo, Put Back): the task is open in the task manager again, and the device that pressed writes a mark whose `tookBack` is that press. That mark, and only that one, also takes a copy that once saw the task in `moved`, when it is newer than every list in hand that still names the task moved (`HandOffList.movedSaid`); a list that names it moved at or after the mark may be a later clear, so the copy stays. A mark with no `tookBack`, a mark from another device, or one for another press never takes such a copy. A mark that says another app has the task (`nowIn`, H14) counts the same way when it names the press: the task was filed elsewhere while this copy was the only one, it is open in the task manager again, and the other app has it; `released(id, movedAt:pressedOn:)` gives the mark with its `nowIn`. `drops` answers this too; `releasedAt(id, movedAt:pressedOn:)` gives the time of the mark, and `TaskIntake` acts on it. The reader still holds the mark out of `removed`, so the older `drops(id, movedAt:)` is as it was.
* **H16.** (SDK 1.16) Whole or not at all. A word of an item that is in the list but can't be read (a date in a form the reader does not know, a priority that is not 1 to 5, something of the wrong kind) reads as missing, the task still comes, and `item.unread` names the word. A word left out or null is not unread, with two exceptions, since each means a part was lost on the way: no title at all (the sender writes an empty one too), and how a repeat runs with no repeat beside it (then `repeats` is named). Your duty: never answer the press of an item with anything in `unread`; build your receipt entry with `Taken(item)`, which leaves `movedAt` out and writes `unread` (the words) on the entry. The task then stays in OmniFocus, whole, and the task manager can say which part your build could not read. Save what you can read as you would for a title; the next list with a readable part is a new chance.
* **H17.** (SDK 1.16) Three more parts of a whole task, each sent only when OmniFocus has it, each a word in `keeps`: `reminders` (the reminders set by hand, in order: `{"at": time}` or `{"minutesFromDue": n}`, below zero is before the due date, never both, with `repeatSeconds` when it rings again until answered), `floating` (true: the task's dates follow the time zone the user is in; false: they stay at one instant) and `doneWithSteps` (true: the task finishes by itself when its last step is done). The sender's duty: a task with a reminder, with `floating` or `doneWithSteps` different from what your app assumes, goes only to an app whose `keeps` names that word. Your duty when you name one: ring the reminder as it was set, show and compute the dates the way `floating` says, and finish or not as `doneWithSteps` says. A reminder that is neither or both makes `reminders` unread (H16).
* **H18.** (SDK 1.16) Never skip a list because its file time has not changed. Two lists written within one second have one time and different words. The sender's duty: each list it writes has a `written` and a file time later than the one it replaces. Your duty if you skip reading when nothing changed: compare `PriorityKit.handOffStamp(app:macs:)`, which is made from the bytes of every copy, and read whenever it differs.
* **H19.** (SDK 1.16) How a repeat runs, three words read only beside `repeats` (alone they are not guessed: the rule was lost, `repeats` is unread and the task is not whole): `repeatFrom` (`"dates"`: the next one is counted from the dates on the task; `"done"`: from the day it was finished), `repeatAnchor` (`"start"`, `"due"` or `"planned"`: the date the rule moves, the others follow it by the same amount) and `repeatCatchUp` (true: turns already past are skipped; false: every missed one comes). One word in `keeps` covers all three: `repeatHow`. The sender's duty: a task that repeats goes only to an app whose `keeps` names both `repeats` and `repeatHow`. Your duty when you name it: make the next one the way these words say, with the kit's own next-date rule once it is in (never your own arithmetic), and never drop a repeat you cannot run. A value you do not know (a fourth anchor) is unread (H16): the task is not whole and its press is not answered. Tests `H19_...` in RepeatHowTests; planted faults NOREPEATFROM, NOREPEATANCHOR, NOREPEATCATCHUP, REPEATHOWALONE.
* **H20.** (SDK 1.16) Tasks inside a task: `steps`, a list of items of the same shape as the task (each with its own note, dates, flag and its own `steps`), sent only when the task has any. Each step may carry `place` (where it stands among its sisters, from 0; the reader gives them in that order whatever order the file lists them in), `doneAt` or `droppedAt` (a step already finished or dropped: keep it for the record, never show it as open) and `inOrder` on the parent (true: its steps are done one after the other). A step never moves alone: `movedAt` on a step means nothing. One word in `keeps`: `steps`. The sender's duty: a task with steps goes only to an app whose `keeps` names `steps`, and every part of every step must be a part the app keeps. Whole or not at all goes up the tree (H16): one step with a part that can't be read, a step with no id, an id twice in the tree or a tree over 8 deep makes `steps` unread on the task, and its press is not answered. Your duty: save every step before you name the task, and name each saved step's id in the entry's `steps` (`Taken(item)` does it from the item you saved). the task manager clears a task only when every step id it sent is named. Tests `H20_...` in StepsTests; planted faults NOSTEPS, STEPSANYORDER, HALFSTEPS, STEPSTWICE, NOSTEPIDS.
* **H21.** (SDK 1.16) `added` and `changed`: when the task was made in OmniFocus and when it was last changed there (ISO 8601, on a step too). Each is a word in `keeps`, and so are `project` (its name, and `projectId` when sent) and `folders` (every folder, in order, as a list; one line of text with them joined is not keeping them). Almost every task has these, so the sender's duty is plain: a task moves only to an app whose `keeps` names each one the task has, `folders` only when it has any. Your duty when you name one: save it as sent. Never put the day of the move in `added`, never let your own later edit overwrite `changed`, and never work a due date out from either.
* **H22.** (SDK 1.16) The parts of an OmniFocus action, by the names in its inspector, and where each one goes. "Carried" is sent in the words named. "Stays" is never sent: the whole task stays in OmniFocus, so the part is not lost.

| In OmniFocus | Goes | How |
|---|---|---|
| Title | Carried | `name` |
| Project | Carried | `project`, `folders` |
| Tags | Carried | `tags` |
| Defer | Carried | `start` |
| Planned | Carried | `planned` |
| Due | Carried | `due` |
| Repeat | Carried | `repeats`, `repeatFrom`, `repeatAnchor`, `repeatCatchUp` |
| Duration | Carried | `minutes` |
| Status | Carried | none for an open task; a step says `doneAt` or `droppedAt` |
| Flag | Carried | `flagged` |
| Notifications | Carried | `reminders` |
| Completed | Carried | `doneAt` on a step; a finished task is not moved |
| Dropped | Carried | `droppedAt` on a step; a dropped task is not moved |
| Added | Carried | `added` |
| Changed | Carried | `changed` |
| Note | Carried | `note`, `links` |
| Attachments | Stays | `attachment` is true and `files` gives their names. It moves only when a copy of every file was left (H30) and the receipt proves each one (H32) |
| Subactions | Carried | `steps`, `place`, `inOrder`, `doneWithSteps` |

  Not yet carried, so a task that has it stays too: when a repeat ends, and the styling of a note.
* **H23.** (SDK 1.16) Nothing in the file is lost by saving it. A word your SDK does not know, and the raw value of a word it could not read, are kept in `item.extra` and written back as they came, on steps too, every digit of a long number included. (A value nested over 100 deep is not kept.) `minutes` of 0 stays no estimate, and `minutesAsSet` gives the 0. Your duty: save the item as the SDK encodes it, not only the words you show.
* **H24.** (SDK 1.16) Your app's own fields live beside the item, in `HandOffRecord.own` under your app's name, and are never sent. `HandOffRecord.refresh(saved, with: list)` brings in a new list in one step: matched by id, your fields kept, nothing removed, nothing changed when the list could not be read, and a task moved whole never replaced by an older press. Save its answer whole or not at all. A record leaves only by `removed` and `drops` (H4, H15) or by the user.
* **H25.** (SDK 1.16) The full record. `due`, `start`, `planned` and `flagged` are what counts, wherever it comes from; `own` (`due`, `start`, `planned`, `flagged`, `doneAt`, `droppedAt`) is what is set on the task itself. `own` there with a word missing: it comes from the project or the task around it. No `own`: the sender did not say. `notGiven` says why a word is missing: `unsupported` (this OmniFocus has no such field), `failed` (it could not be had) or `leftOut` (held back on purpose), and `own.due` for one inside `own`; a word named nowhere is empty in OmniFocus. Anything but `unsupported` makes the task not whole (H16). Also `tagRefs` (`id`, `name`, `path`), `projectId`, `inbox`, `tentative` (`id`, `name`, `kind`), `availability` and `repeatSource` (both to show only), `files` (`name`, `kind`, `bytes`) and `linkedFiles` (an address may hold the user's user name: keep it out of logs and reports). A repeat the sender does not recognize is left out and named `failed`, never guessed. A reminder may carry `next`, `snoozed` and `floating`, and instead of `at` or `minutesFromDue` an `offset` with `offsetFrom`: a number whose unit the sender does not know, so show that there is one, never ring it, and the task is not whole. On the list, `partial` true means a task it does not name is neither finished nor withdrawn (no `partial` is no proof that the list is full: absence alone never clears a record), and `source` says what was read. Your duty: never show a missing part as empty when `notGiven` names it, and never write an inherited date as his own.
* **H26.** (SDK 1.16) `item.details(day:)` gives every part as label and words, in the order of OmniFocus's inspector, for your task details. Show at least these rows somewhere for a task that came from OmniFocus; your main screens show what they need.
* **H27.** (SDK 1.16) Say why a list can't be read. While `readHandOff` returns nil, `handOffState(app:macs:)` says which device's list holds the answer back and why: still downloading, can't be opened, cut short, a newer format, a count that does not add up, or one id on two different tasks. Its `plain` is one sentence to show. Change nothing you hold meanwhile (H10).
* **H28.** (SDK 1.16) Show what did not come through. `item.unreadLine` is one line for a task with anything in `unread` (H16), with the names a person knows ("Due", "Note") and never the words of the file; `unreadNames` gives the names alone. Your duty: show it on that task until a list brings the part.
* **H29.** (SDK 1.16) A list must add up. When `count` is not the number of `items`, or two different tasks have one id, one may be missing and would read as withdrawn, so the whole list is unreadable (H10). The very same task twice still reads, once.
* **H30.** (SDK 1.19) An entry in `files` may carry `sha256` (64 lowercase hex digits): the sender has left a copy for your app beside the list, in `Files for <App>/<sha256>` (`handedFilesFolder`), written whole and in place. `attachment` stays true, so an app on an older SDK never has such a task cleared. A file with no `sha256`, a file held back or not read (`notGiven.files`), two files with one name (other capitals, or an accent written another way, is one name on most Mac disks), a name that could leave the folder, or a file on a task inside this one (H20): the task can't be whole, and stays in OmniFocus. The same contents under two names is one copy and two files. Only the sender removes what it left. `linkedFiles` are shown, never copied. The SDK: `leaveFile`, `item.filesToCopy()`.
* **H31.** (SDK 1.19) Copy a task's files only on the user's own press, one task at a time; reading a list copies nothing. Copy each to a temporary name in your app's own folder on this device (never in a cloud drive), read the copy back, check its size and checksum, and give them their names only when all of them are right. Never write over a file, never change an original, and after a stop remove only the very files that try made. A file that is there already, whole, from an earlier try counts as arrived, so pressing again finishes what is missing. One that is not here yet, half here, damaged or slow stops that task and no other: say which file and why. The SDK: `copyFiles(item, from:into:)`, and `checkFiles` after a restart.
* **H32.** (SDK 1.19) A receipt entry names each file you checked: `"files": [{"name", "bytes", "sha256"}]`. Until every one is checked, leave `movedAt` out and put `files` in `unread` (`Taken(item)` does, also for a file that is only named). The sender compares the names, sizes and checksums with what it sent (`filesNotProven`); a receipt with no `files` proves nothing about them. The SDK: `Taken(item, files: proof)`.
* **H33.** (SDK 1.17) Your receipt may say how many tasks of the list it leaves out, and why: `undecided` (the user has not decided in your app yet) and `notHeld` (your own file does not hold them now, or could not say). Whole numbers, left out when 0. Such a task is never in `taken`, however long it waits, so it stays in OmniFocus.
* **H34.** (SDK 1.19) `"takesFiles": true` at the top of your receipt says that your app copies attached files and proves them (H31, H32). Leave it out when it does not; it is not a word for `keeps`. For the sender: offer Move for a task with files only to an app whose newest receipt has that word as a plain true, and clear such a task only when `filesNotProven` finds nothing. An app on SDK 1.17 or 1.18 answers the press of a task with files without naming them, so the press alone is never enough. The SDK: `IntakeRound.run(files:)` writes it, `takesFiles(receipt:)` reads it.
* **H35.** (SDK 1.19) `"noteAt": [120, 480]` in an entry of `files` says where that picture stands in the note: whole numbers, each counted in Unicode scalars from the start of `note` exactly as it is in the list (an accent written apart is one of its own, and a line end of two characters counts as two). The same picture can stand in more than one place. When the note's text holds a stand-in character for each picture (U+FFFC), **that character stays in the text**, it counts as one like any other, and the picture's place is the place of that character: a screen shows the picture instead of it. A sender that takes the stand-ins out must do so first and count afterwards, in the text it sends: the picture then stands before the character at that place, and the length of the note means the end. A place below zero, past the end, or not a whole number is passed over, and a file with no place left is shown under the note. In a note with no text every file is shown under it. A file is never lost, and a task never stays, because of its place. The SDK: `noteWithFiles`.
* **P1.** After writing any file in this spec, post the ping `com.icgforemost.app-changed.<App>`. `<App>` is the app name with letters and digits only. The SDK: `Foremost.ping(.appChanged("Sample App"))`.
* **P2.** On hearing the ping, read the file at once (`Foremost.listen(.foremostChanged("Sample App")) { ... }`). Pings carry no data and need no permission (Darwin notifications on macOS and iOS).
* **P3.** (Your app's duty, tested in your app.) Still read on launch and at least every 20 minutes: a ping is lost while an app is closed. Files stay the truth.

### Built with the task manager in mind (what every app does)
1. Writes its feed whenever its list changes, then pings (F9, P1).
2. Listens for the task manager's ping and reads the done file and hand-off list at once (P2), finishing, reopening, taking or refusing with Undo in the app (D5, H1).
3. Shows, beside each item it sent, whether the task manager ranks it in today's top priorities (part 7, `readRanked`), and an "Open in the task manager" link (`icgforemost://open?id=feed:<App>:<id>`).
4. Has Send Back to the task manager (H5), and asks for calendar time only through calendar requests (part 3).
5. Its tests run `Foremost.conformance` on what it writes, with a planted fault.

## 7. Where the task manager ranks your items (`foremost-ranked-v1`)

Asked for by a source app, Sample App and a source app, so checklist item 3 can be built. the task manager writes `<shared folder>/the task manager/Ranked for <App>.json` whenever its order of your items changes (with the done file), then pings `foremostChanged`:
```json
{"format": "foremost-ranked-v1", "app": "Sample App", "written": "2026-12-21T21:10:00-07:00",
 "items": [{"id": "song-12", "rank": 4, "inTodayTop": true}, {"id": "song-30", "rank": 57, "inTodayTop": false}]}
```
* **R1.** `format`, `app` and `written` (ISO 8601) are always there. Read the newest file from any Mac (as D1); `Foremost.readRanked(app:macs:)` does it.
* **R2.** Each of your feed's ids at most once. `rank` is its place among all of the user's open to-dos in the task manager (1 = do first), missing when it is not ranked. `inTodayTop` is true when it is in today's plan (My Day). Only ids, ranks and true or false: never titles.
* Show it beside each item, for example "Today in the task manager" or "#4 in the task manager", with the Open in the task manager link.

## 8. Changes flow back (`priority-action-v1`, SDK 1.9)

When the user snoozes one of your items in the task manager, gives it a day, changes how long it takes, or checks it off or back on, the task manager asks your app to make the same change, in `Actions for <App>.json` beside the done file. Your app applies each request once and answers in its next feed (F20). the task manager never asks to change a title, a due date or your priority: those are yours (ADR 0002).
```json
{"format": "priority-action-v1", "app": "Sample", "written": "2026-12-22T11:30:00-07:00", "seq": 4, "count": 1,
 "changes": [{"op": "op-5f0c", "kind": "snooze", "id": "song-12", "at": "2026-12-22T11:29:00-07:00",
              "date": "2026-12-26T09:00:00-07:00", "baseRev": "17"}]}
```
* **A1.** `format`, `app`, `written` and `changes` are always there; `count` equals the changes listed; `seq` only goes up (`readChanges` hands it over; the app keeps the last one it handled). Each `op` is 1 to 120 characters, unique in the file and never reused (ADR 0003).
* **A2.** Each change has the item `id`, `at` (ISO 8601) and a `kind`. A kind your SDK doesn't know is answered `rejected`, never ignored.
* **A3.** `snooze` needs `date` (hidden until then). `plan` takes `date`, or none to clear the planned day. `estimate` needs `minutes`, a positive whole number. `complete` and `reopen` take no value.
* **A4.** Apply each `op` once, however often the file is read: an op already answered keeps its answer (`PriorityKit.answer` does this).
* **A5.** Answer every op in the file in your next feed (F20) and keep answering it while it is listed; drop the answer once the task manager drops the op.
* **A6.** When a change has `baseRev` and your item's `rev` is different, don't apply it: answer `conflict` with your current `rev`. the task manager reads the item again and asks again if it still should. Several changes to one item answered in the same look are each compared with the `rev` it had before that look: your own first change never makes the next one a `conflict`.
* **A7.** the task manager keeps each request in the file until your answer arrives (`PriorityKit.outbox`), and after 7 days with no answer shows it as not answered and drops it.
* **A8.** the task manager sends only kinds your feed lists in `acceptsActions` (F19). A request for an item your app doesn't have is answered `rejected`.
* **A9.** A plan request also carries `day`, the planned calendar day as the sender saw it, `"YYYY-MM-DD"` (SDK 1.10.0). Use `day` when it is there: `date` is that day's midnight in the sender's zone, which reads as the day before in a zone west of it or when read as UTC. `Change.plannedDay()` does this. (SDK 1.16) That day is always a day of the ordinary (Gregorian) calendar, whatever calendar the device shows.

