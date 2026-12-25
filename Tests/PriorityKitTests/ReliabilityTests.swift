import Foundation
import Testing
@testable import PriorityKit

/// SDK 1.7, nothing silently lost.
private func top(_ d: Data) -> [String: Any] { ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any]) ?? [:] }
private let items: [PriorityKit.Item] = ["a", "b", "c"].map { .init(id: $0, title: $0.uppercased(), priority: 2) }

@Test func F15_everyFeedIsNumberedCountedAndSealed() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("f15-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: root) }
    try PriorityKit.writeFeed(app: "S", items: items, to: root)
    let first = top(try Data(contentsOf: root.appendingPathComponent("S priorities.json")))["seq"] as? Int ?? 0
    try PriorityKit.writeFeed(app: "S", items: items, to: root)
    let data = try Data(contentsOf: root.appendingPathComponent("S priorities.json"))
    let t = top(data)
    #expect((t["seq"] as? Int) == first + 1 || (t["seq"] as? Int ?? 0) > first)
    #expect((t["count"] as? Int) == 3)
    #expect((t["checksum"] as? String) == PriorityKit.checksum(ids: ["a", "b", "c"]))
    // Python's hashlib gives the same: sha256(b"a\nb\nc").
    #expect(PriorityKit.checksum(ids: ["a", "b", "c"]) == "ea7fb08b7a2dc4619ffb7c7bb38d95a2047935fa165d71b12efd3852a2e6d0cc")
    #expect(PriorityKit.conformance(feed: data).isEmpty && PriorityKit.torn(data) == nil)
    // A file cut short or edited by hand is caught.
    let cut = String(decoding: data, as: UTF8.self).replacingOccurrences(of: #""count" : 3"#, with: #""count" : 4"#)
    #expect(PriorityKit.torn(Data(cut.utf8)) != nil)
    var lost = t; lost["items"] = Array((t["items"] as! [Any]).dropLast())
    let lostData = try JSONSerialization.data(withJSONObject: lost)
    #expect(PriorityKit.conformance(feed: lostData).contains { $0.hasPrefix("F15") })
}

@Test func F15_aFeedThatSuddenlyDropsMostItemsIsHeldNotReadAsDone() {
    let ten = (1...10).map { "i\($0)" }
    let old = PriorityKit.Seal(seq: 5, ids: ten)
    #expect(PriorityKit.hold(new: .init(seq: 6, ids: Array(ten.prefix(9))), lastGood: old) == nil)
    #expect(PriorityKit.hold(new: .init(seq: 6, ids: []), lastGood: old) != nil)
    #expect(PriorityKit.hold(new: .init(seq: 6, ids: [], finishedOrRemoved: Set(ten)), lastGood: old) == nil)
    #expect(PriorityKit.hold(new: .init(seq: 4, ids: ten), lastGood: old) != nil)
    // A small list may empty out: two items finished in the app without the SDK is not a mass drop.
    #expect(PriorityKit.hold(new: .init(seq: 2, ids: []), lastGood: .init(seq: 1, ids: ["x", "y"])) == nil)
}

@Test func F16_feedSaysItsProtocolAndWhatItCanDo() throws {
    let t = top(try PriorityKit.feed(app: "S", items: items, capabilities: ["done", "ranked"]))
    #expect((t["protocolVersion"] as? Int) == 1)
    #expect((t["capabilities"] as? [String]) == ["done", "feed", "ranked"])
    let bad = #"{"format":"priority-feed-v1","app":"S","written":"2026-12-22T09:00:00Z","items":[],"protocolVersion":2,"capabilities":["teleport"]}"#
    #expect(PriorityKit.conformance(feed: Data(bad.utf8)).filter { $0.hasPrefix("F16") }.count == 2)
}

@Test func F17_removedItemsAreRecordedNeverJustMissing() throws {
    let now = Date()
    let data = try PriorityKit.feed(app: "S", items: items, removed: [.init(id: "z", at: now.addingTimeInterval(-60)), .init(id: "a", at: now),
                                                                       .init(id: "old", at: now.addingTimeInterval(-40 * 86_400))], now: now)
    let removed = (top(data)["removed"] as? [[String: Any]]) ?? []
    #expect(removed.compactMap { $0["id"] as? String } == ["z"])  // "a" is still open; "old" is past 30 days
    #expect(PriorityKit.conformance(feed: data).isEmpty)
    let bad = #"{"format":"priority-feed-v1","app":"S","written":"2026-12-22T09:00:00Z","items":[{"id":"a","title":"A","priority":2}],"removed":[{"id":"a","at":"2026-12-22T09:00:00Z","why":"lost"}]}"#
    #expect(PriorityKit.conformance(feed: Data(bad.utf8)).filter { $0.hasPrefix("F17") }.count == 2)
}

/// F15: the Master moved a feed away at 11:33, the next write restarted at seq 2, and ICG
/// Foremost held it as older than the 1798137420 it had seen. A missing file never numbers below the clock.
@Test func F15_aFeedWhoseFileWentMissingStillNumbersPastTheLastOne() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("f15gone-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("S priorities.json")
    try PriorityKit.writeFeed(app: "S", items: items, to: root)
    let before = top(try Data(contentsOf: file))["seq"] as? Int ?? 0
    try FileManager.default.removeItem(at: file)
    try PriorityKit.writeFeed(app: "S", items: items, to: root)
    let after = top(try Data(contentsOf: file))["seq"] as? Int ?? 0
    #expect(after >= before && after >= Int(Date().timeIntervalSince1970) - 60)
    #expect(PriorityKit.hold(new: .init(seq: after, ids: items.map(\.id)), lastGood: .init(seq: before, ids: items.map(\.id))) == nil)
}
