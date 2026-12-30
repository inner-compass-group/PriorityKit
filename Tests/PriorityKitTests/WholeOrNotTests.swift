import Foundation
import PriorityKit
import ForemostTwoWay
import Testing

/// H16, kit 1.16, whole or not at all (the user, Dec 29 2026: "I can't lose anything: flags, real due dates, start dates, planned dates, notes,
/// links, tags, priorities, repeats, or tasks inside tasks"). Before, a part the reader could not read was read as missing and the press was
/// still answered, so the task manager cleared the task and that part was gone. Made-up tasks only.
@Suite struct WholeOrNotTests {
    func read(_ items: String) throws -> PriorityKit.HandOffList {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("whole-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: root) }
        let f = root.appendingPathComponent("Mac A/Task Manager/For S.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        let written = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-60))
        try Data(#"{"format":"omnifocus-handoff-v1","app":"S","written":"\#(written)","items":[\#(items)]}"#.utf8).write(to: f)
        let list = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true })
        return try #require(list, "the list was refused")
    }
    let press = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-3600))

    @Test func H16_aTaskWithAPartThatCannotBeReadIsNeverAnsweredAsWhole() throws {
        let l = try read(#"{"id":"made-up-1","name":"One","note":"made up","due":"next Tuesday","priority":7,"planned":"2027-01-04T16:00:00Z","movedAt":"\#(press)"},"#
                       + #"{"id":"made-up-2","name":"Two","note":"made up","due":"2027-01-05T16:00:00Z","priority":2,"start":null,"movedAt":"\#(press)"}"#)
        let one = try #require(l.items.first { $0.id == "made-up-1" }), two = try #require(l.items.first { $0.id == "made-up-2" })
        #expect(one.unread == ["due", "priority"] && one.due == nil && one.priority == nil && one.note == "made up" && one.planned != nil, "the task still comes, with what could be read")
        #expect(one.movedAt != nil && !one.whole && two.whole && two.unread.isEmpty, "left out or null is not unread")
        let a = PriorityKit.Taken(one), b = PriorityKit.Taken(two)
        #expect(a.movedAt == nil && a.unread == ["due", "priority"], "its press is not answered, so the task manager clears nothing")
        #expect(b.movedAt == two.movedAt && b.unread.isEmpty)
        // And the receipt says which words, so the task manager can tell him why the task stays.
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("whole-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Mac A/S"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try PriorityKit.writeTaken(app: "S", taken: [a, b], sentCount: 2, keeps: [.note, .due, .priority, .planned], saved: true, to: folder)
        let any = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("omnifocus-taken.json")))
        let taken = try #require((any as? [String: Any])?["taken"] as? [[String: Any]])
        #expect(taken.count == 2 && taken[0]["movedAt"] == nil && taken[0]["unread"] as? [String] == ["due", "priority"])
        #expect(taken[1]["movedAt"] != nil && taken[1]["unread"] == nil)
    }

    /// A press whose own time can't be read is no press: the item is a title, and it says so.
    @Test func aPressThatCannotBeReadIsNamedToo() throws {
        let l = try read(#"{"id":"made-up-1","name":"One","note":"made up","movedAt":"just now"}"#)
        let one = try #require(l.items.first)
        #expect(one.movedAt == nil && one.unread == ["movedAt"] && !one.whole && PriorityKit.Taken(one).unread == ["movedAt"])
    }
}
