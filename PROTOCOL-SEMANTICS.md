# What each field means

SPEC.md holds the rules; this page says what the values mean, so two apps never read one field two ways.

## Priority
`priority` 1 to 5 is the app's own judgment, and **1 is the most important**. the task manager uses it as one input to the global rank (ADR 0002); it never writes it back.

## Four kinds of date, never mixed
| Field | Means | Who sets it |
|---|---|---|
| `due` | A true deadline with a consequence if missed. | The app |
| `flagged` + `flagDate` | Good to do by this day; a goal, not a deadline. | The app |
| planned date (1.9, priority-action-v1) | The day the user plans to do it. | the task manager |
| snooze (1.9) | Hidden from the task manager until this time; the app may show it as it likes. | the task manager |

A finish-by date that only says "it would be good" is a flagDate, never due.

## Finished, removed, gone
- In `finishedHere` (F12): done inside the app. the task manager shows it as done with its time.
- In `removed` (F17): taken away without being done. the task manager shows it as gone, never as done.
- Missing from the list with neither: the task manager treats it as gone and, past the mass-drop guard (F15), holds the list instead.

## Done files
An entry with `undone: false` means the user checked it off in the task manager; `undone: true` takes that back. Act on each entry once, by its id and time (`PriorityKit.key`). `ping` is a check mark only; send it back, never act on it.

## seq, count, checksum
`seq` only goes up. A lower seq than the last good one means an older copy came back (a cloud drive, a second Mac) and is ignored. `count` and `checksum` prove the file wasn't cut short.

## Capabilities
the task manager offers an action on an app's item only when the app lists it: no `"done"`, no "also done in the app" promise; no `"actions"` (1.8), no snooze or plan date sent back.

## Time
Every date is ISO 8601 with a zone. A date alone means 5 PM local that day (reader leniency only; write full dates).
