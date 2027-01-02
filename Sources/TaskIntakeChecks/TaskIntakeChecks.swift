import Foundation
#if canImport(TaskIntake)
import ForemostTwoWay
import PriorityKit
import TaskIntake
#endif

/// Checks an app runs on ITS OWN store, from any test tool. Made-up tasks only, in a temporary folder that is taken away afterwards.
///
///     #expect(TaskIntakeChecks.problems(makeEmpty: { try MyStore(folder: newFolder()) }).isEmpty)
public enum TaskIntakeChecks {
    /// What is wrong with a store, in plain words; empty when all is well. No task text is ever in a problem.
    /// - makeEmpty: a new store with nothing saved in it, each time it is called.
    /// - reopen: the same saved book through a new store, as after the app was closed and opened. Give this, or a store that only remembers in memory passes.
    /// - spoil: damages what is saved, so that it can't be read (a few wrong bytes in the file). Without it, telling "unreadable" from "empty" is NOT checked.
    /// - failNextSave: makes the next save stop part way with an error (a full disk). Without it, only a save the round itself sees fail is checked.
    public static func problems<S: IntakeStore>(makeEmpty: () throws -> S, reopen: (S) throws -> S = { $0 }, spoil: ((S) throws -> Void)? = nil,
                                                failNextSave: ((S) throws -> Void)? = nil) -> [String] {
        var out: [String] = []
        func part(_ name: String, _ work: () throws -> Void) { do { try work() } catch { out.append("\(name): the store threw an error where it should have worked") } }
        func say(_ ok: Bool, _ words: String) { if !ok, !out.contains(words) { out.append(words) } }
        func book(_ s: S) throws -> IntakeBook? { if case .book(let b) = try reopen(s).load() { b } else { nil } }

        part("Empty") {
            let s = try makeEmpty()
            say(try s.load() == .nothingYet, "Empty: a store with nothing saved must answer nothingYet")
            try s.save(IntakeBook())
            say(try book(s) == IntakeBook(), "Empty: a saved book with no tasks must come back as a book, not as nothing saved")
        }
        part("Exact") {
            let s = try makeEmpty(), full = MadeUp.book
            try s.save(full)
            guard let back = try book(s) else { return say(false, "Exact: a saved book came back as nothing saved") }
            differences(full, back).forEach { say(false, "Exact: \($0) came back different") }
            say(back.matches(full), "Exact: the book that came back is not the one that was saved")
            // A smaller book over a larger one leaves nothing of the larger one behind.
            let small = IntakeBook(records: [full.records[1]], lastCount: 1)
            try s.save(small); say(try book(s)?.matches(small) == true, "Exact: a smaller book saved over a larger one did not come back exactly")
            let many = IntakeBook(records: (0..<300).map { MadeUp.record("many-\($0)") }, lastCount: 300)
            try s.save(many); say(try book(s)?.matches(many) == true, "Exact: 300 tasks did not come back exactly, in order")
        }
        if let spoil {
            part("Unreadable") {
                let s = try makeEmpty(); try s.save(MadeUp.book); try spoil(s)
                func unreadable() -> Bool { do { _ = try reopen(s).load(); return false } catch { return true } }
                say(unreadable(), "Unreadable: a damaged book must be an error, never nothing saved and never a smaller book")
                let world = try World(); defer { world.close() }
                try world.write(items: [MadeUp.title("a")], at: 1)
                let r = IntakeRound.run(store: try reopen(s), shows: all, now: world.time(2), read: world.read, write: { _ in say(false, "Unreadable: a receipt was written though the book could not be read") }, make: { _, _ in })
                say(r.stopped == .bookUnreadable, "Unreadable: the round must stop when the book can't be read")
                say(unreadable(), "Unreadable: the damaged book was written over")
            }
        }
        if let failNextSave {
            part("Failed save") {
                let s = try makeEmpty(), good = MadeUp.book, next = IntakeBook(records: (0..<50).map { MadeUp.record("next-\($0)") })
                try s.save(good); try failNextSave(s)
                var threw = false
                do { try s.save(next) } catch { threw = true }
                let now = try? book(s)
                if threw { say(now?.matches(good) == true, "Failed save: the book saved before it must still be there, whole") }
                else { say(now?.matches(next) == true, "Failed save: the store said it saved, and did not") }
                // The first save of all failing leaves nothing saved, not half a book.
                let first = try makeEmpty(); try failNextSave(first)
                do { try first.save(good); say(try book(first)?.matches(good) == true, "Failed save: the store said it saved, and did not") }
                catch { say((try? reopen(first).load()) == .nothingYet, "Failed save: a first save that failed must leave nothing saved") }
            }
        }
        part("Failed round") {
            // The store saves half of the book and then says it failed. The round must put the last good book back.
            let s = try makeEmpty(), good = MadeUp.book; try s.save(good)
            let world = try World(); defer { world.close() }
            try world.write(items: [MadeUp.title("a")], at: 1)
            let half = HalfStore(store: s), r = IntakeRound.run(store: half, shows: all, now: world.time(2), read: world.read, write: { _ in say(false, "Failed round: a receipt was written after a failed save") }, make: { _, _ in })
            say(r.stopped == .notSaved && !r.saved, "Failed round: the round must stop when a save fails")
            say(try book(s)?.matches(good) == true, "Failed round: the last good book was not put back")
        }
        part("Whole round") { try wholeRound(makeEmpty(), reopen, say) }
        part("Next turn") { try nextTurn(makeEmpty, reopen, say) }
        part("Files") { try files(makeEmpty, reopen, say) }
        return out
    }

