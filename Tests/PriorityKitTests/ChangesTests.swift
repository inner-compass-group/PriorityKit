import Foundation
import Testing
@testable import PriorityKit

/// SDK 1.9, changes flow back: a snooze, a planned day or an estimate
/// set in the task manager reaches the task's own app, which applies it once and answers. Made-up items only.
private let t0 = Date(timeIntervalSince1970: 1_797_955_200)
private func top(_ d: Data) -> [String: Any] { ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any]) ?? [:] }
private func edit(_ d: Data, _ f: (inout [String: Any]) -> Void) -> Data {
    var t = top(d); f(&t); return try! JSONSerialization.data(withJSONObject: t)
}

@Test func A1_A2_A3_requestsAreCheckedBeforeTheyAreWritten() throws {
    let all = Set(PriorityKit.ChangeKind.allCases)
    let good = [PriorityKit.Change(op: "op-1", kind: .snooze, id: "a", at: t0, date: t0.addingTimeInterval(86_400)),
                PriorityKit.Change(op: "op-2", kind: .plan, id: "b", at: t0, date: t0),
                PriorityKit.Change(op: "op-3", kind: .estimate, id: "c", at: t0, minutes: 25),
                PriorityKit.Change(op: "op-4", kind: .complete, id: "d", at: t0, baseRev: "7")]
    let data = try PriorityKit.changesFile(app: "S", changes: good, accepts: all, now: t0)
    #expect(PriorityKit.conformance(changes: data).isEmpty && PriorityKit.conformance(file: data).isEmpty)
    func changes(_ f: (inout [[String: Any]]) -> Void) -> [String] {
        PriorityKit.conformance(changes: edit(data) { t in var c = t["changes"] as! [[String: Any]]; f(&c); t["changes"] = c; t["count"] = c.count })
    }
    #expect(changes { $0[1]["op"] = "op-1" }.contains { $0.hasPrefix("A1") }, "the same op twice")
    #expect(changes { $0[0]["op"] = "" }.contains { $0.hasPrefix("A1") }, "no op")
    #expect(changes { $0[0]["kind"] = "rename" }.contains { $0.hasPrefix("A2") }, "a kind that changes the app's own fields")
    #expect(changes { $0[0]["date"] = nil }.contains { $0.hasPrefix("A3") }, "snooze with no date")
    #expect(changes { $0[2]["minutes"] = 0 }.contains { $0.hasPrefix("A3") }, "estimate of 0")
    #expect(changes { $0[3]["date"] = "2026-12-22T09:00:00-07:00" }.contains { $0.hasPrefix("A3") }, "complete with a value")
    #expect(PriorityKit.conformance(changes: edit(data) { $0["count"] = 9 }).contains { $0.hasPrefix("A1") }, "a cut-short file")
}

/// Rules A4 A5.
@Test func A4_A5_eachRequestIsAppliedOnceAndAnsweredWhileItIsListed() {
    var applied: [String] = []
    let c = [PriorityKit.Change(op: "op-1", kind: .plan, id: "a", at: t0, date: t0),
             PriorityKit.Change(op: "op-1", kind: .plan, id: "a", at: t0, date: t0),   // the same op twice in one file
             PriorityKit.Change(op: "op-2", kind: .complete, id: "b", at: t0)]
    let first = PriorityKit.answer(c, answered: [], current: { _ in .init(rev: nil) }, apply: { applied.append($0.op); return nil }, now: t0)
    #expect(applied == ["op-1", "op-2"] && first.map(\.op) == ["op-1", "op-2"] && first.allSatisfy { $0.result == .applied })
    // Read again (a second Mac, a reread): nothing is applied twice, and the same answers go out.
    let again = PriorityKit.answer(c, answered: first, current: { _ in .init(rev: nil) }, apply: { applied.append($0.op); return nil }, now: t0.addingTimeInterval(60))
    #expect(applied == ["op-1", "op-2"] && again == first)
    // Once the task manager drops op-1 from its file, its answer stops being sent.
    #expect(PriorityKit.answer([c[2]], answered: again, current: { _ in .init(rev: nil) }, apply: { _ in nil }).map(\.op) == ["op-2"])
    // The app may refuse, with its reason.
    let no = PriorityKit.answer([c[2]], answered: [], current: { _ in .init(rev: nil) }, apply: { _ in "already archived" })
    #expect(no.first?.result == .rejected && no.first?.reason == "already archived")
}

/// Rules A6.
@Test func A6_aRequestBasedOnAnOlderReadIsAConflictAndNotApplied() {
    var applied = 0
    let c = PriorityKit.Change(op: "op-1", kind: .estimate, id: "a", at: t0, minutes: 30, baseRev: "4")
    let a = PriorityKit.answer([c], answered: [], current: { _ in .init(rev: "5") }, apply: { _ in applied += 1; return nil }, now: t0)
    #expect(a.first?.result == .conflict && a.first?.rev == "5" && applied == 0)
    let same = PriorityKit.answer([c], answered: [], current: { _ in .init(rev: "4") }, apply: { _ in applied += 1; return nil }, now: t0)
    #expect(same.first?.result == .applied && applied == 1)
}

