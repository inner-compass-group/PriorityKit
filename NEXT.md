# NEXT SDK release (collected here, tagged on Monday)

One SDK release a week, on Monday, holds everything below. A fix for something broken ships at once. Apps take it with their next normal release, never a release just for the SDK. Every change here must keep the Backward compatibility rules in README.md.

## 1.19.0

Attached files, and pictures inside a note, can come along with a moved task (H30 to H32, H34, H35). Every new word is optional, every call written for 1.18 builds as it is, and an app that does nothing keeps such tasks in the task manager. Four calls took a new parameter with a default (`FileRef.init`, `Release.init`, `writeTaken`, `IntakeRound.run`): code that holds one of them as a function value names the new parameter.
- Fixed: the receipt of `TaskIntake` answered the press of Move of a task whose files were not proved. It wrote over what `Taken(item)` says. Now the press is left out and `unread` names `files`.
- New: `leaveFile`, `filesToCopy`, `copyFiles`, `checkFiles`, `FilesChecked`, `FileStop`, `Taken(item, files:)` and `filesNotProven`. Nothing is copied when a list is read or in a round.
- New: `files` in `IntakeRound.run` gives the proof for a task. `"takesFiles": true` in the receipt tells a sender, before Move is offered, that the app takes files; `takesFiles(receipt:)` reads it.
- New: `noteAt` in an entry of `files`, and `noteWithFiles` to draw the note with its pictures.
- `TaskIntakeChecks` checks files on the app's own store. An app that copies the source files needs the new `HandedFiles.swift`.
- A sender must not clear a task with files on the press alone: 1.17 and 1.18 answer it without naming the files (Samples/receipt-1.18-files.json).
- Not in it: files on a task inside a task. Such a task stays whole in the task manager.
- The only copy goes when the device that pressed takes that very press back, and on nothing else. It stays when its press is not known and when the user changed it in the app.
- Known, for 1.19.1: after such a take-back, a device that still holds an older list naming the move can mark the task "only copy" again while it is open in the task manager (a copy that stays too long, never a lost one). Picture places are not moved when the user changes the note (INTAKE.md says how to draw it then). `copyFiles` trusts its own temporary copies and `leaveFile` its own checksum names: another program writing to those very files at that moment is not seen.

## 1.18.0

A fix in `TaskIntake`. The hand-off list and the receipt are the same as before, and no public name was removed or changed.
- Fixed: a repeating task finished in an app was answered as finished for good. Its next turn, with the same id and later dates, is now open and answered `"done": false`. A list written before the finish never opens it.
- New: `IntakeTurn`, `IntakeStays` (why a task stayed as it was), `record.turn`, `finishedTurn`, `droppedHere` and `stays`; `book.finish(_:at:turn:)`, `drop(_:at:turn:)`, `reopen(_:at:)` and `agree(with:)`; `IntakeNews.nextTurn`.
- An open repeating task takes the dates of a later turn with no new press of Move. A date the user set stays.
- The saved record has one new word, `turns`. 1.17 keeps it as it came, but still has the fault.
- `TaskIntakeChecks` tests all of this on the app's own store. An app that copies the source files needs the new `IntakeTurn.swift`.

## 1.17.0

Two new products, `TaskIntake` and `TaskIntakeChecks`, and INTAKE.md. One new rule (H33): a receipt may say how many tasks it leaves out, `undecided` and `notHeld`. Both are optional, and older readers pass over them. Nothing apps use already changes.
- One shared part between reading the hand-off list and writing the receipt. It saves the whole task through its own coding, so a part added later is kept too.
- A newer press takes away a part that was taken away in the task manager when the list says what is set on the task itself (`own`); never one changed in the app.
- The receipt promises only what is true: with `asksFirst` a task the user has not decided about is never named, and `holds` leaves out one the app's own file does not hold.
- A moved task leaves the book only when the device that pressed took that press back (H15), and a partial list never says a task left (H25).
- Left for later: a mark that tells an app its task was put back in OmniFocus; one id for each press of Move, with a checksum; the contents of attached files.

## 1.16.0

Old and new read each other both ways: every new word is optional, and fixed sample files from 1.13, 1.14 and 1.15 are read by the 1.16 reader
and the other way round (Samples/, Tests/PriorityKitTests/OldAndNewFilesTests.swift, OldAndNewReceiptsTests.swift).
- H15: only the device where Move was pressed can release that press. `HandOffList.drops(id, movedAt:pressedOn:sawMoved:)`; the reader hands
  over `pressedOn`, matched by the press's time. A Wrong App entry may carry `tookBack`, and a list may say `kit`.
- H16: whole or not at all. `HandOffItem.unread` names each word that was in the list and could not be read; its press is not answered and
  the receipt entry says `unread`.
- Ten problems from the Dec 30 2026 break test (tests ProblemTests, BreakTestMore, ManyTasksTests with 6,000 made-up tasks, BadMomentTests). No file changes its format:
  1 a lost part is never answered for (H16 already did this); 2 a day with no time reads as 5 PM that day (due, start, planned; the checker still asks for full dates);
  3 a planned day is the same day on a Thai, Japanese, Hebrew or Islamic calendar (A9); 4 a list that does not add up is unreadable (H29);
  5 a half written done, rank or request file is waited for, not replaced by an older one (D7); 6 a failed write puts the earlier file back (G5);
  7 the newer list's words win for one press, and 8 a fast clock never wins a moved task (G9); 9 a shortcut to a folder shares its line of writes;
  10 the checker names every broken part of a task and of a receipt.
- An eleventh, found by the same made-up tasks on a Mac: a feed with extra fields, and every calendar list, dropped an unseen mark (U+FEFF) at the start of a title, note or place. Fixed.
- New: `handOffState` says why a hand-off list can't be read (H27); `item.unreadLine` and `unreadNames` name what did not come through (H28).
- From a second review (tests SecondReviewTests): a task with no title in the list, or with how a repeat runs and no rule, is not whole; a long number in a word this kit does not know keeps every digit; steps nested far past the limit never use up the reader's room.
- Left for a later format change: a checksum of each task's contents.
- H17 to H26: reminders, dates that follow the time zone, how a repeat runs, tasks inside a task, added and changed, tag ids, inbox, what is set on the task itself (`own`),
  raw values kept, a record for the app's own fields (`HandOffRecord`), and one details list (`details(day:)`).
- `project` and `folders` are two words in `keeps` (H21).
- Not in it, so a task that has one stays in OmniFocus: the contents of attached files (next version), when a repeat ends, and the styling of a note.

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
