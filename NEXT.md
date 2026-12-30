# NEXT SDK release (collected here, tagged on Monday)

One SDK release a week, on Monday, holds everything below. A fix for something broken ships at once. Apps take it with their next normal release, never a release just for the SDK. Every change here must keep the Backward compatibility rules in README.md.

## Next
- 1.15.0, fixes from the Dec 25 2026 code review (branch sdk-1142, tests FixTests1142). No change to any file format but the new optional hand-off parts (H8 to H10):
  - Hand-offs and ranks ignore a device whose clock is a day ahead (G9), as done files already did.
  - Dates with fractions of a second are read; before, they passed the checker and were then not read (G2).
  - A done file, action list, hand-off or rank is found under either folder name, so an app on the public kit hears what was finished.
  - A failed save never leaves a request marked as started; the chosen folder is opened once; priorityctl --strict checks the same as foremost-check.
  - A word from a newer SDK (a capability, a kind of request, a reason) is no error in the check, and an action list with one unknown kind is still read: that request is answered rejected (G3, A2).
  - `removed` entries are checked for one per id and 30 days (F17). A calendar list is written even when its safety copy can't be (C5).
  - foremost-check and priorityctl doctor know hand-off lists, ranks, requests and receipts, and say so when a format is unknown. With --strict, a feed must be named for its app (F1).
  - An app whose name has no plain letters gets its own ping name (P1). The Python helper refuses a group that is not text.
  - SPEC wording set right for G4, F5, F7, F12, F17, F21, A1, A9, C2, D9, H2, H6. Every rule is now named in a test's own name.
  - New and optional: hand-off items may carry note, links, omnifocus, flagged, priority, priorityFrom, repeats and attachment (H8), and a receipt may say what the app keeps (H9, `keeps`) and that what it took is saved and stays (H11, `saved`). The list names the tasks that were moved, so an app never drops the only copy (H10, `moved`).
  - A hand-off list that is half written, empty, not downloaded, or from a newer format holds the answer for that app instead of being read as empty, unless it has not changed for 60 days (H3, H4). A mark on the list is kept 30 days and never hides a task that was moved.
  - A file date more than an hour ahead is not believed. A receipt is never dated before the move it answers, and what an app gave back or refused is not listed as taken too.
  - A6 says how to answer several changes to one item in the same look: each is compared with the `rev` from before that look (Device2 found an app that did only the first). Wording only; no code change.
  - New and optional: `link` on an entry in `taken` (H12, `Taken(item, link:)`), the same as on its row in the feed, so a moved task is never shown twice when its title changes.
  - Found by moving tasks between four apps in random orders on two Macs. A device that sends a task whole speaks for it until it takes that back, clears it, or 30 days pass, whatever the newest list knows, so an old Wrong App mark, or one pressed the same moment on another device, never takes the only copy (H4). `list.drops(id, movedAt:)` compares a mark with the press saved with your own copy: use it in place of `removed.contains(id)`. A receipt repeats `movedAt`, the press its saved copy answers, and only that clears the task (H13, `Taken(item)` or `Taken(id:at:movedAt:)`). A task filed for another app that has it now is in `removed` with `nowIn` (H14, `HandOffList.nowIn`), so it no longer stays open in both.
  - New and optional: a moved task carries `planned`, the day he planned to do it (H8), and `keeps` may name `planned` (H9). It is its own date, never folded into due or start. A task that has one is moved only to an app whose receipt says it keeps it.
  - `deviceSubfolder`, which the public kit has had, is in this one too, so the two read the same folders: a name an app sets is still the only one read.
  - For later, since each adds a call: `Action.problems` for values over 500 characters (L2), and refusing a feed that drops `acceptsActions` by accident (the Python library's F23).

## 1.14.1
- A family name is out of SPEC, the owner's folder path is out of priorityctl and SPEC G1, and his name is out of a test's name. Tools/public_names_check.py now stops any public push that holds one.
- Feeds no longer stop: a damaged `seq` (overflow), `Extra.decimal` with NaN or infinity, and a finished or removed item stamped in the future. Test FixTests1141.
- `group` set after the item is made is written AA, BB or CC too.
- priorityctl doctor and versions take the folder, or FOREMOST_MACS; there is no built-in path.

## 1.14.0
- F5 groups: group takes A, B, C or 1, 2, 3 too, written AA, BB, CC. F22 `when` withdrawn before it shipped. A field for the kind of thing (family activity, practice, chore) waits for the user's list of ideas.
- H7: hand-off items carry due, start and minutes.
- The Python helper says 1.14.0 (no code change: it never sent `when`). Backward compatibility proved by Tools/sdk-114-compat.sh: a 1.13 app and a 1.14 app each pass the other's check, and both read hand-offs with and without the H7 dates.
- F15 seq floor: feeds, Actions and calendar lists number max(last seq + 1, seconds since 1970), so a file that went missing never restarts at 1 and gets held as older. Seconds since 1970, matching priority-feed.py's 1798137420. Test F15_aFeedWhoseFileWentMissingStillNumbersPastTheLastOne, plant OFP_PLANT_SEQFLOOR. Five tests that expected seq 1, 2 or 40 now check it only grows.
- H6: writeTaken refuses a folder not named for the app, so a receipt can no longer land beside the feed in <shared folder>/ (ten apps did). Test H6 with plant OFP_PLANT_ANYFOLDER. Python foremost_feed_lib.py acks() and its line 442 docstring are the coordinator's file: asked there.
- SPEC: the hand-off receipt path is spelled out, `<shared folder>/<App>/omnifocus-taken.json`, the one place the task manager reads it. Wording only; no code change.

## Released
- 1.13.0: `Taken.done`, so an app can say it finished a task it took over. Optional; apps take it with their next normal release.
