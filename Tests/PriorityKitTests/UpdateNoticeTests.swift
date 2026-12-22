import Foundation
import Testing
@testable import PriorityKit

/// D9, SDK 1.8.
@Test func D9_aNewerSDKInTheDoneFileIsNoticedAndAnOlderFeedFailsTheCheck() throws {
    func done(_ v: String?) -> Data {
        let l = v.map { #","latestSdk":{"version":"\#($0)","tag":"sdk/PriorityKit/v\#($0)","notes":"n"}"# } ?? ""
        return Data(#"{"format":"priority-done-v1","app":"U","written":"2026-12-22T10:00:00Z","count":0,"items":[]\#(l)}"#.utf8)
    }
    #expect(PriorityKit.conformance(done: done("9.0.0")).isEmpty)
    #expect(PriorityKit.conformance(done: Data(#"{"format":"priority-done-v1","app":"U","written":"2026-12-22T10:00:00Z","items":[],"latestSdk":{"version":"9"}}"#.utf8)).contains { $0.hasPrefix("D9") })
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("d9-\(UUID().uuidString)")
    let mac = root.appendingPathComponent("Device1"), of = mac.appendingPathComponent("Task Manager")
    try FileManager.default.createDirectory(at: of, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: root) }
    let feedURL = mac.appendingPathComponent("U priorities.json"), note = mac.appendingPathComponent("U sdk-update.txt")
    // A newer one: noticed, the note file written, and this copy's feed fails the check.
    try done("9.0.0").write(to: of.appendingPathComponent("Done for U.json"))
    _ = PriorityKit.scanDone(app: "U", macs: root, isLocal: { _ in true })
    #expect(PriorityKit.sdkUpdate?.version == "9.0.0" && PriorityKit.sdkUpdateLine?.contains("9.0.0 is available") == true)
    try PriorityKit.writeFeed(app: "U", items: [.init(id: "a", title: "A", priority: 2)], to: mac)
    #expect(FileManager.default.fileExists(atPath: note.path))
    #expect(PriorityKit.behind(feed: try Data(contentsOf: feedURL), at: feedURL) == "SDK behind: \(PriorityKit.version), newest 9.0.0")
    // The same version: nothing to do, and the note goes away.
    try done(PriorityKit.version).write(to: of.appendingPathComponent("Done for U.json"))
    _ = PriorityKit.scanDone(app: "U", macs: root, isLocal: { _ in true })
    #expect(PriorityKit.sdkUpdate == nil)
    try PriorityKit.writeFeed(app: "U", items: [.init(id: "a", title: "A", priority: 2)], to: mac)
    #expect(!FileManager.default.fileExists(atPath: note.path))
    #expect(PriorityKit.behind(feed: try Data(contentsOf: feedURL), at: feedURL) == nil)
    // No latestSdk: ignored. An older feed still fails against this checker's own version.
    try done(nil).write(to: of.appendingPathComponent("Done for U.json"))
    #expect(PriorityKit.behind(feed: try Data(contentsOf: feedURL), at: feedURL) == nil)
    let old = #"{"format":"priority-feed-v1","app":"U","written":"2026-12-22T09:00:00Z","items":[],"sdk":{"name":"PriorityKit","version":"1.6.0"}}"#
    #expect(PriorityKit.behind(feed: Data(old.utf8)) == "SDK behind: 1.6.0, newest \(PriorityKit.version)")
    #expect(PriorityKit.older("1.9.0", than: "1.10.0"))
}
