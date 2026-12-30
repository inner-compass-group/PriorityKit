import Foundation
@testable import ForemostTwoWay
import PriorityKit
@testable import TaskIntake
import Testing

/// The whole round, and each of its steps failing. The list and the receipt are handed in here; other tests use real files.
@Suite struct RoundTests {
    func good() -> IntakeBook { IntakeBook().after(list([whole("old", pressed: t(1)), title("b")], at: t(2))) }
    func ready() throws -> MemoryStore { let s = MemoryStore(); try s.save(good()); s.saves = 0; return s }
    let next = list([whole("old", pressed: t(1)), title("b"), whole("new", pressed: t(3))], at: t(4))

    /// Runs one round and says whether a receipt was written.
    func run(_ s: some IntakeStore, _ l: List?, shows: Set<PriorityKit.HandOffField> = allFields, writeFails: Bool = false, make: ([IntakeNews], inout IntakeBook) throws -> Void = { _, _ in }) -> (IntakeResult, IntakeReceipt?) {
        var out: IntakeReceipt?
        let r = IntakeRound.run(store: s, shows: shows, now: t(5), read: { IntakeReading(l) }, write: { if writeFails { throw CocoaError(.fileWriteOutOfSpace) }; out = $0 }, make: make)
        return (r, out)
    }

    @Test func aWholeRoundSavesAndAnswers() throws {
        let s = try ready()
        let (r, receipt) = run(s, next) { news, book in
            check(news.count == 1, "only what is new"); for case .new(let r) in news { book.made(r.id, ownID: "own", ownLink: URL(string: "sampleapp://item/9")) }
        }
        check(r.stopped == nil && r.saved && r.taken == 1 && r.held == 3 && r.keeps == allFields, "the counts are right")
        check(receipt?.taken.map(\.id) == ["old", "b", "new"] && receipt?.sentCount == 3 && receipt?.saved == true, "the receipt names what is saved, with the list's count (H2, H3)")
        check(receipt?.taken.map(\.movedAt) == [t(1), nil, t(3)] && receipt?.taken.last?.link == URL(string: "sampleapp://item/9"), "it answers each saved press (H13), with the app's own address (H12)")
        check(s.book.record("new")?.ownID == "own" && s.saves == 1, "saved once, with the app's own id")
    }

    // MARK: each step failing

    /// Plant: OFP_PLANT_INTAKE_EMPTYBOOK=1.
    @Test func step1_aBookThatCanNotBeReadStopsTheRound() throws {
        let s = try ready(); s.unreadable = true
        let (r, receipt) = run(s, next)
        check(r.stopped == .bookUnreadable && receipt == nil && s.saves == 0, "stopped, with nothing saved over it and no receipt")
        s.unreadable = false; check(s.book.matches(good()), "the book is as it was")
        // A book that holds one id twice can't be trusted either.
        final class Twice: IntakeStore { var saves = 0; func load() -> IntakeLoaded { .book(IntakeBook(records: [.init(item: title("a"), takenAt: t(1)), .init(item: title("a"), takenAt: t(1))])) }; func save(_ b: IntakeBook) { saves += 1 } }
        let two = Twice(); check(run(two, next).0.stopped == .bookUnreadable && two.saves == 0, "nor one with an id twice")
    }
    /// Plant: OFP_PLANT_INTAKE_NOLISTCLEARS=1.
    @Test func step2_noListStopsTheRound() throws {
        let s = try ready(), (r, receipt) = run(s, nil)
        check(r.stopped == .noList && receipt == nil && s.book.matches(good()) && s.saves == 0, "nothing changed and nothing said")
    }
    /// Step 3, the merge, is pure and can't fail. Step 4 is the app's own code.
    @Test func step4_theAppsOwnItemsCouldNotBeMade() throws {
        let s = try ready(), (r, receipt) = run(s, next) { _, book in book.made("b", ownID: "half done"); throw CocoaError(.featureUnsupported) }
        check(r.stopped == .itemsNotMade && receipt == nil && s.book.matches(good()) && s.saves == 0, "nothing saved, and the next round has the same news")
        let (lost, none) = run(s, next) { _, book in book = IntakeBook() }
        check(lost.stopped == .taskLost && none == nil && s.book.matches(good()), "code that empties the book is stopped")
    }
    @Test func step5_theSaveFails() throws {
        let s = try ready(); s.next = .fails
        let (r, receipt) = run(s, next)
        check(r.stopped == .notSaved && !r.saved && receipt == nil && s.book.matches(good()), "the last good book is kept and nothing is promised")
        check(run(s, next).0.stopped == nil && s.book.records.count == 3, "the next round does it")
    }
    @Test func step6_itCanNotBeReadBack() throws {
        let s = try ready(); s.next = .cannotReadAfter
        let (r, receipt) = run(s, next)
        check(r.stopped == .notReadBack && receipt == nil && s.book.matches(good()), "the last good book is put back")
    }
    /// Plant: OFP_PLANT_INTAKE_SAYSSAVED=1.
    @Test func step7_whatWasReadBackDiffers() throws {
        let s = try ready(); s.next = .forgetsNotes
        let (r, receipt) = run(s, next)
        check(r.stopped == .readBackDiffers && !r.saved && receipt == nil, "a store that forgot the notes gets no receipt that says saved")
        check(s.book.matches(good()), "and the last good book is put back")
    }
    @Test func step8_theReceiptCanNotBeWritten() throws {
        let s = try ready(), (r, receipt) = run(s, next, writeFails: true)
        check(r.stopped == .noReceipt && !r.saved && receipt == nil && s.book.records.count == 3, "the tasks are saved, and nothing says so yet")
        check(run(s, next).1?.taken.count == 3, "the next round says so")
    }

