# Changelog

Versions follow semantic versioning: the middle number for new calls or optional fields, the last for fixes. Format names (`priority-feed-v1` and the others) never change meaning; a breaking change gets a `-v2` format.

## 1.19.0
- Attached files, and pictures inside a note, can come along with a moved task (H30 to H32, H34, H35). New: `leaveFile`, `filesToCopy`, `copyFiles`, `checkFiles`, `FilesChecked`, `FileStop`, `Taken(item, files:)`, `filesNotProven`, `takesFiles`, `noteAt` and `noteWithFiles`; `files` in `IntakeRound.run` gives the proof for a task. Nothing is copied when a list is read or in a round, only when the user pressed for it, and a task whose files are not all proved stays whole in the task manager. Fixed: the receipt of `TaskIntake` answered the press of Move of a task whose files were not proved. Fixed: a copy that became the only one now goes when the device that pressed takes that very press back, and on nothing else; it stays when its press is not known or the user changed it in the app. Fixed: the Python helper never writes a lower protocol number over a higher one. `TaskIntakeChecks` checks files on your app's own store. Every new word is optional, no file changes its format, and every call written for 1.18 builds as it is, except code that holds `FileRef.init`, `Release.init`, `writeTaken` or `IntakeRound.run` as a function value. An app that copies the source files needs the new file `HandedFiles.swift`. Not in it: files on a task inside a task; such a task stays whole in the task manager.

## 1.18.0
- Fixed in `TaskIntake`: a repeating task that was finished in an app was answered as finished for good. Its next turn, with the same id and later dates, is now open again and answered `"done": false`; a list written before the finish never opens it. New: `IntakeTurn`, `IntakeStays` (why a task stayed as it was), `record.turn`, `finishedTurn`, `droppedHere` and `stays`, `book.finish(_:at:turn:)`, `drop(_:at:turn:)`, `reopen(_:at:)` and `agree(with:)`, and `IntakeNews.nextTurn`. An open repeating task takes the dates of a later turn with no new press of Move; dates the user set stay. The saved record has one new word, `turns`, which 1.17 keeps as it came. `TaskIntakeChecks` tests all of this on your app's own store. The hand-off list and the receipt are the same as before, and no public name was removed or changed. An app that copies the source files needs the new file `IntakeTurn.swift`.

## 1.17.0
- New: `TaskIntake`, one shared part that takes tasks for any app. It reads the hand-off list, saves every part of each task, reads back what it saved, compares, and only then says "saved" in the receipt. When anything is missing it stops and puts the last good copy back, so nothing is cleared. An app that asks its user about each task can hold the answer back until the user decides, and an app that keeps its tasks in a file several devices share is asked, before each answer, whether that file holds the task; only a plain yes counts. The receipt can say how many tasks were left out and why (H33). `TaskIntakeChecks` tests an app's own store. INTAKE.md says how an app switches to it, with its old code running beside it first. Both are optional: nothing changes for an app that does not add them, and no file changes its format. Not in it: the contents of attached files.

## 1.16.0
- A handed task now carries every part the task manager can read: project and folders, steps inside a task, how a repeat runs, reminders, dates that follow the time zone, when it was added and changed, tag ids and inbox. `keeps` has a word for each. A part that can't be read is named, its raw value is kept, and the task stays where it is. A task with no title, or with repeat settings and no repeat rule, counts as not whole. New: `handOffState` says why a hand-off list can't be read, and `unreadLine` names the parts that did not come through. Fixes for full disks, half written files, wrong clocks, days with no time and planned days on other calendars. Not in it: the contents of attached files, when a repeat ends, and the styling of a note; a task with one of these stays where it is. No file changes its format, and older apps read everything as before.

## 1.15.0
- Hand-offs can carry a whole task: its note, links, flag, priority and a link back (H8). A receipt can say what the app keeps, that it is saved, and which item each task became (H9, H11, H12), and the list names tasks that were moved so the only copy is never dropped (H10). A receipt says which move it answers, and only that clears the task (H13). When a task is filed for another app that has it now, the first app is told (H14), and an old wrong app mark never takes a task moved since (H4). All of it is optional, and an app on 1.14 keeps working as it is. Fixes: dates with fractions of a second are read, a half written or newer list is never taken as empty, a clock that runs a day ahead is ignored, and a done file is found under either folder name.

