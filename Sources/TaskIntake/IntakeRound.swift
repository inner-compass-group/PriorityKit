import Foundation
#if canImport(ForemostTwoWay)
import ForemostTwoWay
import PriorityKit
#endif

/// Why a round stopped. Nothing here holds a title, a note or a path.
public enum IntakeStop: Error, Equatable, Sendable, CaseIterable {
    case bookUnreadable, noList, itemsNotMade, taskLost, notSaved, notReadBack, readBackDiffers, noReceipt, insideARound
    public var why: String {
        switch self {
        case .bookUnreadable: "The saved tasks could not be read, so nothing was changed."
        case .noList: "There is no hand-off list to read now, so nothing was changed."
        case .itemsNotMade: "The app could not make its own items, so nothing was saved."
        case .taskLost: "The app took a moved task out of the book, so nothing was saved."
        case .notSaved: "The tasks could not be saved. The last good copy was kept."
        case .notReadBack: "The tasks were saved but could not be read back. The last good copy was kept."
        case .readBackDiffers: "What was read back is not what was saved. The last good copy was kept."
        case .noReceipt: "The tasks are saved, but the receipt could not be written. The next round writes it."
        case .insideARound: "A round was already running here."
        }
    }
}

/// How a round went: counts, and the reason when it stopped.
public struct IntakeResult: Equatable, Sendable {
    /// Taken, given newer parts, dropped (Wrong App or another app), left the list, newly the only copy, refused, left alone (two tasks with one
    /// id), named as moved but not in this device's book, and held in all.
    public var taken = 0, newer = 0, dropped = 0, left = 0, onlyCopies = 0, refused = 0, leftAlone = 0, movedElsewhere = 0, held = 0
    /// Tasks with a part that could not be read. Their press of Move is not answered, so the task manager keeps them.
    public var unreadable = 0
    /// Not in the receipt: tasks the user has not decided about, and tasks your own file did not hold just before it was written (`holds`).
    public var undecided = 0, notHeld = 0
    /// What the receipt said the app keeps (H9).
    public var keeps: Set<PriorityKit.HandOffField> = []
    /// True when a receipt that says `saved` was written.
    public var saved = false
    /// nil: the whole round ran.
    public var stopped: IntakeStop?
}

/// What goes in the receipt, worked out from the book that was read back.
public struct IntakeReceipt: Equatable, Sendable {
    public var taken: [PriorityKit.Taken], givenBack: [PriorityKit.GivenBack], refused: [PriorityKit.GivenBack], sentCount: Int?
    public var keeps: Set<PriorityKit.HandOffField>, saved: Bool

    /// How many tasks the list names now that `taken` leaves out, and why (H33). With `taken` they make up every task held here that the list names.
    public var undecided = 0, notHeld = 0
    /// The app passed `files`, so it can take a task with attached files (H34).
    public var takesFiles = false

