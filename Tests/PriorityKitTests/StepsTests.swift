import Foundation
import PriorityKit
import ForemostTwoWay
import Testing

/// H20, kit 1.16. the user, Dec 29 2026: "I can't lose anything: flags, real due dates, start dates, planned dates, notes, links, tags,
/// priorities, repeats, or tasks inside tasks." Made-up tasks only.
@Suite struct StepsTests {
    func read(_ item: String) throws -> PriorityKit.HandOffItem {
        let r = FileManager.default.temporaryDirectory.appendingPathComponent("steps-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: r) }
        let f = r.appendingPathComponent("Mac A/Task Manager/For S.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        let written = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-60))
        try Data(#"{"format":"omnifocus-handoff-v1","app":"S","written":"\#(written)","items":[\#(item)]}"#.utf8).write(to: f)
        let got = PriorityKit.readHandOff(app: "S", macs: r, isLocal: { _ in true })   // not inside #require: its closure must be Sendable
        let list = try #require(got, "the list was refused")
        return try #require(list.items.first)
    }
    let press = #""movedAt":"2027-01-08T16:59:00Z""#

    @Test func H20_tasksInsideATaskArriveEachWithItsOwnParts() throws {
        let i = try read(#"{"id":"made-up-1","name":"One",\#(press),"inOrder":true,"steps":["#
            + #"{"id":"made-up-1a","name":"First","place":0,"note":"its own note","flagged":true,"due":"2027-01-10T16:00:00Z"},"#
            + #"{"id":"made-up-1b","name":"Second","place":1,"doneAt":"2027-01-02T10:00:00Z","steps":[{"id":"made-up-1b1","name":"Deep","place":0}]}]}"#)
        let s = try #require(i.steps)
        #expect(s.map(\.id) == ["made-up-1a", "made-up-1b"] && i.inOrder == true && i.whole)
        #expect(s[0].note == "its own note" && s[0].flagged == true && s[0].due != nil, "a step keeps its own note, flag and date")
        #expect(s[1].doneAt != nil && s[1].steps?.first?.id == "made-up-1b1", "a finished step stays, and steps go as deep as he made them")
        #expect(try read(#"{"id":"made-up-2","name":"Two"}"#).steps == nil, "a task with none is given none")
        #expect(Set(PriorityKit.HandOffField.allCases.map(\.rawValue)).contains("steps"), "an app can say it keeps steps")
    }
    /// The writer may list them sorted by id: the reader gives them in his order.
    @Test func H20_stepsComeInHisOrderNotTheFilesOrder() throws {
        let i = try read(#"{"id":"made-up-1","name":"One","steps":[{"id":"made-up-a","name":"Last","place":2},{"id":"made-up-b","name":"First","place":0},{"id":"made-up-c","name":"Middle","place":1}]}"#)
        #expect(i.steps?.map(\.name) == ["First", "Middle", "Last"])
    }
    /// One step that can't be read whole: the task is not whole, and its press is not answered.
    @Test func H20_oneStepThatCannotBeReadKeepsTheWholeTaskBack() throws {
        let i = try read(#"{"id":"made-up-1","name":"One",\#(press),"steps":[{"id":"made-up-1a","name":"First"},{"id":"made-up-1b","name":"Second","due":"next week"}]}"#)
        #expect(i.unread == ["steps"] && !i.whole)
        #expect(PriorityKit.Taken(i, at: Date()).movedAt == nil, "the press is not answered")
        let noId = try read(#"{"id":"made-up-1","name":"One",\#(press),"steps":[{"name":"No id"}]}"#)
        #expect(noId.unread == ["steps"] && noId.steps == nil)
    }
    /// The same step twice would be saved twice, or cleared while one copy is unsaved.
    @Test func H20_aStepNamedTwiceIsNotRead() throws {
        let i = try read(#"{"id":"made-up-1","name":"One",\#(press),"steps":[{"id":"made-up-1a","name":"A"},{"id":"made-up-1b","name":"B","steps":[{"id":"made-up-1a","name":"A again"}]}]}"#)
        #expect(i.unread == ["steps"] && !i.whole)
        let own = try read(#"{"id":"made-up-1","name":"One",\#(press),"steps":[{"id":"made-up-1","name":"Itself"}]}"#)
        #expect(own.unread == ["steps"])
    }
    /// The receipt names every step saved, at any depth, so nothing is cleared with a step unsaved.
    @Test func H20_theReceiptNamesEverySavedStep() throws {
        let i = try read(#"{"id":"made-up-1","name":"One",\#(press),"steps":[{"id":"made-up-1a","name":"A"},{"id":"made-up-1b","name":"B","steps":[{"id":"made-up-1b1","name":"Deep"}]}]}"#)
        #expect(i.allStepIds == ["made-up-1a", "made-up-1b", "made-up-1b1"])
        let t = PriorityKit.Taken(i, at: Date())
        #expect(t.steps == ["made-up-1a", "made-up-1b", "made-up-1b1"] && t.movedAt != nil)
        let top = FileManager.default.temporaryDirectory.appendingPathComponent("steps-out-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: top) }
        let r = top.appendingPathComponent("Macs/Mac A/S")   // H6: a receipt is written only in the app's own folder
        try FileManager.default.createDirectory(at: r, withIntermediateDirectories: true)
        try PriorityKit.writeTaken(app: "S", taken: [t], sentCount: 1, keeps: [.steps], saved: true, to: r)
        let file = try #require(try FileManager.default.contentsOfDirectory(at: r, includingPropertiesForKeys: nil).first { $0.pathExtension == "json" })
        let j = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let e = try #require((j["taken"] as? [[String: Any]])?.first)
        #expect(e["steps"] as? [String] == ["made-up-1a", "made-up-1b", "made-up-1b1"])
    }
}
