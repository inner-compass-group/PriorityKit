import Foundation
import Testing
@testable import PriorityKit

/// Mock-app suite:
/// a mock the task manager and a mock app share a made-up shared folder and play the review's scenarios end to end through the SDK's own
/// files: duplicate completion, reopen, snooze and estimate, crash between apply and ack, older rev, shrunk feed, two Macs same seq,
/// calendar interrupted, oldest and newest SDK. Made-up items only.
@Suite struct ScenarioTests {
    static let t0 = Date(timeIntervalSince1970: 1_797_955_200)

    /// A shared shared folder: Mac1 and Mac2, each with an "Task Manager" folder for the task manager's files.
    final class Room {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("scenario-\(UUID().uuidString)")
        func foremost(_ mac: String = "Mac1") -> URL { root.appendingPathComponent(mac).appendingPathComponent("Task Manager") }
        func app(_ mac: String = "Mac1") -> URL { root.appendingPathComponent(mac) }
        init() throws {
            for m in ["Mac1", "Mac2"] { try FileManager.default.createDirectory(at: foremost(m), withIntermediateDirectories: true) }
        }
        deinit { try? FileManager.default.removeItem(at: root) }
    }

    /// the task manager's side: writes "Done for <App>.json" and the change requests, reads the app's feed and its answers.
    struct MockForemost {
        let room: Room, app: String
        func writeDone(_ items: [PriorityKit.Done], mac: String = "Mac1", at: Date) throws {
            let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
            struct File: Encodable { var format = "priority-done-v1", app: String, written: Date, count: Int, items: [PriorityKit.Done] }
            let data = try e.encode(File(app: app, written: at, count: items.count, items: items))
            #expect(PriorityKit.conformance(done: data).isEmpty)
            try data.write(to: room.foremost(mac).appendingPathComponent("Done for \(app).json"))
        }
        func ask(_ changes: [PriorityKit.Change], accepts: Set<PriorityKit.ChangeKind>, at: Date) throws {
            try PriorityKit.writeChanges(app: app, changes: changes, accepts: accepts, to: room.foremost(), now: at)
        }
        func feed(mac: String = "Mac1") throws -> [String: Any] {
            let d = try Data(contentsOf: room.app(mac).appendingPathComponent("\(app) priorities.json"))
            #expect(PriorityKit.conformance(feed: d).isEmpty)
            return (try JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
        }
        func acks(mac: String = "Mac1") throws -> [PriorityKit.Ack] {
            let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
            return try d.decode([PriorityKit.Ack].self, from: JSONSerialization.data(withJSONObject: try feed(mac: mac)["acks"] ?? []))
        }
    }