    static let all = Set(PriorityKit.HandOffField.allCases)

    /// Take, second press, Wrong App, moved, finished, give back and undo, through the real reader and rounds.
    static func wholeRound<S: IntakeStore>(_ start: S, _ reopen: (S) throws -> S, _ tell: (Bool, String) -> Void) throws {
        func say(_ ok: Bool, _ words: String) { tell(ok, "Whole round: " + words) }
        let world = try World(); defer { world.close() }
        var store = start, receipt: IntakeReceipt?, news: [IntakeNews] = [], minute = 0
        func round(_ items: [PriorityKit.HandOffItem], removed: [String] = [], moved: [String] = [], make: ([IntakeNews], inout IntakeBook) throws -> Void = { _, _ in }) throws {
            minute += 10; try world.write(items: items, removed: removed, moved: moved, at: minute); receipt = nil
            let r = IntakeRound.run(store: store, shows: all, now: world.time(minute + 1), read: world.read, write: { receipt = $0 }, make: { news = $0; try make($0, &$1) })
            say(r.stopped == nil && r.saved, "a round stopped" + (r.stopped.map { ": " + $0.why } ?? ""))
            store = try reopen(store)
        }
        func saved() throws -> IntakeBook { if case .book(let b) = try store.load() { b } else { IntakeBook() } }
        func taken(_ id: String) -> PriorityKit.Taken? { receipt?.taken.first { $0.id == id } }

        // Take, and make the app's own items.
        let a = MadeUp.title("a"), b = MadeUp.title("b"), d = MadeUp.title("d"), e = MadeUp.title("e"), c = MadeUp.whole("c", pressed: world.time(5), files: false)
        try round([a, b, c, d, e]) { news, book in for case .new(let r) in news { book.made(r.id, ownID: "own-\(r.id)", ownLink: URL(string: "sampleapp://item/\(r.id)"), extras: ["mark": "kept \(r.id)"]) } }
        say(try saved().records.map(\.id) == ["a", "b", "c", "d", "e"], "take: not every task was saved, once and in order")
        say(try saved().record("c").map { matches($0.item, c) } == true, "take: a whole task was not saved whole")
        say(taken("c")?.movedAt == c.movedAt && taken("a")?.movedAt == nil && taken("a")?.link != nil, "take: the receipt does not answer the press of Move that was saved")

        // Second press: a is moved whole after its title was taken, and the user had changed its title here.
        try store.change { $0.edit("a") { $0.name = "Changed in Sample App" } }
        let a2 = MadeUp.whole("a", pressed: world.time(15), files: false)
        try round([a2, b, c, d, e])
        let held = try saved().record("a")
        say(held?.item.note == a2.note && held?.item.movedAt == a2.movedAt, "second press: the newer parts were not saved")
        say(held?.item.name == "Changed in Sample App", "second press: a part the user changed in the app was written over")
        say(held?.ownID == "own-a" && held?.extras == ["mark": "kept a"], "second press: the app's own id or extra fields were lost")
        // The same list with only titles again.
        try round([a, b, c, d, e]); say(try saved().record("a")?.item.note == a2.note, "second press: a list with only the title took parts away")

        // Wrong App.
        try round([a2, c, d, e], removed: ["b"])
        say(try saved().record("b") == nil && taken("b") == nil, "Wrong App: the task is still there")
        say(news.contains { if case .dropped(let r, nil) = $0 { r.id == "b" && r.ownID == "own-b" } else { false } }, "Wrong App: the app was not told")

        // Moved: c leaves the list and is the only copy. After that a list that has forgotten the move changes nothing.
        try round([a2, d, e], moved: ["c"])
        say(try saved().record("c")?.onlyCopy == true && taken("c") != nil && (try saved().forYourFeed.map(\.id)) == ["c"], "moved: the only copy was not kept and named")
        try round([a2, d, e], removed: ["c"]); say(try saved().record("c")?.onlyCopy == true, "moved: the only copy was lost when the list forgot the move")

        // Finished in the app, and finished in the task manager.
        try store.change { $0.finish("a", at: world.time(minute + 5)) }
        try round([a2, e])
        say(taken("a")?.done == true, "finished: the receipt does not say the task is done")
        say(try saved().record("d")?.leftListAt != nil && taken("d") == nil, "finished: a task that left the list must stay in the book and out of the receipt")
        say(news.contains { if case .left(let r) = $0 { r.id == "d" } else { false } }, "finished: the app was not told that a task left the list")

        // Give back, and undo.
        try store.change { try $0.giveBack("e", why: "not for this app", at: world.time(minute + 5)) }
        try round([a2, e]); say(try saved().record("e") == nil && receipt?.givenBack.map(\.id) == ["e"] && taken("e") == nil, "give back: the task was taken again, or the receipt does not say so")
        for (id, why) in [("a", IntakeRefusal.moveWasPressed), ("c", .onlyCopy)] {
            do { try store.change { try $0.giveBack(id, why: "no", at: world.time(minute + 5)) }; say(false, "give back: a moved task was given back") } catch { say(error as? IntakeRefusal == why, "give back: the wrong reason was given for a moved task") }
        }
        try store.change { try $0.undoGiveBack("e", at: world.time(minute + 5)) }
        try round([a2, e]); say(try saved().record("e")?.extras == ["mark": "kept e"] && taken("e") != nil && receipt?.givenBack.isEmpty == true, "give back: undo did not bring the task back as it was")
    }