    /// Names only tasks that a hand-off list names now, in `items` or in `moved` (H2), that the user took, and that your own file holds.
    init(_ book: IntakeBook, list: PriorityKit.HandOffList, shows: Set<PriorityKit.HandOffField>, holds: (IntakeRecord) throws -> Bool? = { _ in true }, holdsWithin: Double = 10,
         files: ((IntakeRecord) throws -> PriorityKit.FilesChecked?)? = nil) {
        let named = Set(list.items.map(\.id)).union(list.moved.map(\.id))
        let here = book.records.filter { named.contains($0.id) }, mine = here.filter { !$0.undecided || Plant.namesUndecided.isOn }
        // Only a plain yes, in time, counts. An error, "not sure" (nil) or an answer that comes too late leaves the task out, and once the time is
        // up the rest are not asked: the next round asks again.
        let clock = ContinuousClock(), limit = clock.now + .seconds(holdsWithin), unsure = Plant.unsureIsYes.isOn
        let held = mine.filter { r in
            if Plant.noWait.isOn { return true }
            guard clock.now < limit || unsure else { return false }
            guard let yes = try? holds(r) else { return unsure }
            return yes && (clock.now < limit || unsure)
        }
        // Asked last, only for a moved task with files that can all be proved, and in what is left of the same time. No answer, an error or a late one is no proof.
        func proof(_ r: IntakeRecord) -> PriorityKit.FilesChecked? {
            guard let files, r.item.movedAt != nil, let want = try? r.item.filesToCopy(), !want.isEmpty, clock.now < limit, let p = try? files(r), clock.now < limit else { return nil }
            return p
        }
        if !Plant.silentCounts.isOn { undecided = here.count - mine.count; notHeld = mine.count - held.count }
        taken = held.map { r in
            // H13: with a part missing that the task manager still has, the press is not answered, and nothing is cleared.
            // `Taken(item)` names every step held here too, or a task with steps could never be cleared (H20). It leaves the press out as well, and names
            // "files", when the task has files and nothing proves they are here (H32): what it says is added to, never written over.
            let done = r.finishedAt != nil, proof = proof(r)
            var t = proof.map { PriorityKit.Taken(r.item, files: $0, at: r.savedAt, done: done, link: r.ownLink) } ?? PriorityKit.Taken(r.item, at: r.savedAt, done: done, link: r.ownLink)
            let filesMissing = t.unread.contains("files")
            t.movedAt = r.unreadable.isEmpty && !filesMissing ? r.item.movedAt : nil; t.unread = r.unreadable.union(filesMissing ? ["files"] : []).sorted()
            if Plant.filesPromised.isOn || Plant.oldProof.isOn && proof?.task == r.id { t.movedAt = r.unreadable.isEmpty ? r.item.movedAt : nil; t.unread = r.unreadable.sorted() }
            if Plant.noStepNames.isOn { t.steps = [] }; return t
        }
        takesFiles = files != nil || Plant.takesFilesAlways.isOn
        givenBack = book.givenBack.map { .init(id: $0.id, at: $0.at, why: $0.why) }; refused = book.refused.map { .init(id: $0.id, at: $0.at, why: $0.why) }
        sentCount = book.lastCount; keeps = Self.keeps(shows: shows, book: book, list: list); saved = true
    }

    /// H9: a field the app shows, and that the book holds for every task that came with it.
    static func keeps(shows: Set<PriorityKit.HandOffField>, book: IntakeBook, list: PriorityKit.HandOffList) -> Set<PriorityKit.HandOffField> {
        if Plant.keepsAll.isOn { return Set(PriorityKit.HandOffField.allCases) }
        let sent = Dictionary(list.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out = shows
        for r in book.records {
            let have = r.item.parts, came = r.came.union(sent[r.id]?.parts ?? []), bad = Set(r.unreadable.map(IntakeParts.part)), edited = Set(r.editedHere.map(IntakeParts.part))
            out = out.filter { field in
                let word = field.rawValue, part = IntakeParts.part(of: word)
                return !bad.contains(part) && (have.contains(word) || edited.contains(part) || !came.contains(word))
            }
        }
        return out
    }

    /// Writes it as "omnifocus-taken.json" in the app's own folder, `<shared folder>/<App>/` (H6), then tells the task manager (P1).
    public func write(app: String, to folder: URL, seconds: Double = 10) throws {
        try PriorityKit.writeTaken(app: app, taken: taken, givenBack: givenBack, refused: refused, sentCount: sentCount, keeps: Array(keeps), saved: saved,
                                   undecided: undecided > 0 ? undecided : nil, notHeld: notHeld > 0 ? notHeld : nil, takesFiles: takesFiles, to: folder, seconds: seconds)
        PriorityKit.ping(.appChanged(app))
    }
}

public enum IntakeRound {
    /// The whole round, from the hand-off list to the receipt. It waits for the disk, so call it from a background task (G4): on launch, on the
    /// task manager's ping, every 20 minutes (P3), and after each `store.change`, so the receipt says what is true now.
    /// - shared: the folder both apps share. receipts: your app's own folder in it, `<shared folder>/<App>/`.
    /// - shows: the parts your screens show. What the receipt says you keep is worked out from this and from what was read back.
    /// - asksFirst: true when the user decides about each task in your app. A new one is then saved as `undecided`, and the receipt never names it,
    ///   so the task manager keeps it, until you call `book.accept`. Tasks held already are not asked about again.
    /// - holds: asked for each task just before the receipt is written: does your own file, read back now, hold this task with these parts?
    ///   Only a plain yes names it in the receipt. A no, nil (not sure), an error, or no answer within `holdsWithin` seconds for all of them together
    ///   leaves it out, so the task manager keeps it. For a file that several devices share, or that can be put back.
    /// - files: how your app takes attached files (SDK 1.19). Asked for each moved task that has files, just before the receipt is written: the proof from
    ///   `copyFiles` when the user pressed for it, or from `checkFiles` after a restart, or nil when they are not all here. Copy nothing in it (H31): have
    ///   the proof ready, or check what is there. A proof says what was in the folder when it was made, so use one from `copyFiles` only in the round
    ///   of that press and call `checkFiles` in every other, as INTAKE.md does: a file taken out since is then seen. It shares `holdsWithin` with `holds`. Without proof of this very press the receipt does not answer
    ///   the press, and the task stays whole in the task manager. Leave it out and every task with files stays there; the receipt says which it is (H34).
    /// - refuse: why your app won't take a new task, or nil to take it.
    /// - make: make, change or take away your own items for `news`, and note them in the book with `book.made`. A round that stops after this runs
    ///   again with the same news, so look for an item by the task's id before you make one.
    public static func run(app: String, shared: URL, receipts: URL, store: some IntakeStore, shows: Set<PriorityKit.HandOffField>, now: Date = .now, asksFirst: Bool = false,
                           refuse: (PriorityKit.HandOffItem) -> String? = { _ in nil }, holds: (IntakeRecord) throws -> Bool? = { _ in true }, holdsWithin: Double = 10,
                           files: ((IntakeRecord) throws -> PriorityKit.FilesChecked?)? = nil, make: ([IntakeNews], inout IntakeBook) throws -> Void) -> IntakeResult {
        run(store: store, shows: shows, now: now, asksFirst: asksFirst, read: { IntakeReading.read(app: app, shared: shared) }, write: { try $0.write(app: app, to: receipts) },
            refuse: refuse, holds: holds, holdsWithin: holdsWithin, files: files, make: make)
    }

