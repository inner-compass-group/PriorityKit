# Who owns each field

The owner is the only one who changes a field. Anyone else asks the owner (1.9: an action), and the owner answers applied, refused or conflict.

| Field | Owner | Notes |
|---|---|---|
| item `id` | The app | Never reused, never changed (G4). |
| `title`, `note`, `link`, `minutes`, `group` | The app | the task manager may shorten for display only. |
| `priority` 1 to 5 | The app | |
| `due`, `flagged`, `flagDate` | The app | |
| `restricted` | The app | Restricted titles stay on the user's device and never go to an AI service. |
| open or finished in the app (`finishedHere`, `removed`) | The app | |
| checked off in the task manager (done file) | the task manager | The app decides to finish its own item; it reports back in `finishedHere`. |
| global rank, My Day, Top 3 | the task manager | Sent back read only in `Ranked for <App>.json`. |
| planned date, snooze, reorder (1.9) | the task manager | Sent as actions; the app may apply them to its own view. |
| calendar events | the task manager | The only calendar writer. Apps ask with calendar-requests-v1. |
| `seq`, `count`, `checksum`, `sdk`, `pingEcho`, `protocolVersion`, `capabilities` | The SDK | Never written by hand (script apps follow SPEC exactly). |
| `ping` in done files | the task manager | |
