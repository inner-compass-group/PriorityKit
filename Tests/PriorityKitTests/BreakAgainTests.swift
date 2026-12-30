import Foundation
import Testing
import PriorityKit
@testable import ForemostTwoWay

/// Second round on kit 1.15 at c824e37c. Scratch folders, made-up tasks.
@Suite(.serialized) struct BreakAgainTests {
    let macs = FileManager.default.temporaryDirectory.appendingPathComponent("again-\(UUID().uuidString)"), now = Date()
    func t(_ s: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(s)) }
    @discardableResult func put(_ mac: String, _ text: String) throws -> URL {
        let f = macs.appendingPathComponent("\(mac)/Task Manager/For App.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(text.utf8).write(to: f); return f
    }
    func read() -> PriorityKit.HandOffList? { defer { try? FileManager.default.removeItem(at: macs) }; return PriorityKit.readHandOff(app: "App", macs: macs, isLocal: { _ in true }) }
    let head = #""format":"omnifocus-handoff-v1","app":"App""#

    /// Plant: OFP_PLANT_NOITEMS=1.
    @Test func aListWithNoItemsPartSaysNothing() throws {
        try put("M", #"{\#(head),"written":"\#(t(-10))","count":2}"#)
        #expect(read() == nil, "two tasks sent and none named: an app would drop both")
    }
    @Test func aListWhoseItemsAreNullSaysNothing() throws { try put("M", #"{\#(head),"written":"\#(t(-10))","count":2,"items":null}"#); #expect(read() == nil) }
    /// With no count, or a count of 0, the count check can't see it. Plant: OFP_PLANT_NOITEMS=1.
    @Test(arguments: ["", #","count":0"#]) func aListWithNoItemsPartAndNoCountSaysNothing(_ count: String) throws { try put("M", #"{\#(head),"written":"\#(t(-10))"\#(count)}"#); #expect(read() == nil) }
    @Test func anEmptyListIsStillAnAnswer() throws { try put("M", #"{\#(head),"written":"\#(t(-10))","count":0,"items":[]}"#); #expect(read()?.items.isEmpty == true) }
    /// A mark with a blank id is passed over; an item with one could be any task. Plant: OFP_PLANT_BLANKID=1.
    @Test func aBlankIdNamesNothing() throws {
        try put("M", #"{\#(head),"written":"\#(t(-10))","count":1,"items":[{"id":"b","name":"B"}],"removed":[{"id":" "}]}"#)
        let got = PriorityKit.readHandOff(app: "App", macs: macs, isLocal: { _ in true }); #expect(got?.removed == [] && got?.items.map(\.id) == ["b"])
        try put("M", #"{\#(head),"written":"\#(t(-10))","count":1,"items":[{"id":" ","name":"B"}]}"#); #expect(read() == nil)
    }
    @Test func aBlankIdNeverStopsTheReceipt() throws {
        try put("M", #"{\#(head),"written":"\#(t(-10))","count":2,"items":[{"id":" ","name":"A"},{"id":"b","name":"B"}]}"#)
        guard let got = read() else { return }   // nil would do too
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("again-\(UUID().uuidString)/App"); try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }
        #expect(throws: Never.self) { try PriorityKit.writeTaken(app: "App", taken: got.items.map { .init($0) }, sentCount: got.count, to: f) }
    }
    /// It may name a move, so it still holds the others up, but only for 60 days from when it changed on this device. Plant: OFP_PLANT_AHEADFILE=1.
    @Test func aBrokenListDatedAheadDoesNotBlockForGood() {
        let ahead = now.addingTimeInterval(400 * 86_400), came = now.addingTimeInterval(-61 * 86_400)
        #expect(PriorityKit.lastChange(ahead, here: came, now: now) == came)
        #expect(PriorityKit.lastChange(ahead, here: nil, now: now) == now && PriorityKit.lastChange(ahead, here: ahead, now: now) == now)
        #expect(PriorityKit.lastChange(came, here: now, now: now) == came, "a believable date stands")
        #expect(PriorityKit.lastChange(nil, here: now, now: now) == .distantFuture)
    }
    /// A source app, Dec 28 2026: the row and the moved task are told as one by the link both carry. Plant: OFP_PLANT_ANYTAKENLINK=1.
    @Test func H12_theReceiptSaysWhichItemATaskBecame() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("again-\(UUID().uuidString)/App"); try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }
        let own = PriorityKit.Taken(id: "a", at: now, link: URL(string: "sample://item/3")), web = PriorityKit.Taken(id: "b", at: now, link: URL(string: "https://example.com/3")), none = PriorityKit.Taken(id: "c", at: now)
        // A server's address is no app's own, and one with no host names no item.
        let other = ["ftp://example.com/3", "smb://server/3", "AFP://server/3", "sample:/item/3", "sample:item/3"].enumerated().map { PriorityKit.Taken(id: "o\($0)", at: now, link: URL(string: $1)) }
        try PriorityKit.writeTaken(app: "App", taken: [own, web, none] + other, sentCount: 8, to: f)
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: f.appendingPathComponent("omnifocus-taken.json"))) as? [String: Any]
        let taken = json?["taken"] as? [[String: Any]] ?? []
        #expect(taken.count == 8)
        let links = taken.map { $0["link"] as? String }
        #expect(links == ["sample://item/3"] + Array(repeating: nil, count: 7))
        #expect(taken.last.map { $0.keys.sorted() } == ["at", "done", "id"], "left out, as before")
    }
}