    /// SDK 1.18: a repeating task that comes round again with the same id and later dates. Finished, dropped, undone and finished again, through your store after
    /// each step, on one device and then on two that hear of it in another order.
    static func nextTurn<S: IntakeStore>(_ makeEmpty: () throws -> S, _ reopen: (S) throws -> S, _ tell: (Bool, String) -> Void) throws {
        func say(_ ok: Bool, _ words: String) { tell(ok, "Next turn: " + words) }
        let world = try World(); defer { world.close() }
        let week = 10_080
        func turn(_ n: Int, repeats: Bool = true) -> PriorityKit.HandOffItem { var i = MadeUp.title("r"); i.due = world.time(n * week); i.repeats = repeats ? "FREQ=WEEKLY" : nil; return i }
        func round(_ s: inout S, _ item: PriorityKit.HandOffItem, at minutes: Int, now: Int = 900) throws -> (record: IntakeRecord?, done: Bool?) {
            try world.write(items: [item], at: minutes); var receipt: IntakeReceipt?
            let r = IntakeRound.run(store: s, shows: all, now: world.time(now), read: world.read, write: { receipt = $0 }, make: { _, _ in })
            say(r.stopped == nil && r.saved, "a round stopped" + (r.stopped.map { ": " + $0.why } ?? "")); s = try reopen(s)
            guard case .book(let b) = try s.load() else { return (nil, nil) }
            return (b.record("r"), receipt?.taken.first { $0.id == "r" }?.done)
        }
        func change(_ s: inout S, _ body: (inout IntakeBook) -> Void) throws { try s.change(body); s = try reopen(s) }

        // One device.
        var s = try makeEmpty()
        _ = try round(&s, turn(1), at: 10); try change(&s) { $0.finish("r", at: world.time(20)) }
        var now = try round(&s, turn(1), at: 30); say(now.done == true && now.record?.finishedAt == world.time(20), "a finished turn must be answered as done while the list still has it")
        now = try round(&s, turn(2), at: 15); say(now.done == true && now.record?.stays == .olderList, "a list written before the finish must not open the task again")
        now = try round(&s, turn(0), at: 35); say(now.done == true && now.record?.stays == .earlierDate, "a date that moved earlier must leave the task finished, with the reason")
        now = try round(&s, turn(2), at: 40); say(now.done == false && now.record?.finishedAt == nil && now.record?.item.due == turn(2).due, "the next turn must be open, with its own date, and answered as not done")
        try change(&s) { $0.finish("r", at: world.time(20)) }; now = try round(&s, turn(2), at: 45); say(now.done == false, "the old finish told again must not finish the next turn")
        try change(&s) { $0.drop("r", at: world.time(50)) }; now = try round(&s, turn(2), at: 55); say(now.done == true && now.record?.droppedHere == true, "a dropped turn must be saved as dropped, and not be open")
        now = try round(&s, turn(3), at: 60); say(now.done == false && now.record?.droppedHere == false, "the turn after a dropped one must be open")
        try change(&s) { $0.finish("r", at: world.time(70)) }; try change(&s) { $0.reopen("r", at: world.time(75)) }; now = try round(&s, turn(3), at: 77); say(now.done == false, "an undone turn must be open")
        try change(&s) { $0.finish("r", at: world.time(80)) }; now = try round(&s, turn(3), at: 85); say(now.done == true && now.record?.finishedAt == world.time(80), "a turn finished again after an undo must be done")

        // One that does not repeat.
        s = try makeEmpty(); _ = try round(&s, turn(1, repeats: false), at: 10); try change(&s) { $0.finish("r", at: world.time(20)) }
        now = try round(&s, turn(2, repeats: false), at: 30); say(now.done == true && now.record?.stays == .doesNotRepeat, "a task that does not repeat must stay finished when its date changes")

        // Two devices: the second one hears of the finish only after it read the next turn.
        var a = try makeEmpty(), b = try makeEmpty()
        _ = try round(&a, turn(1), at: 10); _ = try round(&b, turn(1), at: 10)
        try change(&a) { $0.finish("r", at: world.time(20), turn: IntakeTurn(turn(1))) }; let one = try round(&a, turn(2), at: 30)
        _ = try round(&b, turn(2), at: 30); try change(&b) { $0.finish("r", at: world.time(20), turn: IntakeTurn(turn(1))) }; let two = try round(&b, turn(2), at: 30)
        say(one.done == false && two.done == false && one.record?.item.due == two.record?.item.due, "two devices must end the same, whichever hears of the finish first")
        try change(&b) { $0.finish("r", at: world.time(40)) }; guard case .book(let theirs) = try b.load() else { return say(false, "the book of the second device is gone") }
        try change(&a) { $0.agree(with: theirs) }; now = try round(&a, turn(2), at: 45); say(now.done == true && now.record?.finishedAt == world.time(40), "what one device's book knows must reach the other")
    }

