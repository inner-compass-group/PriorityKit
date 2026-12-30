# Taking tasks with TaskIntake

TaskIntake does everything between reading the hand-off list and writing the receipt: it reads the list, keeps every part of each task, saves, reads back what it saved, compares, and only then says "saved". Your app shows the tasks and keeps its own items. It never clears anything in the task manager.

Add two products of this package: `TaskIntake` to your app, and `TaskIntakeChecks` to your tests. `examples/intake/SampleApp.swift` is a whole small app.

## The switch, step by step
1. **Keep your old code running.** Give TaskIntake a book of its own, in your app's own folder on this device, never in a cloud drive:
   `let store = IntakeFileStore(file: home.appendingPathComponent("intake.json"))`. One book for each device.
2. **Run the two side by side on made-up tasks**, with a made-up shared folder. Compare what each saved, field by field. Go on only when nothing differs, or you can say why it does.
3. **Run a round** on launch, on the task manager's ping, every 20 minutes, and after each change, always from a background task:
   `IntakeRound.run(app:shared:receipts:store:shows:make:)`.
4. **In `shows`, name only the parts your screens really show.** A task with any other part stays in the task manager, which is right. The receipt's `keeps` is worked out from this and from what was read back.
5. **In `make`, look for your item by the task's id before you make one.** A round that stopped runs again with the same news. Then call `book.made(id, ownID:, ownLink:)`.
6. **Send every change the user makes through the store:** `store.change { $0.edit(id) { $0.due = day } }`, `finish`, `reopen`, `giveBack`. A part changed this way is theirs, and no later press writes over it.
7. **Take over the tasks you hold already.** A task still in the list comes in by itself; step 5 finds your item. A task that was moved to your app before and is in no list any more does not come in: keep it as you do now.
8. **Take the old code out last**, once your tests pass with it switched off. Only one of the two may write the receipt.

## If the user decides about each task first
The receipt is a promise. Once it names a task the user moved, the task manager may clear its own copy. So when your app has a Keep or Skip step, pass `asksFirst: true`:
* A new task is saved whole and marked `undecided`. The receipt never names it, so the task manager keeps it. `book.undecided` is the list to show.
* **Keep:** save your own item first, then `store.change { $0.accept(id, at: .now) }`, then run a round.
* **Skip:** `store.change { try $0.giveBack(id, why: "not for this app", at: .now) }`. This works even after Move was pressed, because this device never promised anything.
* A newer press of a task that was accepted is not asked about again.
* A task waits as long as the user does. Nothing decides by itself, and the receipt says how many wait (`undecided`).
* The choice is saved on this device only. When devices share your tasks, call `accept` on each once your shared file shows the task was kept, and give a task back only when no device has kept it.

## If your app keeps its tasks in a file several devices share
The book is one for each device. Your own file is another file, and both must hold the task before the receipt says so:
* Save your own file inside `make`, read it back, and throw when that fails. Then nothing goes in the book, no receipt is written, and the next round has the same news.
* Pass `holds`. It is asked for each task just before the receipt is written, in every round, so a task that another device's older file wiped out is not promised any more:

```swift
let result = IntakeRound.run(app: "Sample App", shared: shared, receipts: receipts, store: store, shows: shows,
    holds: { task in savedNow[task.id]?.movedAt == task.item.movedAt && savedNow[task.id] != nil }) { news, book in
        try household.add(news)                      // your own save, which throws when it fails
        savedNow = try household.readBack()          // what the file really holds now, by task id
        for lost in book.records where savedNow[lost.id] == nil { try household.add(lost) }
        savedNow = try household.readBack()
}
```

Compare the parts too, not only the id: `holds` must say no while your file has an older press. Only a plain yes counts. No, nil (not sure), an error, or no answer in 10 seconds for all of them together leaves the task out of the receipt, and it stays in the task manager. So read your file once, before the round asks, as the example does. The receipt says how many were left out (`notHeld`).

### Finished tasks
Tell the book first: `store.change { $0.finish(id, at: .now) }`. Then either:
* **keep the finished task in your file, marked finished** (best): `holds` goes on saying yes, and the task manager hears that it is done; or
* **if your app takes finished tasks out of its file**, answer yes for them: `holds: { task in task.finishedAt != nil || ... }`. The book on this device still has the task whole.

With neither, `holds` says no, nobody hears that it is done, and the task stays open in the task manager. Nothing is lost, but the user sees it again.

## Show the details
`IntakeDetails(record, locale:, timeZone:).rows` gives every part as a label and a text. A part that could not be read says so.

## Test your app
* `TaskIntakeChecks.problems(makeEmpty:reopen:spoil:failNextSave:)` must be empty for your store. Give it all four. `IntakeFileStore` passes already.
* Test one task with every part, one with steps, one with a part that can't be read, a second press after a change in your app, a full disk, and a round stopped half way.
* `Tools/intake-plants.sh` turns on each known mistake and checks that a test fails.

## What it does when something is wrong
* No list, or one that does not add up: nothing changes.
* A saved book that can't be read: it stops, and never starts an empty one over it.
* What was read back is not what was saved, one missing part included: the last good book is put back, and nothing is answered.
* A part that can't be read: its raw value is kept, the press is not answered, and the task stays in the task manager.
* A list that covers only a part never means that a task left.
* A Wrong App mark takes a moved task only when the device where Move was pressed took back that very press. In any doubt your copy stays.
* A task moved to your app can't be given back; the user puts it back in the task manager. Your copy stays until the user finishes or removes it.

## Two presses of Move
A newer press brings the newer parts, never over one the user changed in your app. A part taken away in the task manager goes in your app too, when the task manager says what is set on the task itself (`own`, SDK 1.16). From an older one it stays as it was.
