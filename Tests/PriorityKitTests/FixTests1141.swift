import Foundation
import Testing
@testable import PriorityKit

/// Three ways an app's feed stopped being written.
@Test func F15_aDamagedNumberNeverStopsTheNextFeed() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kit-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let f = dir.appendingPathComponent("Made Up priorities.json")
    for n in ["9223372036854775807", "1e300", "-5"] {
        try Data("{\"seq\":\(n)}".utf8).write(to: f)
        #expect(PriorityKit.lastSeq(f) == 0 && PriorityKit.nextSeq(f) > 1_700_000_000)
    }
}
@Test func F12_aClockThatRanAheadNeverStopsTheFeed() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000), later = now.addingTimeInterval(86_400)
    let d = try PriorityKit.feed(app: "Made Up", items: [], finished: [.init(id: "a", at: later)], removed: [.init(id: "b", at: later)], now: now)
    #expect(PriorityKit.finishedList([.init(id: "a", at: later)], open: [], now: now).first?.at == now && !d.isEmpty)
}
@Test func F1_aValueThatIsNoNumberIsLeftOut() throws {
    let d = try PriorityKit.feed(app: "Made Up", items: [], extras: ["share": .decimal(.nan), "kept": .decimal(0.5)])
    let top = try #require(try JSONSerialization.jsonObject(with: d) as? [String: Any])
    #expect(top["share"] == nil && top["kept"] as? Double == 0.5)
}
@Test func F5_aGroupSetLaterIsWrittenTheSameWay() throws {
    var i = PriorityKit.Item(id: "a", title: "Made up", priority: 3); i.group = "b"
    let d = try PriorityKit.feed(app: "Made Up", items: [i])
    #expect(String(decoding: d, as: UTF8.self).contains("\"BB\""))
}
