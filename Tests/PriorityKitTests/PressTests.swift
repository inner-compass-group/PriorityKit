import Foundation
import Testing
import PriorityKit
@testable import ForemostTwoWay

/// What Device2's random orders found, Dec 29 2026: three ways a moved task, or its note, could be lost or doubled. Scratch folders, made-up tasks.
@Suite(.serialized) struct PressTests {
    typealias Desk = BreakTests.Desk
    func whole(_ d: Desk, _ s: Double) -> String { #"{"id":"a","name":"A","note":"n","movedAt":"\#(d.t(s))"}"# }
    func mark(_ d: Desk, _ s: Double, _ more: String = "") -> String { #","removed":[{"id":"a","at":"\#(d.t(s))","why":"x"\#(more)}]"# }
    let b = #"{"id":"b","name":"B"}"#, inB = #","nowIn":"App B""#

    /// Wrong App on one device long ago, moved since on another; then any change makes the first one's list the newest. Plant: OFP_PLANT_OLDMARK=1.
    @Test func H4_anOldMarkInTheNewestListNeverTakesATaskMovedSince() throws {
        let d = Desk(); try d.put("Two", d.list(-300, whole(d, -300))); try d.put("One", d.list(-10, b, mark(d, -9000))); let r = d.read()
        #expect(r?.removed == [], "it was moved after the mark"); #expect(r?.items.map(\.id) == ["b", "a"]); #expect(r?.items.last?.note == "n", "whole, as it was sent")
        #expect(r?.count == 1, "the list's own count, to echo (H3)")
    }
    /// Both pressed before the devices heard of each other: the one that sent it may be clearing it this minute, so the mark waits until it takes that back.
    @Test func aNewerMarkWaitsForTheDeviceThatSentIt() throws {
        let d = Desk(); try d.put("Two", d.list(-300, whole(d, -300))); try d.put("One", d.list(-10, b, mark(d, -20)))
        #expect(d.read()?.removed == []); #expect(d.read()?.items.map(\.id) == ["b", "a"])
        try d.put("Two", d.list(-5, b)); #expect(d.read()?.removed == ["a"], "taken back there"); #expect(d.read()?.items.map(\.id) == ["b"])
        try d.put("Two", d.list(-5, b, #","moved":[{"id":"a","at":"\#(d.t(-5))"}]"#)); #expect(d.read()?.removed == [], "it was cleared there: yours is the only copy")
        let e = Desk(); try e.put("Two", e.list(-40 * 86_400, whole(e, -40 * 86_400))); try e.put("One", e.list(-10, b, mark(e, -20))); #expect(e.read()?.removed == ["a"], "a device gone for a month holds nothing back")
    }
    /// The newest list may not know of the press: it has the title only, or files the task for another app. The whole one is read. Plant: OFP_PLANT_OLDMARK=1.
    @Test func theWholeTaskIsReadWhateverTheNewestListKnows() throws {
        let d = Desk(); try d.put("Two", d.list(-300, whole(d, -300))); try d.put("One", d.list(-10, #"{"id":"a","name":"A"}"#)); let r = d.read()
        #expect(r?.items.map(\.id) == ["a"]); #expect(r?.items.first?.note == "n"); #expect(r?.items.first?.movedAt != nil)
        try d.put("One", d.list(-10, b)); #expect(d.read()?.items.map(\.id) == ["b", "a"])
        try d.put("Two", d.list(-5, b)); #expect(d.read()?.items.map(\.id) == ["b"], "finished in OmniFocus, or taken back")
    }
    /// The last safeguard is in your own copy: the press saved with it. Plant: OFP_PLANT_DROPSANY=1.
    @Test func H4_aMarkIsComparedWithThePressSavedWithTheCopy() throws {
        // The folder was put back to an earlier day, so no list knows of the move any more; only the old mark is left.
        let d = Desk(); try d.put("One", d.list(-10, b, mark(d, -9000))); let r = try #require(d.read())
        #expect(r.removed == ["a"]); #expect(!r.drops("a", movedAt: d.now.addingTimeInterval(-300))); #expect(r.drops("a", movedAt: d.now.addingTimeInterval(-9900)))
        #expect(r.drops("a", movedAt: nil)); #expect(!r.drops("b", movedAt: nil))
        let e = Desk(); try e.put("One", e.list(-10, b, mark(e, -10, inB))); let n = try #require(e.read()); #expect(!n.drops("a", movedAt: e.now.addingTimeInterval(-300))); #expect(n.drops("a", movedAt: nil))
    }

    /// Plant: OFP_PLANT_NOPRESS=1.
    @Test func H13_theReceiptSaysWhichPressItAnswers() throws {
        let d = Desk(), f = d.macs.appendingPathComponent("M/App"); try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        try d.put("M", d.list(-10, whole(d, -300) + "," + b, count: 2)); let items = try #require(d.read()?.items)
        try PriorityKit.writeTaken(app: "App", taken: items.map { .init($0, at: d.now) } + [.init(id: "c", at: d.now)], sentCount: 2, keeps: [.note], saved: true, to: f)
        let data = try Data(contentsOf: f.appendingPathComponent("omnifocus-taken.json")), j = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let said = ((j?["taken"] as? [[String: Any]]) ?? []).map { $0["movedAt"] as? String }
        #expect(said == [d.t(-300), nil, nil], "the same words as in the list; a task he never pressed Move for answers nothing")
        #expect(PriorityKit.conformance(file: data) == [])
        #expect(PriorityKit.conformance(file: Data(#"{"format":"omnifocus-taken-v2","app":"App","taken":[{"id":"a","movedAt":"soon"}]}"#.utf8)) == ["H13/G2: a movedAt is not an ISO 8601 date"])
    }

    /// Filed for another app that has it now: the first one lets go, and hears where it went.
    @Test func H14_aTaskAnotherAppHasNowIsNamed() throws {
        let d = Desk(); try d.put("One", d.list(-10, b, mark(d, -10, inB))); let r = d.read()
        #expect(r?.removed == ["a"]); #expect(r?.nowIn == ["a": "App B"])
        #expect(PriorityKit.conformance(file: Data(d.list(-10, b, mark(d, -10, inB)).utf8)) == [])
        #expect(PriorityKit.conformance(file: Data(d.list(-10, b, mark(d, -10, #","nowIn":3"#)).utf8)) == ["H14: a nowIn must be an app's name"])
        let e = Desk(); try e.put("One", e.list(-10, b, mark(e, -10))); #expect(e.read()?.nowIn == [:], "a plain Wrong App says nothing of another app")
    }
    /// It is worked out, not pressed, so his Move to this app always wins, whichever came first. Plant: OFP_PLANT_REFILEWINS=1.
    @Test func filedElsewhereNeverTakesATaskHeMovedHere() throws {
        let d = Desk(); try d.put("Two", d.list(-300, whole(d, -300))); try d.put("One", d.list(-10, b, mark(d, -10, inB))); #expect(d.read()?.removed == [])
        let e = Desk(); try e.put("One", e.list(-10, b, mark(e, -10, inB) + #","moved":[{"id":"a","at":"\#(e.t(-900))"}]"#)); #expect(e.read()?.removed == [], "yours is the only copy")
    }
    /// Filed back: a later list offers it again, though another device hasn't looked since. Plant: OFP_PLANT_REFILESTAYS=1.
    @Test func filedBackIsOfferedAgain() throws {
        let d = Desk(), a = #"{"id":"a","name":"A"}"#; try d.put("Two", d.list(-300, b, mark(d, -300, inB))); try d.put("One", d.list(-10, a)); let r = d.read()
        #expect(r?.items.map(\.id) == ["a"]); #expect(r?.removed == [])
        let e = Desk(); try e.put("Two", e.list(-300, b, mark(e, -300))); try e.put("One", e.list(-10, a)); #expect(e.read()?.removed == ["a"], "his own Wrong App still wins over another device's offer")
    }
}