    /// SDK 1.19: a task with a picture in its note and a second file. Its press is answered only with proof of that very press, also after a restart, and its files
    /// keep their checksums and places in your store.
    static func files<S: IntakeStore>(_ makeEmpty: () throws -> S, _ reopen: (S) throws -> S, _ tell: (Bool, String) -> Void) throws {
        func say(_ ok: Bool, _ words: String) { tell(ok, "Files: " + words) }
        typealias Proof = PriorityKit.FilesChecked
        let world = try World(); defer { world.close() }
        let made = world.root.appendingPathComponent("Made up"), left = world.root.appendingPathComponent("Files for Sample App"), into = world.root.appendingPathComponent("App")
        for d in [made, left, into] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        func leave(_ name: String, _ at: [Int]?) throws -> PriorityKit.HandOffItem.FileRef {
            let u = made.appendingPathComponent(name); try Data("made up \(name)".utf8).write(to: u)
            var f = try PriorityKit.leaveFile(u, in: left, isLocal: { _ in true }).get(); f.noteAt = at; return f
        }
        var item = MadeUp.whole("f", pressed: world.time(5), files: false); item.attachment = true; item.files = [try leave("picture.png", [2, 5]), try leave("paper.pdf", nil)]
        var s = try makeEmpty(), minute = 0
        func round(_ files: ((IntakeRecord) throws -> Proof?)?) throws -> (record: IntakeRecord?, entry: PriorityKit.Taken?, takesFiles: Bool) {
            minute += 10; try world.write(items: [item], at: minute); var receipt: IntakeReceipt?
            let r = IntakeRound.run(store: s, shows: all, now: world.time(minute + 1), read: world.read, write: { receipt = $0 }, files: files, make: { _, _ in })
            say(r.stopped == nil && r.saved, "a round stopped" + (r.stopped.map { ": " + $0.why } ?? "")); s = try reopen(s)
            guard case .book(let b) = try s.load() else { return (nil, nil, false) }
            return (b.record("f"), receipt?.taken.first { $0.id == "f" }, receipt?.takesFiles == true)
        }
        var now = try round(nil)
        say(now.record.map { matches($0.item.files, item.files) } == true, "the names, sizes, checksums or places of the files did not come back exactly")
        say(now.entry != nil && now.entry?.movedAt == nil && now.entry?.unread == ["files"] && !now.takesFiles, "an app that takes no files must not answer the press, and must not say that it takes them")
        now = try round { _ in nil }; say(now.entry?.movedAt == nil && now.takesFiles, "with no proof the press must not be answered")
        let old = try PriorityKit.copyFiles(item, from: left, into: into, isLocal: { _ in true }).get()
        now = try round { _ in old }; say(now.entry?.movedAt == item.movedAt && now.entry?.files.count == 2, "with proof of every file the press must be answered, with the files named")
        now = try round { r in try PriorityKit.checkFiles(r.item, in: into, isLocal: { _ in true }).get() }; say(now.entry?.movedAt == item.movedAt, "the saved task must still prove its files after your store was opened again")
        item.movedAt = world.time(25)
        now = try round { _ in old }; say(now.entry?.movedAt == nil, "proof of an older press must not answer a newer one")
        now = try round { r in try PriorityKit.checkFiles(r.item, in: into, isLocal: { _ in true }).get() }; say(now.entry?.movedAt == item.movedAt, "files that are here already must answer the newer press once they are checked again")
    }

