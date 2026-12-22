import Foundation
import Testing
@testable import PriorityKit

/// SDK 1.6.
@Test func F13_feedSaysWhichSDKWroteIt() throws {
    let data = try PriorityKit.feed(app: "S", items: [.init(id: "a", title: "A", priority: 2)])
    let sdkMark = top(data)["sdk"] as? [String: String]
    let sdk = try #require(sdkMark)
    #expect(sdk["name"] == "PriorityKit" && sdk["version"] == PriorityKit.version)
    #expect(!Integrationless.older(PriorityKit.version, than: "1.6.0"))
    // An app can't write its own over the SDK's.
    let forced = try PriorityKit.feed(app: "S", items: [.init(id: "a", title: "A", priority: 2)], extras: ["sdk": .text("9.9")])
    let forcedVersion = (top(forced)["sdk"] as? [String: String])?["version"]
    #expect(forcedVersion == PriorityKit.version)
    // A hand-written or broken one is caught; a feed without one still passes (script apps, older SDKs).
    let bad = #"{"format":"priority-feed-v1","app":"S","written":"2026-12-22T09:00:00Z","items":[],"sdk":{"name":"PriorityKit","version":"1.x"}}"#
    #expect(PriorityKit.conformance(feed: Data(bad.utf8)).contains { $0.hasPrefix("F13") })
    // The script form: name stays exactly PriorityKit, route and by beside it.
    let script = #"{"format":"priority-feed-v1","app":"S","written":"2026-12-22T09:00:00Z","items":[],"sdk":{"name":"PriorityKit","version":"1.6.0","route":"script","by":"Tools/foremost-feed.py"}}"#
    #expect(PriorityKit.conformance(feed: Data(script.utf8)).isEmpty)
    let renamed = script.replacingOccurrences(of: #""name":"PriorityKit""#, with: #""name":"PriorityKit 1.6 rules, script route""#)
    #expect(PriorityKit.conformance(feed: Data(renamed.utf8)).contains { $0.hasPrefix("F13") })
    let badRoute = script.replacingOccurrences(of: #""route":"script""#, with: #""route":"by hand""#)
    #expect(PriorityKit.conformance(feed: Data(badRoute.utf8)).contains { $0.hasPrefix("F13") })
    let none = #"{"format":"priority-feed-v1","app":"S","written":"2026-12-22T09:00:00Z","items":[]}"#
    #expect(PriorityKit.conformance(feed: Data(none.utf8)).isEmpty)
}

@Test func D8_F14_pingInTheDoneFileComesBackInTheNextFeed() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("rt-\(UUID().uuidString)")
    let mac = root.appendingPathComponent("Device1").appendingPathComponent("Task Manager")
    try FileManager.default.createDirectory(at: mac, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: root) }
    let done = #"{"format":"priority-done-v1","app":"RT","written":"2026-12-22T09:20:00Z","count":0,"items":[],"ping":{"id":"foremost-1797955200","at":"2026-12-22T09:20:00Z"}}"#
    #expect(PriorityKit.conformance(done: Data(done.utf8)).isEmpty)
    try Data(done.utf8).write(to: mac.appendingPathComponent("Done for RT.json"))
    let list = PriorityKit.scanDone(app: "RT", macs: root, isLocal: { _ in true })  // scanDone: no timed thread, so the stuck-read test's counter is untouched
    let read = try #require(list)
    #expect(read.ping?.id == "foremost-1797955200")
    // The next feed carries it back by itself.
    let feed = try PriorityKit.feed(app: "RT", items: [.init(id: "a", title: "A", priority: 3)])
    let echoed = top(feed)["pingEcho"] as? [String: Any]
    let echo = try #require(echoed)
    #expect(echo["id"] as? String == "foremost-1797955200")
    #expect(PriorityKit.conformance(feed: feed).isEmpty)
    // Another app's feed never echoes it.
    let other = try PriorityKit.feed(app: "Other", items: [.init(id: "a", title: "A", priority: 3)])
    let otherEcho = top(other)["pingEcho"]
    #expect(otherEcho == nil)
    // A broken ping is caught on both sides.
    #expect(PriorityKit.conformance(done: Data(done.replacingOccurrences(of: #""id":"foremost-1797955200","#, with: "").utf8)).contains { $0.hasPrefix("D8") })
    let badEcho = #"{"format":"priority-feed-v1","app":"S","written":"2026-12-22T09:00:00Z","items":[],"pingEcho":{"id":""}}"#
    #expect(PriorityKit.conformance(feed: Data(badEcho.utf8)).contains { $0.hasPrefix("F14") })
}

private func top(_ d: Data) -> [String: Any] { ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any]) ?? [:] }
private enum Integrationless {
    static func older(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedAscending }
}