    /// The same round with your own way to read the list and write the receipt, for tests.
    public static func run(store: some IntakeStore, shows: Set<PriorityKit.HandOffField>, now: Date, asksFirst: Bool = false, read: () -> IntakeReading, write: (IntakeReceipt) throws -> Void,
                           refuse: (PriorityKit.HandOffItem) -> String? = { _ in nil }, holds: (IntakeRecord) throws -> Bool? = { _ in true }, holdsWithin: Double = 10,
                           files: ((IntakeRecord) throws -> PriorityKit.FilesChecked?)? = nil, make: ([IntakeNews], inout IntakeBook) throws -> Void) -> IntakeResult {
        walk(store: store, shows: shows, now: now, asksFirst: asksFirst, read: read, write: write, refuse: refuse, holds: holds, holdsWithin: holdsWithin, files: files, make: make, stopsAfter: nil) ?? IntakeResult()
    }

    /// The steps, in order. `stopsAfter` is for the tests: the app is stopped right after that step, with nothing tidied up, and nil comes back.
    enum Step: CaseIterable { case load, read, merge, make, save, loadAgain, compare, receipt }

    static func walk(store: some IntakeStore, shows: Set<PriorityKit.HandOffField>, now: Date, asksFirst: Bool = false, read: () -> IntakeReading, write: (IntakeReceipt) throws -> Void,
                     refuse: (PriorityKit.HandOffItem) -> String?, holds: (IntakeRecord) throws -> Bool? = { _ in true }, holdsWithin: Double = 10, files: ((IntakeRecord) throws -> PriorityKit.FilesChecked?)? = nil, make: ([IntakeNews], inout IntakeBook) throws -> Void, stopsAfter: Step?) -> IntakeResult? {
        let run = { () -> IntakeResult? in
            var result = IntakeResult()
            func stop(_ s: IntakeStop) -> IntakeResult { result.stopped = s; return result }

            guard let old = Self.read(store) else { return stop(.bookUnreadable) }
            result.held = old.records.count
            if stopsAfter == .load { return nil }

            let reading = read()
            if stopsAfter == .read { return nil }

            let merge = IntakeMerge.merge(reading.list, into: old, notes: reading.notes, now: now, asksFirst: asksFirst, refuse: refuse)
            guard let list = reading.list else {
                // Nothing changed, so there is nothing to save or say. (With the mistake NOLISTCLEARS planted, there is.)
                if !merge.book.matches(old) { _ = save(merge.book, over: old, in: store) }
                return stop(.noList)
            }
            if stopsAfter == .merge { return nil }

            var book = merge.book
            do { try make(merge.news, &book) } catch { return stop(.itemsNotMade) }
            // Your code may let go of a task with `remove` or `giveBack`, which have their own rules, but a task moved here never just goes missing.
            let kept = Dictionary(book.records.map { ($0.id, $0.item.movedAt) }, uniquingKeysWith: { a, _ in a }), removed = Set((book.letGo + book.givenBack).map(\.id))
            let safe = merge.book.records.allSatisfy { r in !(r.onlyCopy || r.item.movedAt != nil) || kept[r.id] == .some(r.item.movedAt) || removed.contains(r.id) }
            guard safe, !book.isDamaged else { return stop(.taskLost) }
            if stopsAfter == .make { return nil }

            var back = book
            if Plant.saysSaved.isOn { try? store.save(book) } else {
                do { try store.save(book) } catch { putBack(old, in: store); return stop(.notSaved) }
                if stopsAfter == .save { return nil }
                guard case .book(let read)? = try? store.load() else { putBack(old, in: store); return stop(.notReadBack) }
                back = read
                if stopsAfter == .loadAgain { return nil }
                guard back.matches(book) else { putBack(old, in: store); return stop(.readBackDiffers) }
                if stopsAfter == .compare { return nil }
            }

            let receipt = IntakeReceipt(back, list: list, shows: shows, holds: holds, holdsWithin: holdsWithin, files: files)
            for n in merge.news {
                switch n {
                case .new: result.taken += 1
                case .newerParts: result.newer += 1
                case .onlyCopy: result.onlyCopies += 1
                case .dropped: result.dropped += 1
                case .left: result.left += 1
                }
            }
            result.refused = merge.refused; result.leftAlone = merge.leftAlone; result.movedElsewhere = merge.movedElsewhere
            result.held = back.records.count; result.undecided = receipt.undecided; result.notHeld = receipt.notHeld; result.unreadable = back.records.filter { !$0.unreadable.isEmpty }.count
            do { try write(receipt) } catch { return stop(.noReceipt) }
            result.keeps = receipt.keeps; result.saved = receipt.saved
            return stopsAfter == .receipt ? nil : result
        }
        // The gate says no only when this was called from inside a round.
        do { return try IntakeGate.alone(store.gate, run) } catch { var r = IntakeResult(); r.stopped = .insideARound; return r }
    }

    /// The saved book, an empty one when nothing was ever saved, or nil when it can't be read or trusted.
    static func read(_ store: some IntakeStore) -> IntakeBook? {
        do {
            switch try store.load() {
            case .nothingYet: return IntakeBook()
            case .book(let b): return b.isDamaged ? nil : b
            }
        } catch { return Plant.emptyBook.isOn ? IntakeBook() : nil }
    }
    /// Saves, reads back and compares. On any trouble the old book is put back, and the reason returned.
    static func save(_ book: IntakeBook, over old: IntakeBook, in store: some IntakeStore) -> IntakeStop? {
        if book.isDamaged { return .taskLost }
        do { try store.save(book) } catch { putBack(old, in: store); return .notSaved }
        guard case .book(let back)? = try? store.load() else { putBack(old, in: store); return .notReadBack }
        guard back.matches(book) else { putBack(old, in: store); return .readBackDiffers }
        return nil
    }
    /// After a failed save: the last good book, unless it is still there.
    static func putBack(_ old: IntakeBook, in store: some IntakeStore) {
        if case .book(let b)? = try? store.load(), b.matches(old) { return }
        if old == IntakeBook(), case .nothingYet? = try? store.load() { return }
        try? store.save(old)
    }
}