    /// The names of what differs, never the contents.
    static func differences(_ a: IntakeBook, _ b: IntakeBook) -> [String] {
        var out: [String] = []
        func same<T: Encodable>(_ x: T, _ y: T, _ name: String) { if !matches(x, y) { out.append(name) } }
        same(a.records.map(\.id), b.records.map(\.id), "the list of tasks"); same(a.lastCount, b.lastCount, "the last count"); same(a.lastWritten, b.lastWritten, "the time of the last list"); same(a.later, b.later, "a word from a later version")
        same(a.givenBack, b.givenBack, "a task given back"); same(a.refused, b.refused, "a refused task"); same(a.letGo, b.letGo, "a task let go")
        for (x, y) in zip(a.records, b.records) {
            let i = x.item, j = y.item
            same(i.name, j.name, "the title"); same(i.note, j.note, "the note"); same(i.links, j.links, "the links"); same(i.omnifocus, j.omnifocus, "the task's own link"); same(i.project, j.project, "the project")
            same(i.folders, j.folders, "the folders"); same(i.tags, j.tags, "the tags"); same(i.why, j.why, "the reason it came"); same(i.tagged, j.tagged, "the tagged mark"); same(i.flagged, j.flagged, "the flag")
            same(i.priority, j.priority, "the priority"); same(i.priorityFrom, j.priorityFrom, "where the priority came from"); same(i.repeats, j.repeats, "the repeat rule"); same(i.attachment, j.attachment, "the attachment mark"); same(i.files, j.files, "the attached files")
            same(i.minutes, j.minutes, "the estimate"); same(i.due, j.due, "the due date"); same(i.start, j.start, "the start date"); same(i.planned, j.planned, "the planned day"); same(i.movedAt, j.movedAt, "the press of Move")
            same(i, j, "another part of the task")
            same(x.takenAt, y.takenAt, "when it was taken"); same(x.savedAt, y.savedAt, "when it was saved"); same(x.finishedAt, y.finishedAt, "when it was finished"); same(x.leftListAt, y.leftListAt, "when it left the list")
            same(x.ownID, y.ownID, "the app's own id"); same(x.ownLink, y.ownLink, "the app's own address"); same(x.onlyCopy, y.onlyCopy, "the only copy mark"); same(x.extras, y.extras, "the app's extra fields")
            same(x.editedHere.sorted(), y.editedHere.sorted(), "which parts were changed here"); same(x.unreadable.sorted(), y.unreadable.sorted(), "which parts could not be read"); same(x.came.sorted(), y.came.sorted(), "which parts came with it")
            same(x.finishedTurn, y.finishedTurn, "which turn was finished"); same(x.turn, y.turn, "which turn is listed"); same(x.droppedHere, y.droppedHere, "the dropped mark"); same(x.stays?.rawValue, y.stays?.rawValue, "why it stayed as it was")
            same(x.later, y.later, "a word from a later version")
        }
        return Array(Set(out)).sorted()
    }
    /// Equal down to the last letter: plain == lets two spellings of one accented letter pass.
    static func matches<T: Encodable>(_ a: T, _ b: T) -> Bool {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        guard let x = try? e.encode([a]), let y = try? e.encode([b]) else { return false }
        return x == y
    }
}

