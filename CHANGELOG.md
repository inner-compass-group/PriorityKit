# Changelog

Versions follow semantic versioning: the middle number for new calls or optional fields, the last for fixes. Format names (`priority-feed-v1` and the others) never change meaning; a breaking change gets a `-v2` format.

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