    // MARK: what the receipt says

    /// Plant: OFP_PLANT_INTAKE_KEEPSALL=1.
    @Test func keepsIsWorkedOutFromWhatIsShownAndHeld() throws {
        check(run(try ready(), next, shows: [.note, .due]).1?.keeps == [.note, .due], "only what the app shows")
        // The book read back holds no links for a task that came with some.
        var b = good(); b = IntakeBook(records: b.records.map { var r = $0; if r.id == "old" { r.item.links = nil }; return r }, lastCount: 2, lastWritten: t(2))
        let s = MemoryStore(); try s.save(b)
        check(run(s, list([title("b")], at: t(4), moved: ["old"])).1?.keeps == allFields.subtracting([.links]), "only what the book holds for every task that came with it")
        // One the user cleared here is kept: that is their change.
        try s.change { $0.edit("old") { $0.links = ["https://example.com/x"] }; $0.edit("old") { $0.links = nil } }
        check(run(s, list([title("b")], at: t(6), moved: ["old"])).1?.keeps == allFields, "a part the user took away here is not lost")
        // A field that no task had yet is named, or no first task with one could ever be moved here.
        check(run(MemoryStore(), list([title("x")], at: t(1))).1?.keeps == allFields, "a field no task has yet is named")
    }

    @Test func theReceiptNamesOnlyWhatAListNames() throws {
        let s = try ready(); _ = run(s, next)
        let (_, receipt) = run(s, list([title("b")], at: t(6), moved: ["old"]))
        check(receipt?.taken.map(\.id) == ["old", "b"], "a task that left the list is held but not named; a moved one is named (H2, H11)")
        try s.change { $0.finish("old", at: t(7)); try $0.giveBack("b", why: "not mine", at: t(7)) }
        let (_, later) = run(s, list([title("b")], at: t(8), moved: ["old"]))
        check(later?.taken.map(\.done) == [true] && later?.givenBack.map(\.id) == ["b"], "finished is said as done (H3), given back is said with why (H5)")
    }