    /// The app's side, as an app built on the SDK keeps it: its items with revs, the done keys it handled, the answers it saved.
    final class MockApp {
        let room: Room, name: String, accepts: Set<PriorityKit.ChangeKind>
        var items: [String: (rev: Int, open: Bool, start: Date?, minutes: Int?)] = [:]
        var handled: Set<String> = [], finishedHere: Set<String> = [], answered: [PriorityKit.Ack] = []
        var finishCount: [String: Int] = [:], reopenCount: [String: Int] = [:], applyCount: [String: Int] = [:]
        init(room: Room, name: String, ids: [String], accepts: Set<PriorityKit.ChangeKind> = [.snooze, .estimate, .complete, .reopen]) {
            self.room = room; self.name = name; self.accepts = accepts
            for id in ids { items[id] = (1, true, nil, nil) }
        }
        /// One pass, as at launch or on a timer: read done marks, read change requests, apply each once, write the feed with answers.
        /// `crashBeforeAck`: the app applies, then stops before it saves the answers or writes its feed.
        func pass(now: Date, crashBeforeAck: Bool = false) throws {
            if let done = PriorityKit.scanDone(app: name, macs: room.root, isLocal: { _ in true }) {
                let a = PriorityKit.actions(done.items, alreadyHandled: handled, finishedHere: finishedHere)
                // Counted as the SDK hands them out, so a repeat is caught even though this app would shrug it off
                // (an app that toggles, or logs each finish, would not).
                for id in a.finish {
                    finishCount[id, default: 0] += 1
                    if items[id]?.open == true { items[id]!.open = false; items[id]!.rev += 1; finishedHere.insert(id) }
                }
                for id in a.reopen {
                    reopenCount[id, default: 0] += 1
                    if items[id]?.open == false { items[id]!.open = true; items[id]!.rev += 1; finishedHere.remove(id) }
                }
                for d in done.items { handled.insert(PriorityKit.key(d)) }
            }
            var acks = answered
            if let list = PriorityKit.readChanges(app: name, macs: room.root, isLocal: { _ in true }, seconds: 5) {
                acks = PriorityKit.answer(list.changes, answered: answered, current: { id in self.items[id].map { .init(rev: String($0.rev)) } },
                                          apply: { c in
                    guard self.items[c.id] != nil else { return "not here" }
                    switch c.known {
                    case .snooze: self.items[c.id]!.start = c.date
                    case .estimate: self.items[c.id]!.minutes = c.minutes
                    case .complete: self.items[c.id]!.open = false
                    case .reopen: self.items[c.id]!.open = true
                    default: return "not taken"
                    }
                    self.items[c.id]!.rev += 1; self.applyCount[c.op, default: 0] += 1
                    return nil
                }, now: now)
            }
            if crashBeforeAck { return }
            answered = acks
            try write(now: now)
        }
        func write(now: Date, mac: String = "Mac1", only: [String]? = nil, removed: [PriorityKit.Removed] = []) throws {
            let ids = (only ?? items.keys.sorted()).filter { items[$0]?.open == true }
            try PriorityKit.writeFeed(app: name, items: ids.map { .init(id: $0, title: "Made-up \($0)", priority: 3, rev: String(items[$0]!.rev)) },
                                      to: room.app(mac), removed: removed, accepts: accepts, acks: answered, now: now)
        }
    }

