# NEXT SDK release (collected here, tagged on Monday)

One SDK release a week, on Monday, holds everything below. A fix for something broken ships at once. Apps take it with their next normal release, never a release just for the SDK. Every change here must keep the Backward compatibility rules in README.md.

## Next
- (none yet)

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