Also in 1.15.0: an app holding a moved task with a part it cannot keep says so and the task stays where it was; a second press never writes over a part changed in the app since the first; a "wrong app" mark made on one device is honoured on every device; a list read before a clear never opens the cleared task again.

Not proven yet, said plainly: handing a task over between two computers has a known open case in our combined test (a held task that is not shown, in a few random orders that start from an old saved list; nothing was lost). Handing tasks over stays off by default. Do not read 1.15.0 as "moving a task is safe". Fixes for it come as 1.15.1.

## 1.14.1
- A fix. Feeds no longer stop when the last file holds a damaged number, when a device clock ran ahead, or when an extra value is not a number; a group set after an item is made is written in its full form; priorityctl takes the folder to look in. Wording in the docs is cleaned up. Backward compatible with 1.13 and 1.14.0.

## 1.14.0
- Apps can put each to-do in one of three groups as A, B, C or 1, 2, 3 (written AA, BB, CC as before); hand-off items carry their due date, start date and estimate (H7); feeds never restart their numbering after a lost file (F15); receipts are refused outside the app's own folder (H6). All optional: apps on 1.13.0 keep working and take 1.14 with their next normal release.

## 1.13.0
- Swift apps can tell ICG Foremost they finished a task they took: Taken(id:at:done:), done defaults to false, so existing calls write the same file as 1.12.2 (found by the Master Coordinator; the Python helper already wrote it).

## 1.12.2
- Apps that copy the SDK without its Tests folder load again: the test target is declared only where Tests/PriorityKitTests exists (found by Each One). The Python helper in the tag now says the tag's version (found by SP Resize).

## 1.12.1
- 1.12.1: calendar requests read the last seq inside the file queue and time limit, so a hung drive times out and two writers never share a seq. 1.12.0: failure safety: a durable applied log so a change is never applied twice after a crash (AppliedLog), one handler for done files and actions (Mutator), read states that tell missing, downloading, invalid and timed out apart (doneState), conflicted copies reported (G8), and a wrong clock never winning (G9).

## 1.11.0
- calendar requests keep the list they replace as a last-good copy (C5), and carry seq, count and the events taken back on purpose (C6), so a list cut short or emptied by mistake never takes events off the calendar.

## 1.10.1
- 1.10.1 (with 1.10.0): feed items may carry start and planned (F21); plan requests carry the sender's calendar day (A9, Change.plannedDay); Python helper reads and answers requests (read_changes, planned_day, answer).

## 1.9.0
- Changes flow back: the task manager sends a new start (snooze) or planned day to apps that list acceptsActions; apps answer in acks (applied, rejected, conflict) and give each item a rev. SPEC part 8, rules A1 to A8.

## 1.8.0
- D9: done files name the newest SDK (`latestSdk`); `sdkUpdate` and `sdkUpdateLine`; `writeFeed` leaves `<App> sdk-update.txt` while behind; `priorityctl validate` and `foremost-check` fail with "SDK behind".

## 1.7.0
- F15: `seq`, `count` and `checksum` in every feed; readers hold a list that is older, cut short, or loses most items at once.
- F16: `protocolVersion` and `capabilities`. F17: `removed` items.
- `priorityctl` (validate, doctor, versions, ping). PROTOCOL-SEMANTICS.md and DATA-OWNERSHIP.md.

## 1.6.0
- F13: every feed names the SDK that wrote it. D8 and F14: a round-trip check echoed in the next feed.

## 1.5.0
- F12: `finishedHere`, to-dos finished inside the source app.

## Earlier
- Feeds, done files, calendar requests, links, pings, hand-offs and ranks; the conformance checker.

First public release: 1.8.0. The field `restricted` (F5) had another name before the public release; the reference task manager reads both.