    // 1. Duplicate completion: the same check-off reaches the app from two Macs and on every reread; it is finished once.
    @Test func S1_aCheckOffFromTwoMacsFinishesOnce() throws {
        let room = try Room(), fm = MockForemost(room: room, app: "Mock"), app = MockApp(room: room, name: "Mock", ids: ["a", "b"])
        let done = [PriorityKit.Done(id: "a", at: Self.t0, undone: false)]
        try fm.writeDone(done, mac: "Mac1", at: Self.t0)
        try fm.writeDone(done, mac: "Mac2", at: Self.t0)
        for i in 0..<3 { try app.pass(now: Self.t0.addingTimeInterval(Double(i) * 60)) }
        #expect(app.finishCount == ["a": 1] && app.items["a"]?.open == false && app.items["b"]?.open == true)
        let ids = ((try fm.feed()["items"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
        #expect(ids == ["b"])
    }

    // 2. Reopen: an undo reopens what the done file finished, once; an undo for something the app closed itself is left alone.
    @Test func S2_anUndoReopensOnlyWhatTheDoneFileFinished() throws {
        let room = try Room(), fm = MockForemost(room: room, app: "Mock"), app = MockApp(room: room, name: "Mock", ids: ["a", "b"])
        app.items["b"]!.open = false   // finished in the app itself
        try fm.writeDone([.init(id: "a", at: Self.t0, undone: false)], at: Self.t0)
        try app.pass(now: Self.t0)
        let undo = [PriorityKit.Done(id: "a", at: Self.t0, undone: false), .init(id: "a", at: Self.t0.addingTimeInterval(30), undone: true),
                    .init(id: "b", at: Self.t0.addingTimeInterval(30), undone: true)]
        try fm.writeDone(undo, at: Self.t0.addingTimeInterval(30))
        try app.pass(now: Self.t0.addingTimeInterval(60)); try app.pass(now: Self.t0.addingTimeInterval(120))
        #expect(app.reopenCount == ["a": 1] && app.items["a"]?.open == true && app.items["b"]?.open == false)
    }

    // 3. Snooze and estimate: both are applied once and answered; the task manager's outbox empties.
    @Test func S3_snoozeAndEstimateAreAppliedOnceAndAnswered() throws {
        let room = try Room(), fm = MockForemost(room: room, app: "Mock"), app = MockApp(room: room, name: "Mock", ids: ["a", "b"])
        let later = Self.t0.addingTimeInterval(2 * 86_400)
        let asks = [PriorityKit.Change(op: "op-s", kind: .snooze, id: "a", at: Self.t0, date: later, baseRev: "1"),
                    PriorityKit.Change(op: "op-e", kind: .estimate, id: "b", at: Self.t0, minutes: 45, baseRev: "1")]
        try fm.ask(asks, accepts: app.accepts, at: Self.t0)
        try app.pass(now: Self.t0.addingTimeInterval(10)); try app.pass(now: Self.t0.addingTimeInterval(20))
        #expect(app.applyCount == ["op-s": 1, "op-e": 1] && app.items["a"]?.start == later && app.items["b"]?.minutes == 45)
        let r = PriorityKit.outbox(asks, acks: try fm.acks(), now: Self.t0.addingTimeInterval(30))
        #expect(r.keep.isEmpty && r.answered.allSatisfy { $0.ack.result == .applied })
    }

    // 4. Crash between apply and ack: after the restart the request is not applied a second time (its rev moved), and it is answered.
    @Test func S4_aCrashAfterApplyingNeverAppliesTwice() throws {
        let room = try Room(), fm = MockForemost(room: room, app: "Mock"), app = MockApp(room: room, name: "Mock", ids: ["a"])
        let ask = PriorityKit.Change(op: "op-s", kind: .snooze, id: "a", at: Self.t0, date: Self.t0.addingTimeInterval(86_400), baseRev: "1")
        try fm.ask([ask], accepts: app.accepts, at: Self.t0)
        try app.pass(now: Self.t0.addingTimeInterval(10), crashBeforeAck: true)
        #expect(app.applyCount["op-s"] == 1 && app.answered.isEmpty)
        try app.pass(now: Self.t0.addingTimeInterval(20))
        #expect(app.applyCount["op-s"] == 1)
        let r = PriorityKit.outbox([ask], acks: try fm.acks(), now: Self.t0.addingTimeInterval(30))
        #expect(r.keep.isEmpty && r.answered.count == 1)
    }

    // 5. Older rev: the item changed in the app after the task manager read it; the request is a conflict with the new rev, not applied.
    @Test func S5_aRequestFromAnOlderReadIsAConflict() throws {
        let room = try Room(), fm = MockForemost(room: room, app: "Mock"), app = MockApp(room: room, name: "Mock", ids: ["a"])
        app.items["a"]!.rev = 3
        let ask = PriorityKit.Change(op: "op-e", kind: .estimate, id: "a", at: Self.t0, minutes: 20, baseRev: "2")
        try fm.ask([ask], accepts: app.accepts, at: Self.t0)
        try app.pass(now: Self.t0.addingTimeInterval(10))
        let ack = try #require(try fm.acks().first)
        #expect(ack.result == .conflict && ack.rev == "3" && app.items["a"]?.minutes == nil && app.applyCount.isEmpty)
    }

    // 6. Shrunk feed: a feed that suddenly drops most items is held; the same drop with each item listed as removed is taken.
    @Test func S6_aShrunkFeedIsHeldUnlessTheDropsAreListed() throws {
        let room = try Room(), fm = MockForemost(room: room, app: "Mock")
        let ids = (1...10).map { "i\($0)" }, app = MockApp(room: room, name: "Mock", ids: ids)
        try app.write(now: Self.t0)
        func seal(_ top: [String: Any]) -> PriorityKit.Seal {
            let items = (top["items"] as? [[String: Any]]) ?? [], removed = (top["removed"] as? [[String: Any]]) ?? []
            return .init(seq: (top["seq"] as? NSNumber)?.intValue, ids: items.compactMap { $0["id"] as? String },
                         finishedOrRemoved: Set(removed.compactMap { $0["id"] as? String }))
        }
        let good = seal(try fm.feed())
        try app.write(now: Self.t0.addingTimeInterval(60), only: ["i1"])
        #expect(PriorityKit.hold(new: seal(try fm.feed()), lastGood: good) != nil)
        try app.write(now: Self.t0.addingTimeInterval(120), only: ["i1"], removed: ids.dropFirst().map { .init(id: $0, at: Self.t0) })
        #expect(PriorityKit.hold(new: seal(try fm.feed()), lastGood: good) == nil)
    }

    // 7. Two Macs, same seq: neither copy is held as older, a lower seq is, and the next write numbers past both.
    @Test func S7_twoMacsWithTheSameSeqAreBothTaken() throws {
        let room = try Room(), fm = MockForemost(room: room, app: "Mock"), app = MockApp(room: room, name: "Mock", ids: ["a", "b"])
        var s1: Int?, s2: Int?
        // A seq is the real clock's second (F15), so both are written again when the second changed between them (Dec 25 2026: it failed
        // on a busy Mac).
        for _ in 0..<20 {
            try app.write(now: Self.t0, mac: "Mac1"); try app.write(now: Self.t0, mac: "Mac2")
            s1 = (try fm.feed(mac: "Mac1")["seq"] as? NSNumber)?.intValue; s2 = (try fm.feed(mac: "Mac2")["seq"] as? NSNumber)?.intValue
            if s1 == s2 { break }
            Thread.sleep(forTimeInterval: 1.05)
        }
        #expect(s1 != nil && s1 == s2)
        let a = PriorityKit.Seal(seq: s1, ids: ["a", "b"]), b = PriorityKit.Seal(seq: s2, ids: ["a", "b"])
        #expect(PriorityKit.hold(new: b, lastGood: a) == nil)
        #expect(PriorityKit.hold(new: .init(seq: (s1 ?? 1) - 1, ids: ["a", "b"]), lastGood: a) != nil)
        try app.write(now: Self.t0.addingTimeInterval(60), mac: "Mac1")
        #expect(((try fm.feed(mac: "Mac1")["seq"] as? NSNumber)?.intValue ?? 0) > (s2 ?? 0))
    }

    // 8. Calendar interrupted: a request list cut short mid-write leaves the whole earlier list beside it (C5).
    @Test func S8_aCalendarListCutShortLeavesTheLastGoodOne() throws {
        let room = try Room(), folder = room.app().appendingPathComponent("Mock")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let one = PriorityKit.CalendarRequest(id: "r1", title: "Made-up practice", start: Self.t0, end: Self.t0.addingTimeInterval(3600))
        try PriorityKit.writeCalendarRequests(app: "Mock", items: [one], to: folder)
        try PriorityKit.writeCalendarRequests(app: "Mock", items: [one, .init(id: "r2", title: "Made-up review", start: Self.t0, end: Self.t0.addingTimeInterval(1800))], to: folder)
        let file = folder.appendingPathComponent("calendar-requests.json")
        try Data("{\"format\":\"calendar-requests-v1\",\"app\":\"Mo".utf8).write(to: file)
        #expect(!PriorityKit.conformance(calendar: try Data(contentsOf: file)).isEmpty)
        let kept = try Data(contentsOf: PriorityKit.lastGood(file))
        #expect(PriorityKit.conformance(calendar: kept).isEmpty)
        let titles = ((try JSONSerialization.jsonObject(with: kept) as? [String: Any])?["items"] as? [[String: Any]])?.compactMap { $0["title"] as? String }
        #expect(titles == ["Made-up practice"])
    }

    // 9. Oldest and newest SDK: a first-version feed (no sdk, seq or checksum) and one from a newer SDK with a field this one doesn't
    // know both read; the newer one is not called behind, an older one is.
    @Test func S9_oldestAndNewestFeedsBothRead() throws {
        let oldest = #"{"format":"priority-feed-v1","app":"Old","written":"2026-11-20T10:00:00Z","items":[{"id":"a","title":"Made-up A","priority":3}]}"#
        #expect(PriorityKit.conformance(feed: Data(oldest.utf8)).isEmpty)
        #expect(PriorityKit.behind(feed: Data(oldest.utf8)) == nil)
        let newer = #"{"format":"priority-feed-v1","app":"New","written":"2027-06-01T10:00:00Z","protocolVersion":1,"sdk":{"name":"PriorityKit","version":"9.0.0"},"futureField":{"x":1},"items":[{"id":"a","title":"Made-up A","priority":2,"futureItemField":true}]}"#
        #expect(PriorityKit.conformance(feed: Data(newer.utf8)).isEmpty)
        #expect(PriorityKit.behind(feed: Data(newer.utf8)) == nil)
        let older = newer.replacingOccurrences(of: "9.0.0", with: "1.0.0")
        #expect(PriorityKit.behind(feed: Data(older.utf8)) != nil)
    }
}