    @Test func aRoundInsideARoundIsRefusedNotStuck() throws {
        let s = try ready(); var inner: IntakeStop?
        _ = run(s, next) { _, _ in inner = run(s, next).0.stopped; #expect(throws: IntakeStop.insideARound) { try s.change { _ in } } }
        check(inner == .insideARound, "it answers at once")
        check(run(s, next).0.stopped == nil, "and the next round works")
    }

    @Test func changeKeepsTheLastGoodBookOnAnyTrouble() throws {
        let s = try ready()
        #expect(throws: IntakeRefusal.moveWasPressed) { try s.change { try $0.giveBack("old", why: "x", at: t(5)) } }
        for how in [MemoryStore.Next.fails, .cannotReadAfter, .forgetsNotes] { s.next = how; #expect(throws: IntakeStop.self) { try s.change { $0.finish("old", at: t(5)) } }; check(s.book.matches(good()), "kept") }
        s.unreadable = true; #expect(throws: IntakeStop.bookUnreadable) { try s.change { $0.finish("old", at: t(5)) } }
    }

    /// Rounds and changes from many threads at once: none is lost.
    @Test func manyAtOnceNeverLoseAChange() throws {
        final class Box: @unchecked Sendable { let s = MemoryStore() }
        let box = Box(), ids = (0..<40).map { "id\($0)" }; try box.s.save(IntakeBook().after(list(ids.map(title), at: t(1))))
        DispatchQueue.concurrentPerform(iterations: 40) { i in
            if i % 4 == 0 { _ = IntakeRound.run(store: box.s, shows: allFields, now: t(5), read: { IntakeReading(list(ids.map(title), at: t(4))) }, write: { _ in }, make: { _, _ in }) }
            _ = try? box.s.change { $0.setExtra("mark", "\(i)", for: ids[i]) }
        }
        check(box.s.book.records.filter { $0.extras["mark"] != nil }.count == 40, "all 40 changes are there")
    }

    // MARK: with real files

    /// The part that can't be read is named, its press is not answered and `keeps` leaves it out, so the task manager keeps the task.
    @Test func aPartThatCanNotBeReadIsNeverAnsweredFor() throws {
        for (part, json) in [("note", #""note": ["line one"]"#), ("minutes", #""minutes": 45.5"#), ("priority", #""priority": 9"#), ("links", #""links": ["https://example.com", null]"#), ("tags", #""tags": ["a", 5]"#), ("due", #""due": "2026-02-30""#), ("project", #""project": 7"#)] {
            let s = try Shared(), store = MemoryStore(), iso = ISO8601DateFormatter()
            func put(_ j: String, _ at: Double) throws { try s.put(#"{"format": "omnifocus-handoff-v1", "app": "Sample App", "written": "\#(iso.string(from: t(at)))", "count": 1, "items": [{"id": "a", "name": "Made up", \#(j), "movedAt": "\#(iso.string(from: t(1)))"}]}"#) }
            func round(_ at: Double) throws -> IntakeResult { IntakeRound.run(app: "Sample App", shared: s.root, receipts: try s.appFolder(), store: store, shows: allFields, now: t(at), make: { _, _ in }) }
            try put(json, 2); let r = try round(3), said = try s.receipt()
            check(r.unreadable == 1 && store.book.record("a")?.unreadable == [part], "named as unreadable")
            check(said?.taken.map(\.id) == ["a"] && said?.taken.first?.movedAt == nil, "the press of Move is not answered (H13)")
            check(!(said?.keeps ?? []).contains(part), "and `keeps` does not name it (H9)")
            check(IntakeDetails(try #require(store.book.record("a")), locale: Locale(identifier: "en_US"), timeZone: .gmt).rows.contains { $0.field == part && $0.isUnreadable }, "the details list says so")
            // The list is put right: the same press, now whole.
            try put(#""note": "ok", "minutes": 45, "priority": 2, "links": ["https://example.com"], "tags": ["a"], "due": "2027-01-05T17:00:00Z", "project": "p""#, 4)
            let fixed = try round(5), then = try s.receipt()
            check(fixed.unreadable == 0 && fixed.newer == 1 && then?.taken.first?.movedAt == t(1) && then?.keeps?.count == allFields.count, "read now, and answered")
        }
    }

    @Test func aListThatDoesNotAddUpTakesNothingAway() throws {
        let s = try Shared(), store = MemoryStore(), app = try s.appFolder()
        func round(_ at: Double) -> IntakeResult { IntakeRound.run(app: "Sample App", shared: s.root, receipts: app, store: store, shows: allFields, now: t(at), make: { _, _ in }) }
        try s.put(listData([title("a"), title("b")], at: t(1))); check(round(2).taken == 2, "both taken")
        try s.put(listData([title("a")], at: t(3), count: 2)); let r = round(4)
        check(r.left == 0 && store.book.record("b")?.leftListAt == nil, "it says 2 and holds 1: b did not leave")
        // Two tasks with one id: the package gives no list, so nothing is guessed at (H29).
        var other = title("c"); other.name = "Another made up task"
        try s.put(listData([title("a"), title("b"), title("c"), other], at: t(5))); let twins = round(6)
        check(twins.stopped == .noList && twins.taken == 0 && store.book.record("c") == nil, "an id that names two tasks is left alone")
        try s.put("{\"format\": \"omnifocus-handoff-v1\", \"app\": \"Sample App\""); check(round(7).stopped == .noList && store.book.records.count == 2, "half a list is no list")
    }

    /// Rule 6 of the job, and G6: nothing that could end in a log holds a title, a note or a path.
    @Test func noReasonOrErrorHoldsATitleANoteOrAPath() throws {
        let s = try Shared(), secret = "Zebra words"
        var said = IntakeStop.allCases.flatMap { ["\($0)", $0.why] } + IntakeRefusal.allCases.flatMap { ["\($0)", $0.why] }
        var i = whole("a", pressed: t(1), note: secret); i.name = secret
        let book = IntakeBook().after(list([i], at: t(2))), dir = s.root.appendingPathComponent(secret); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("book.json"), store = IntakeFileStore(file: file)
        try store.save(book); var bytes = try Data(contentsOf: file); bytes.removeLast(9); try bytes.write(to: file)
        for work in [{ _ = try store.load() }, { try IntakeFileStore(file: dir.appendingPathComponent("no/book.json")).save(book) }, { _ = try IntakeFileStore(file: dir.appendingPathComponent("no/book.json")).load() }, { _ = try store.change { _ in } }] as [() throws -> Void] {
            do { try work(); check(false, "it should have failed") } catch { said.append("\(error) \(error.localizedDescription)") }
        }
        said.append("\(IntakeRound.run(store: store, shows: allFields, now: t(3), read: { IntakeReading(list([i], at: t(2))) }, write: { _ in }, make: { _, _ in }))")
        check(!said.contains { $0.contains(secret) || $0.contains(s.root.path) || $0.contains("/tmp") }, "none does")
    }
}
