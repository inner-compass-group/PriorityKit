import Foundation
import Testing
@testable import PriorityKit

/// SDK 1.12, the destructive failure suite (outside review, Dec 22 2026; coordinator: "pause growing the protocol ... build a
/// destructive failure-test suite"). Made-up apps and data only. Each case is proved with a planted fault.
@Suite struct FailureSuiteTests {
    static func folder() throws -> URL {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("fail-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); return f
    }
    static func done(_ root: URL, mac: String, written: Date, id: String) throws {
        let dir = root.appendingPathComponent(mac).appendingPathComponent("Task Manager")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = ISO8601DateFormatter()
        try Data(#"{"format":"priority-done-v1","app":"S","written":"\#(f.string(from: written))","items":[{"id":"\#(id)","at":"\#(f.string(from: written))"}]}"#.utf8)
            .write(to: dir.appendingPathComponent("Done for S.json"))
    }

    /// G9 (gap 9): a Mac whose clock jumped a day ahead must not win over a Mac with the right time.
    @Test func G9_aClockADayAheadNeverWins() throws {
        let root = try Self.folder(); defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        try Self.done(root, mac: "Fast", written: now.addingTimeInterval(86_400), id: "stale")
        try Self.done(root, mac: "Right", written: now.addingTimeInterval(-60), id: "fresh")
        #expect(PriorityKit.scanDone(app: "S", macs: root, isLocal: { _ in true }, now: now)?.items.map(\.id) == ["fresh"])
        // Only the fast Mac's file: it is still read, never dropped.
        try FileManager.default.removeItem(at: root.appendingPathComponent("Right"))
        #expect(PriorityKit.scanDone(app: "S", macs: root, isLocal: { _ in true }, now: now)?.items.map(\.id) == ["stale"])
    }
    @Test func G9_believableTimesStillGoByTime() throws {
        let now = Date(), a = URL(fileURLWithPath: "/a"), b = URL(fileURLWithPath: "/b")
        #expect(PriorityKit.newer((now, a), than: (now.addingTimeInterval(-5), b), now: now))
        #expect(PriorityKit.newer((now.addingTimeInterval(1800), a), than: (now, b), now: now))   // within the slack
        #expect(PriorityKit.newer((now.addingTimeInterval(-86_400), a), than: (now.addingTimeInterval(7200), b), now: now))
    }

    /// Gap 5: a a cloud drive conflicted copy is never read as the list, and is reported.
    @Test func X5_G8_aConflictedCopyIsReportedNeverRead() throws {
        let root = try Self.folder(); defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        try Self.done(root, mac: "Mac1", written: now.addingTimeInterval(-120), id: "real")
        let dir = root.appendingPathComponent("Mac1").appendingPathComponent("Task Manager")
        let copy = dir.appendingPathComponent("Done for S (Mac2's conflicted copy 2026-12-22).json")
        try Data(contentsOf: dir.appendingPathComponent("Done for S.json")).write(to: copy)
        try Data("unrelated".utf8).write(to: dir.appendingPathComponent("Done for Somebody.json"))
        #expect(PriorityKit.scanDone(app: "S", macs: root, isLocal: { _ in true }, now: now)?.file.lastPathComponent == "Done for S.json")
        #expect(PriorityKit.conflictedCopies(of: "Done for S.json", macs: root).map(\.lastPathComponent) == [copy.lastPathComponent])
        try Data("{}".utf8).write(to: root.appendingPathComponent("Mac1").appendingPathComponent("S priorities (Mac2's conflicted copy).json"))
        let flagged = PriorityKit.doctor(macs: root).filter { $0.problems.contains { $0.hasPrefix("G8") } }.map { ($0.path as NSString).lastPathComponent }.sorted()
        #expect(flagged == [copy.lastPathComponent, "S priorities (Mac2's conflicted copy).json"].sorted())
    }
}

/// Gap 1: a crash between applying a change and answering it never applies it twice, even with no baseRev.
@Suite struct AppliedLogTests {
    struct Stop: Error {}
    @Test func X1_aCrashBetweenApplyAndAckNeverAppliesTwice() throws {
        let dir = try FailureSuiteTests.folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("applied.json")
        let c = PriorityKit.Change(op: "op-1", kind: .estimate, id: "a", minutes: 30)   // no baseRev: the rev check can't save it
        var applied = 0, rev = 1
        // First run: apply happens, then the app stops before the answer is saved.
        let first = try PriorityKit.AppliedLog(url: url)
        let ran = Result { try PriorityKit.answer([c], log: first, current: { _ in .init(rev: String(rev)) }, apply: { _ in
            applied += 1; rev += 1; return nil }) }
        _ = ran
        // Simulate the stop: put back the log as it was saved before apply (started, no answer).
        let started = #"{"entries":[{"op":"op-1","started":"2026-12-23T06:00:00Z"}],"format":"priority-applied-v1"}"#
        try Data(started.utf8).write(to: url)
        let second = try PriorityKit.AppliedLog(url: url)
        #expect(second.unfinished == ["op-1"])
        let acks = try PriorityKit.answer([c], log: second, current: { _ in .init(rev: String(rev)) }, apply: { _ in applied += 1; return nil })
        #expect(applied == 1 && acks.first?.result == .conflict && acks.first?.rev == "2")
        // And again: the same answer, still applied once.
        let third = try PriorityKit.AppliedLog(url: url)
        #expect(try PriorityKit.answer([c], log: third, current: { _ in .init(rev: "2") }, apply: { _ in applied += 1; return nil }).first?.result == .conflict && applied == 1)
    }
    @Test func X1_normalPassAppliesOnceAndRemembers() throws {
        let dir = try FailureSuiteTests.folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("applied.json"), c = PriorityKit.Change(op: "op-2", kind: .complete, id: "a")
        var n = 0
        #expect(try PriorityKit.answer([c], log: .init(url: url), current: { _ in .init(rev: nil) }, apply: { _ in n += 1; return nil }).first?.result == .applied)
        #expect(try PriorityKit.answer([c], log: .init(url: url), current: { _ in .init(rev: nil) }, apply: { _ in n += 1; return nil }).first?.result == .applied && n == 1)
        // Rejected for its own sake (no such item): answered with no started mark, never applied.
        let bad = PriorityKit.Change(op: "op-3", kind: .complete, id: "gone")
        #expect(try PriorityKit.answer([bad], log: .init(url: url), current: { _ in nil }, apply: { _ in n += 1; return nil }).first?.result == .rejected && n == 1)
    }
    @Test func X1_anUnreadableLogStopsInsteadOfStartingEmpty() throws {
        let dir = try FailureSuiteTests.folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("applied.json"); try Data("{\"entr".utf8).write(to: url)
        #expect(throws: (any Error).self) { try PriorityKit.AppliedLog(url: url) }
    }
}

/// Gap 7: missing, downloading, invalid, timed out and truly empty are told apart; none is read as an empty list.
@Suite struct ReadStateTests {
    @Test func X7_eachWayOfHavingNothingIsNamed() throws {
        let root = try FailureSuiteTests.folder(); defer { try? FileManager.default.removeItem(at: root) }
        #expect(PriorityKit.doneState(app: "S", macs: root, isLocal: { _ in true }) == .missing)
        let dir = root.appendingPathComponent("Mac1").appendingPathComponent("Task Manager")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("Done for S.json")
        try Data(#"{"format":"priority-done-v1","app":"S","wri"#.utf8).write(to: file)          // cut short
        #expect(PriorityKit.doneState(app: "S", macs: root, isLocal: { _ in true }) == .invalid)
        #expect(PriorityKit.doneState(app: "S", macs: root, isLocal: { _ in false }) == .downloading)   // online only
        #expect(PriorityKit.readDoneList(app: "S", macs: root, isLocal: { _ in false }) == nil)          // never an empty list
        try Data(#"{"format":"priority-done-v1","app":"S","written":"2026-12-22T10:00:00Z","items":[]}"#.utf8).write(to: file)
        #expect(PriorityKit.doneState(app: "S", macs: root, isLocal: { _ in true }) == .ok(count: 0))
        // A drive that never answers.
        #expect(PriorityKit.doneState(app: "S", macs: root, isLocal: { _ in Thread.sleep(forTimeInterval: 0.5); return true }, seconds: 0.1) == .timedOut)
    }
}

/// Gap 6: a Done file and an Actions request finishing the same item run the app's handler once.
@Suite struct MutatorTests {
    @Test func X6_bothCompletionPathsRunTheHandlerOnce() throws {
        var closed: [String: Bool] = ["a": false, "b": false], calls: [PriorityKit.Mutation] = []
        let m = PriorityKit.Mutator(isClosed: { closed[$0] }, handle: { mu in
            calls.append(mu)
            if case .close(let i) = mu { closed[i] = true }
            if case .reopen(let i) = mu { closed[i] = false }
            return nil })
        let fromDone = m.run(done: (finish: ["a"], reopen: []))
        let ack = PriorityKit.answer([.init(op: "op-a", kind: .complete, id: "a")], answered: [], current: { _ in .init(rev: nil) }, apply: m.apply)
        #expect(fromDone.finished == ["a"] && ack.first?.result == .applied)   // already closed: answered applied, no second call
        #expect(calls == [.close("a")])
        // The other order: Actions first, then the Done file.
        _ = PriorityKit.answer([.init(op: "op-b", kind: .complete, id: "b")], answered: [], current: { _ in .init(rev: nil) }, apply: m.apply)
        #expect(m.run(done: (finish: ["b"], reopen: [])).finished.isEmpty && calls == [.close("a"), .close("b")])
        #expect(m.apply(.init(op: "op-x", kind: .complete, id: "nope")) == "no item nope")
    }
}

/// a source app, Dec 22 2026, 11:45 PM: --strict must fail a feed with no sdk stamp; plain checks still pass it.
@Test func strictFailsAFeedWithNoSdkStamp() {
    let bare = Data(#"{"format":"priority-feed-v1","app":"Old","written":"2026-11-20T10:00:00Z","items":[{"id":"a","title":"Made-up A","priority":3}]}"#.utf8)
    #expect(PriorityKit.conformance(file: bare).isEmpty && PriorityKit.behind(feed: bare) == nil)
    #expect(PriorityKit.unstamped(feed: bare) != nil)
    let stamped = Data(#"{"format":"priority-feed-v1","app":"New","written":"2026-11-20T10:00:00Z","sdk":{"name":"PriorityKit","version":"1.11.0"},"items":[]}"#.utf8)
    #expect(PriorityKit.unstamped(feed: stamped) == nil)
}