/// Rules A7.
@Test func A7_theOutboxKeepsEachRequestUntilItIsAnswered() {
    let a = PriorityKit.Change(op: "op-a", kind: .complete, id: "a", at: t0)
    let b = PriorityKit.Change(op: "op-b", kind: .reopen, id: "b", at: t0)
    let old = PriorityKit.Change(op: "op-old", kind: .complete, id: "c", at: t0.addingTimeInterval(-8 * 86_400))
    let r = PriorityKit.outbox([a, b, old], acks: [.init(op: "op-a", result: .applied, at: t0), .init(op: "op-stranger", result: .applied, at: t0)], now: t0)
    #expect(r.keep == [b] && r.answered.map(\.change) == [a] && r.expired == [old])
}

/// Rules A8.
@Test func A8_onlyAcceptedKindsAreSentAndUnknownItemsAreRefused() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("a8-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: root) }
    #expect(throws: PriorityKit.KitError.self) {
        try PriorityKit.writeChanges(app: "S", changes: [.init(kind: .snooze, id: "a", date: t0)], accepts: [.complete], to: root)
    }
    #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("Actions for S.json").path))
    let gone = PriorityKit.answer([.init(op: "op-1", kind: .complete, id: "gone", at: t0)], answered: [], current: { _ in nil }, apply: { _ in nil })
    #expect(gone.first?.result == .rejected)
    let odd = PriorityKit.answer([.init(op: "op-2", rawKind: "teleport", id: "a", at: t0)], answered: [], current: { _ in .init(rev: nil) }, apply: { _ in nil })
    #expect(odd.first?.result == .rejected && odd.first?.reason?.contains("teleport") == true)
}

@Test func F18_F19_F20_theFeedCarriesRevsAcceptedKindsAndAnswers() throws {
    let items = [PriorityKit.Item(id: "a", title: "A", priority: 2, rev: "3")]
    let data = try PriorityKit.feed(app: "S", items: items, accepts: [.snooze, .plan], acks: [.init(op: "op-1", result: .applied, at: t0)], now: t0)
    let t = top(data)
    #expect(PriorityKit.conformance(feed: data).isEmpty)
    #expect((t["capabilities"] as? [String])?.contains("actions") == true && (t["acceptsActions"] as? [String]) == ["plan", "snooze"])
    #expect(((t["items"] as? [[String: Any]])?.first?["rev"] as? String) == "3")
    #expect(PriorityKit.conformance(feed: edit(data) { var i = $0["items"] as! [[String: Any]]; i[0]["rev"] = ""; $0["items"] = i }).contains { $0.hasPrefix("F18") })
    #expect(PriorityKit.conformance(feed: edit(data) { $0["acceptsActions"] = ["rename"] }).contains { $0.hasPrefix("F19") })
    #expect(PriorityKit.conformance(feed: edit(data) { $0["capabilities"] = ["feed", "done"] }).contains { $0.hasPrefix("F19") })
    #expect(PriorityKit.conformance(feed: edit(data) { $0["acks"] = [["op": "op-1", "result": "maybe", "at": "2026-12-22T09:00:00-07:00"]] }).contains { $0.hasPrefix("F20") })
    #expect(PriorityKit.conformance(feed: edit(data) { $0["acks"] = [["op": "op-1", "result": "applied", "at": "2026-12-22T09:00:00-07:00"],
                                                                    ["op": "op-1", "result": "applied", "at": "2026-12-22T09:00:00-07:00"]] }).contains { $0.hasPrefix("F20") })
}

/// Both ends through real files: the task manager writes a request, the app reads it, applies it once and answers in its feed, and
/// the task manager's outbox lets it go.
@Test func A1_A5_A7_aRequestGoesThereAndItsAnswerComesBack() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("changes-\(UUID().uuidString)")
    let device = root.appendingPathComponent("Device1").appendingPathComponent("Task Manager")
    try FileManager.default.createDirectory(at: device, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: root) }
    let ask = PriorityKit.Change(kind: .snooze, id: "a", at: t0, date: t0.addingTimeInterval(3 * 86_400), baseRev: "1")
    try PriorityKit.writeChanges(app: "S", changes: [ask], accepts: [.snooze], to: device, now: t0)
    try PriorityKit.writeChanges(app: "S", changes: [ask], accepts: [.snooze], to: device, now: t0.addingTimeInterval(1))
    let read = PriorityKit.readChanges(app: "S", macs: root, isLocal: { _ in true })
    let list = try #require(read)
    #expect(list.changes == [ask] && list.seq == Int(t0.timeIntervalSince1970) + 1)
    var snoozed: [String: Date] = [:]
    let acks = PriorityKit.answer(list.changes, answered: [], current: { $0 == "a" ? .init(rev: "1") : nil },
                                  apply: { snoozed[$0.id] = $0.date; return nil })
    #expect(snoozed["a"] == ask.date)
    try PriorityKit.writeFeed(app: "S", items: [.init(id: "a", title: "A", priority: 2, rev: "2")], to: root, accepts: [.snooze], acks: acks)
    let feed = try Data(contentsOf: root.appendingPathComponent("S priorities.json"))
    let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
    let back = try d.decode([PriorityKit.Ack].self, from: JSONSerialization.data(withJSONObject: top(feed)["acks"] as Any))
    let r = PriorityKit.outbox([ask], acks: back, now: t0)
    #expect(r.keep.isEmpty && r.answered.first?.ack.result == .applied)
}