/// Saves half of the book and then fails, once.
private final class HalfStore<S: IntakeStore>: IntakeStore {
    let store: S; var failed = false
    var gate: String { store.gate }
    init(store: S) { self.store = store }
    func load() throws -> IntakeLoaded { try store.load() }
    func save(_ book: IntakeBook) throws {
        if failed { return try store.save(book) }
        failed = true; try store.save(IntakeBook(records: Array(book.records.prefix(book.records.count / 2)))); throw CocoaError(.fileWriteOutOfSpace)
    }
}

/// A shared folder with one device's hand-off list in it, written and read as real files.
private struct World {
    let root: URL, start = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 86_400).rounded(.down))
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("TaskIntakeChecks-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    func close() { try? FileManager.default.removeItem(at: root) }
    func time(_ minutes: Int) -> Date { start.addingTimeInterval(Double(minutes) * 60) }
    func read() -> IntakeReading { IntakeReading.read(app: "Sample App", shared: root, isLocal: { _ in true }) }
    func write(items: [PriorityKit.HandOffItem], removed: [String] = [], moved: [String] = [], at minutes: Int) throws {
        struct Mark: Encodable { var id: String, at: Date }
        struct File: Encodable { var format = PriorityKit.handOffFormat, app = "Sample App", written: Date, count: Int, items: [PriorityKit.HandOffItem], removed: [Mark], moved: [Mark] }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        let at = time(minutes), file = File(written: at, count: items.count, items: items, removed: removed.map { Mark(id: $0, at: at) }, moved: moved.map { Mark(id: $0, at: at) })
        try e.encode(file).write(to: root.appendingPathComponent("For Sample App.json"))
    }
}

