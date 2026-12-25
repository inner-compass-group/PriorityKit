import Foundation
import Testing
@testable import PriorityKit

/// priorityctl doctor and versions: every shared file found and checked, and
/// each feed's version, from one level of the shared folder only.
@Test func priorityctlDoctorFindsEveryFileAndWhichBreakARule() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("doc-\(UUID().uuidString)")
    let mac = root.appendingPathComponent("Device1"), of = mac.appendingPathComponent("Task Manager"), cal = mac.appendingPathComponent("A")
    for d in [of, cal] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    defer { try? FileManager.default.removeItem(at: root) }
    try PriorityKit.writeFeed(app: "A", items: [.init(id: "a", title: "A", priority: 2)], to: mac)
    try Data(#"{"format":"priority-feed-v1","app":"B","written":"2026-12-22T09:00:00Z","items":[{"id":"b","title":"B"}]}"#.utf8)
        .write(to: mac.appendingPathComponent("B priorities.json"))
    try Data(#"{"format":"priority-done-v1","app":"A","written":"2026-12-22T09:00:00Z","count":0,"items":[]}"#.utf8)
        .write(to: of.appendingPathComponent("Done for A.json"))
    try Data(#"{"format":"calendar-requests-v1","app":"A","items":[]}"#.utf8).write(to: cal.appendingPathComponent("calendar-requests.json"))
    try Data("not a list".utf8).write(to: mac.appendingPathComponent("notes.txt"))
    let r = PriorityKit.doctor(macs: root)
    #expect(r.count == 4)
    #expect(r.filter { !$0.problems.isEmpty }.map { URL(fileURLWithPath: $0.path).lastPathComponent } == ["B priorities.json"])
    let v = PriorityKit.versions(macs: root)
    #expect(v.map(\.app) == ["A", "B"])
    #expect(v.first { $0.app == "A" }?.behind == false && (v.first { $0.app == "A" }?.seq ?? 0) >= 1 && v.first { $0.app == "A" }?.protocolVersion == 1)
    #expect(v.first { $0.app == "B" }?.behind == true)
}
