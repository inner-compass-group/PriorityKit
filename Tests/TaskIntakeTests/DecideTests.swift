import Foundation
@testable import PriorityKit
@testable import TaskIntake
import Testing

/// What the receipt may promise: only a task the user took, and only while the app's own file holds it. Both gaps were found by an app that asks
/// its user about each task and keeps them in one file several devices share. Made-up tasks only.
@Suite struct DecideTests {
    let one = list([whole("a", pressed: t(1)), title("b")], at: t(2))
    func run(_ s: some IntakeStore, _ l: List?, asksFirst: Bool = true, now: Date = t(5), holds: (IntakeRecord) throws -> Bool? = { _ in true }, within: Double = 10,
             make: ([IntakeNews], inout IntakeBook) throws -> Void = { _, _ in }) -> (IntakeResult, IntakeReceipt?) {
        var out: IntakeReceipt?
        let r = IntakeRound.run(store: s, shows: allFields, now: now, asksFirst: asksFirst, read: { IntakeReading(l) }, write: { out = $0 }, holds: holds, holdsWithin: within, make: make)
        return (r, out)
    }

    /// Plant: OFP_PLANT_INTAKE_NAMESUNDECIDED=1.
    @Test func aTaskNotDecidedYetIsNeverInTheReceipt() throws {
        let s = MemoryStore(), (r, receipt) = run(s, one)
        check(r.stopped == nil && r.saved && r.undecided == 2 && s.book.records.count == 2, "both are saved whole, and wait")
        check(receipt?.taken.isEmpty == true && receipt?.sentCount == 2, "the receipt names neither, and still says the list was read")
        check(run(s, one).1?.taken.isEmpty == true, "nor does any later round")
        // A newer press of a task that waits brings its parts, and is no decision.
        check(run(s, list([whole("a", pressed: t(6)), title("b")], at: t(7)), now: t(8)).1?.taken.isEmpty == true && s.book.record("a")?.item.movedAt == t(6), "nor a newer press")
        try s.change { $0.accept("a", at: t(9)) }
        let after = run(s, list([whole("a", pressed: t(6)), title("b")], at: t(7)), now: t(10)).1
        check(after?.taken.map(\.id) == ["a"] && after?.taken.first?.movedAt == t(6), "the one the user took is named, with the press it answers")
        // Asked once: a newer press of a task taken already is answered at once.
        check(run(s, list([whole("a", pressed: t(11)), title("b")], at: t(12)), now: t(13)).1?.taken.map(\.movedAt) == [t(11)], "and is not asked about again")
    }
    @Test func waitingIsKeptInTheFileAndIsOffUnlessTheAppAsksForIt() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("decide-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent("intake.json")
        _ = run(IntakeFileStore(file: f), one)
        guard case .book(let b) = try IntakeFileStore(file: f).load() else { Issue.record("no book"); return }
        check(b.undecided.map(\.id) == ["a", "b"], "a restart does not decide for the user")
        check(run(MemoryStore(), one, asksFirst: false).1?.taken.count == 2, "an app that does not ask takes them at once")
        // Turning it off later decides nothing either.
        check(run(IntakeFileStore(file: f), one, asksFirst: false).1?.taken.isEmpty == true, "what waited goes on waiting")
    }
    @Test func aTaskThatWaitsCanGoBackEvenAfterMoveAndAnAcceptedOneCanNot() throws {
        let s = MemoryStore(); _ = run(s, one)
        let r = run(s, one, make: { _, book in try book.giveBack("a", why: "not here", at: t(6)) })
        check(r.0.stopped == nil && r.1?.givenBack.map(\.id) == ["a"] && r.1?.taken.isEmpty == true, "given back in a round, and never named as taken")
        check(run(s, one).0.held == 1, "the same press does not bring it again")
        try s.change { try $0.undoGiveBack("a", at: t(7)) }
        check(s.book.record("a")?.undecided == true && run(s, one).1?.taken.isEmpty == true, "undo brings it back, still waiting")
        try s.change { $0.accept("a", at: t(8)) }
        #expect(throws: IntakeRefusal.moveWasPressed, "accepted, it may be cleared there at any moment") { try s.change { try $0.giveBack("a", why: "no", at: t(9)) } }
        // The task manager cleared it because another device took it: ours may be the only copy, decided or not.
        let m = MemoryStore(); _ = run(m, one); _ = run(m, list([title("b")], at: t(4), moved: ["a"]))
        #expect(throws: IntakeRefusal.onlyCopy, "an only copy never goes back") { try m.change { try $0.giveBack("a", why: "no", at: t(9)) } }
        check(m.book.record("a") != nil && m.book.forYourFeed.map(\.id) == ["a"], "it stays, and is in the app's own feed")
    }
    /// Plant: OFP_PLANT_INTAKE_NOWAIT=1.
    @Test func theReceiptNamesATaskOnlyWhileTheAppsOwnFileHoldsIt() throws {
        let s = MemoryStore(); var mine: [String: String] = [:]     // the file several devices share: task id and the press it holds
        func press(_ d: Date?) -> String { d.map { "\($0.timeIntervalSince1970)" } ?? "none" }
        func holds(_ r: IntakeRecord) -> Bool { mine[r.id] == press(r.item.movedAt) }
        let first = run(s, one, asksFirst: false, holds: holds)
        check(first.0.stopped == nil && first.0.notHeld == 2 && first.1?.taken.isEmpty == true, "the book holds both, the app's file neither: nothing is promised")
        mine = ["a": press(t(1)), "b": press(nil)]
        check(run(s, one, asksFirst: false, holds: holds).1?.taken.map(\.id) == ["a", "b"], "saved there too: both are named")
        let newer = list([whole("a", pressed: t(6)), title("b")], at: t(7))
        check(run(s, newer, asksFirst: false, now: t(8), holds: holds).1?.taken.map(\.id) == ["b"], "the file still has the older press: not answered")
        mine["a"] = press(t(6)); mine["b"] = nil                          // another device's older file came over it
        check(run(s, newer, asksFirst: false, now: t(9), holds: holds).1?.taken.map(\.id) == ["a"], "a task the file lost is not named any more")
    }
    @Test func theAppsOwnSaveFailingInMakeHoldsTheReceiptBack() throws {
        let s = MemoryStore()
        let bad = run(s, one, asksFirst: false, make: { _, _ in throw CocoaError(.fileWriteOutOfSpace) })
        check(bad.0.stopped == .itemsNotMade && bad.1 == nil && s.book.records.isEmpty, "no receipt, and nothing in the book")
        var again = 0
        let good = run(s, one, asksFirst: false, make: { news, _ in again = news.count })
        check(again == 2 && good.1?.taken.count == 2, "the next round has the same news")
    }
    /// Plants: OFP_PLANT_INTAKE_ASKSALWAYS=1, OFP_PLANT_INTAKE_DECIDESINTIME=1.
    @Test func neverByAccidentAndNeverByWaiting() throws {
        // An app that says nothing about asking.
        var out: IntakeReceipt?; let plain = MemoryStore()
        let r = IntakeRound.run(store: plain, shows: allFields, now: t(5), read: { IntakeReading(one) }, write: { out = $0 }) { _, _ in }
        check(r.undecided == 0 && plain.book.undecided.isEmpty && out?.taken.count == 2 && out?.undecided == 0, "nothing waits in an app that never asks")
        let s = MemoryStore(); _ = run(s, one)
        for days in [1.0, 31, 100, 800] {
            let later = t(5 + days * 1_440), l = list([whole("a", pressed: t(1)), title("b")], at: later.addingTimeInterval(-60)), (r, receipt) = run(s, l, now: later)
            check(r.undecided == 2 && receipt?.taken.isEmpty == true && s.book.undecided.count == 2, "still waiting, and still not promised")
        }
    }
    /// Plant: OFP_PLANT_INTAKE_UNSUREISYES=1.
    @Test func onlyAPlainYesInTimeNamesATask() throws {
        let s = MemoryStore()
        check(run(s, one, asksFirst: false, holds: { _ in throw CocoaError(.fileReadNoPermission) }).1?.taken.isEmpty == true, "an error is no yes")
        let unsure = run(s, one, asksFirst: false, holds: { $0.id == "a" ? nil : true })
        check(unsure.0.stopped == nil && unsure.1?.taken.map(\.id) == ["b"] && unsure.1?.notHeld == 1, "nor is not sure, and the others are still answered")
        var asked = 0
        let slow = run(s, one, asksFirst: false, holds: { _ in asked += 1; Thread.sleep(forTimeInterval: 0.2); return true }, within: 0.05)
        check(slow.1?.taken.isEmpty == true && slow.0.notHeld == 2 && asked == 1, "nor a yes that comes too late; the rest are not asked")
        check(run(s, one, asksFirst: false).1?.taken.count == 2, "the next round asks again")
    }
    /// Plant: OFP_PLANT_INTAKE_SILENTCOUNTS=1.
    @Test func H33_theReceiptFileSaysHowManyWaitAndWhy() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("counts-\(UUID().uuidString)/S"); defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        func file(_ r: IntakeReceipt?) throws -> [String: Any] {
            try #require(r).write(app: "S", to: dir); let data = try Data(contentsOf: dir.appendingPathComponent("omnifocus-taken.json"))
            check(PriorityKit.conformance(taken: data).isEmpty, "the checker passes it")
            return try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let s = MemoryStore(); _ = run(s, one); try s.change { $0.accept("b", at: t(6)) }
        let f = try file(run(s, one, holds: { _ in false }).1)
        check(f["undecided"] as? Int == 1 && f["notHeld"] as? Int == 1 && f["sentCount"] as? Int == 2 && (f["taken"] as? [Any])?.isEmpty == true, "both reasons are counted, and add up to the list")
        let plain = try file(run(MemoryStore(), one, asksFirst: false).1)
        check(plain["undecided"] == nil && plain["notHeld"] == nil && (plain["taken"] as? [Any])?.count == 2, "an app that never asks writes neither word")
    }
    /// An app that takes a finished task out of its own file at once: `holds` says no, so nobody hears that it is done.
    @Test func aFinishedTaskIsToldOnlyWhileTheAppSaysItIsHeld() throws {
        let s = MemoryStore(); _ = run(s, one, asksFirst: false); try s.change { $0.finish("a", at: t(6)) }
        let gone = run(s, one, asksFirst: false, holds: { $0.id != "a" })
        check(gone.1?.taken.map(\.id) == ["b"] && gone.1?.notHeld == 1, "taken out of the file: not named, so it stays open there, which is the safe side")
        check(s.book.record("a")?.finishedAt == t(6) && s.book.record("a")?.item.note != nil, "the book still has it whole, with when it was finished")
        // What INTAKE.md tells such an app to answer.
        let told = run(s, one, asksFirst: false, holds: { $0.finishedAt != nil || $0.id != "a" })
        check(told.1?.taken.first { $0.id == "a" }?.done == true && told.1?.taken.first { $0.id == "a" }?.movedAt == t(1), "yes for a finished one: done is told")
        check(run(s, one, asksFirst: false, holds: { $0.finishedAt != nil || $0.id != "a" }).1?.taken.first { $0.id == "a" }?.done == true, "in every round, until the list lets it go")
    }
    /// The example in INTAKE.md, for a file several devices share.
    @Test func theExampleInTheGuideWorks() throws {
        final class Household {
            var file: [String: Item] = [:], fails = false
            func add(_ news: [IntakeNews]) throws { for n in news { switch n { case .new(let r), .newerParts(let r, _): try add(r); default: break } } }
            func add(_ r: IntakeRecord) throws { if fails { throw CocoaError(.fileWriteOutOfSpace) }; file[r.id] = r.item }
            func readBack() throws -> [String: Item] { file }
        }
        let household = Household(), store = MemoryStore(); var savedNow: [String: Item] = [:]
        func round() -> (IntakeResult, IntakeReceipt?) {
            var out: IntakeReceipt?
            let r = IntakeRound.run(store: store, shows: allFields, now: t(5), read: { IntakeReading(one) }, write: { out = $0 },
                                    holds: { task in savedNow[task.id]?.movedAt == task.item.movedAt && savedNow[task.id] != nil }) { news, book in
                try household.add(news)
                savedNow = try household.readBack()
                for lost in book.records where savedNow[lost.id] == nil { try household.add(lost) }
                savedNow = try household.readBack()
            }
            return (r, out)
        }
        check(round().1?.taken.count == 2, "both saved, both named")
        household.file["a"] = nil; household.fails = true
        check(round().1 == nil, "lost, and it can't be saved again: no receipt at all")
        household.fails = false
        check(round().1?.taken.count == 2 && household.file["a"]?.note != nil, "saved again from the book, whole, and named")
    }
}