/// Made-up tasks.
enum MadeUp {
    static func title(_ id: String) -> PriorityKit.HandOffItem { .init(id: id, name: "Made up task", project: "Made up project", why: "made up") }
    static func whole(_ id: String, pressed: Date?, files: Bool = true) -> PriorityKit.HandOffItem {
        var i = PriorityKit.HandOffItem(id: id, name: "\u{FEFF}Made up \u{1F3B9} משימה cafe\u{301}", project: "Made up / project", folders: ["One", "Two"], tags: ["tag one", "\u{1F9E1}"], why: "made up, \"quoted\"", tagged: true,
                                        due: Date(timeIntervalSince1970: 1_800_000_000), minutes: 45, start: Date(timeIntervalSince1970: 1_799_000_000))
        i.note = "Line one\nline two\r\n\tcaf\u{E9} \\ / \u{200F}\u{2028}end  "; i.links = ["https://example.com/a?b=c&d=%20", "https://example.com/\u{E9}"]; i.omnifocus = "omnifocus:///task/\(id)"
        // What SDK 1.16 added, word for word as a list has it, with a word no version knows yet.
        let more = #"""
        {"id": "x", "name": "x", "repeats": "FREQ=DAILY", "repeatFrom": "done", "repeatAnchor": "due", "repeatCatchUp": true, "repeatSource": {"rule": "FREQ=DAILY", "n": 1.5}, "reminders": [{"at": "2027-01-15T07:00:00Z", "repeatSeconds": 300}, {"minutesFromDue": -30}],
         "floating": true, "doneWithSteps": true, "inOrder": true, "steps": [{"id": "\#(id) step 1", "name": "First", "place": 0, "note": "in a step", "doneAt": "2026-12-01T08:00:00Z"}, {"id": "\#(id) step 2", "name": "Second", "place": 1, "steps": [{"id": "\#(id) step 3", "name": "Inside", "due": "2027-01-16T07:00:00Z"}]}],
         "added": "2026-11-02T15:15:00Z", "changed": "2026-12-02T15:15:00Z", "own": {"due": "2027-01-15T08:00:00Z", "laterOwn": 1}, "notGiven": {"availability": "unsupported"}, "tagRefs": [{"id": "t1", "name": "tag one", "path": ["Top"]}, {"id": "t2", "name": "\#u{1F9E1}"}],
         "projectId": "p1", "inbox": false, "tentative": {"id": "p2", "name": "Later", "kind": "project"}, "files": [{"name": "a.pdf"}, {"name": "b.png", "bytes": 3, "sha256": "\#(String(repeating: "0a", count: 32))", "noteAt": [0, 9]}, {"name": "c.png", "noteAt": [4, "odd"]}], "linkedFiles": ["file:///made-up/a.pdf"], "laterPart": {"n": [12345678901234567.891, null, "\#u{FEFF}kept"]}}
        """#
        if let m = try? PriorityKit.decoder().decode(PriorityKit.HandOffItem.self, from: Data(more.utf8)) {
            i.repeatFrom = m.repeatFrom; i.repeatAnchor = m.repeatAnchor; i.repeatCatchUp = m.repeatCatchUp; i.repeatSource = m.repeatSource; i.reminders = m.reminders; i.floating = m.floating; i.doneWithSteps = m.doneWithSteps
            i.inOrder = m.inOrder; i.steps = m.steps; i.added = m.added; i.changed = m.changed; i.own = m.own; i.notGiven = m.notGiven; i.tagRefs = m.tagRefs; i.projectId = m.projectId; i.inbox = m.inbox; i.tentative = m.tentative
            i.files = files ? m.files : nil; i.linkedFiles = m.linkedFiles; i.extra = m.extra
        }
        i.flagged = false; i.priority = 5; i.priorityFrom = "title"; i.repeats = "FREQ=WEEKLY;BYDAY=MO"; i.attachment = false; i.planned = Date(timeIntervalSince1970: 1_799_500_000); i.movedAt = pressed
        return i
    }
    /// Dates here have parts of a second, so a store that keeps whole seconds is found out.
    static func record(_ id: String) -> IntakeRecord {
        IntakeRecord(item: whole(id, pressed: Date(timeIntervalSince1970: 1_798_000_000)), takenAt: Date(timeIntervalSinceReferenceDate: 819_692_800.123456), savedAt: Date(timeIntervalSinceReferenceDate: 819_692_801.1),
                     finishedAt: Date(timeIntervalSinceReferenceDate: 819_700_000.7), ownID: "own \(id)", ownLink: URL(string: "sampleapp://item/\(id)?x=1"), onlyCopy: true, leftListAt: Date(timeIntervalSinceReferenceDate: 819_699_999.9),
                     extras: ["place": "Row 3\n\u{1F3B9}"], editedHere: ["name", "note"], unreadable: ["due", "a part from a later version"],
                     later: ["laterWord": .group(["list": .list([.whole(1), .number(0.1), .flag(true), .null, .text("x")])])])
    }
    /// A turn that was dropped here, with a list read after it that still has it (SDK 1.18).
    static func dropped(_ id: String) -> IntakeRecord {
        func at(_ s: Double) -> Date { Date(timeIntervalSinceReferenceDate: 819_692_000 + s) }
        var i = title(id), b = IntakeBook(); i.repeats = "FREQ=DAILY"; i.due = at(86_400.25)
        for s in [0.5, 60.5] { b = IntakeMerge.merge(.init(written: at(s), items: [i]), into: b, now: at(s + 1.75)).book; if s < 1 { b.drop(id, at: at(30.125)) } }
        return b.records[0]
    }
    static var book: IntakeBook {
        IntakeBook(records: [record("one"), IntakeRecord(item: title("two"), takenAt: Date(timeIntervalSinceReferenceDate: 819_692_800.5)), record("three"), dropped("seven")],
                   givenBack: [IntakeAnswer(id: "four", at: Date(timeIntervalSinceReferenceDate: 819_692_800.25), why: "not mine \u{1F642}", record: record("four"), later: ["laterWord": .whole(7)])],
                   refused: [IntakeAnswer(id: "five", at: Date(timeIntervalSinceReferenceDate: 819_692_800.75), why: "made up")], letGo: [IntakeAnswer(id: "six", at: Date(timeIntervalSinceReferenceDate: 819_692_801.75), why: "wrong app")],
                   lastCount: 3, lastWritten: Date(timeIntervalSinceReferenceDate: 819_692_700), later: ["laterWord": .big(18_446_744_073_709_551_615)])
    }
}
