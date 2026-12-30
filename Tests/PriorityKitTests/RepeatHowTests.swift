import Foundation
import PriorityKit
import ForemostTwoWay
import Testing

/// H19, kit 1.16. the user, Dec 29 2026: "handle repeating dates and the way OmniFocus handles repeats into each of the apps appropriately."
/// OmniFocus 4.7 keeps three things beside the rule: what the next one is counted from, which date the rule moves, and whether missed
/// turns are skipped. Made-up tasks only.
@Suite struct RepeatHowTests {
    func read(_ item: String) throws -> PriorityKit.HandOffItem {
        let r = FileManager.default.temporaryDirectory.appendingPathComponent("repeat-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: r) }
        let f = r.appendingPathComponent("Mac A/Task Manager/For S.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        let written = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-60))
        try Data(#"{"format":"omnifocus-handoff-v1","app":"S","written":"\#(written)","items":[\#(item)]}"#.utf8).write(to: f)
        let got = PriorityKit.readHandOff(app: "S", macs: r, isLocal: { _ in true })   // not inside #require: its closure must be Sendable
        let list = try #require(got, "the list was refused")
        return try #require(list.items.first)
    }
    @Test func H19_whatTheNextOneIsCountedFromArrives() throws {
        #expect(try read(#"{"id":"made-up-1","name":"One","repeats":"FREQ=WEEKLY","repeatFrom":"done"}"#).repeatFrom == .done)
        #expect(try read(#"{"id":"made-up-1","name":"One","repeats":"FREQ=WEEKLY","repeatFrom":"dates"}"#).repeatFrom == .dates)
    }
    @Test func H19_theDateTheRuleMovesArrives() throws {
        for a in PriorityKit.HandOffItem.RepeatAnchor.allCases {
            #expect(try read(#"{"id":"made-up-1","name":"One","repeats":"FREQ=DAILY","repeatAnchor":"\#(a.rawValue)"}"#).repeatAnchor == a)
        }
    }
    @Test func H19_whetherMissedTurnsAreSkippedArrives() throws {
        #expect(try read(#"{"id":"made-up-1","name":"One","repeats":"FREQ=DAILY","repeatCatchUp":true}"#).repeatCatchUp == true)
        #expect(try read(#"{"id":"made-up-1","name":"One","repeats":"FREQ=DAILY","repeatCatchUp":false}"#).repeatCatchUp == false)
    }
    /// Without the rule the three words say nothing, and a task that does not repeat is never given a way to repeat.
    @Test func H19_withoutTheRuleTheThreeWordsAreLeftOut() throws {
        let i = try read(#"{"id":"made-up-1","name":"One","repeatFrom":"done","repeatAnchor":"due","repeatCatchUp":true}"#)
        #expect(i.repeats == nil && i.repeatFrom == nil && i.repeatAnchor == nil && i.repeatCatchUp == nil && i.unread == ["repeats"], "the rule was lost on the way, so the task is not whole")
        let plain = try read(#"{"id":"made-up-2","name":"Two","repeats":"FREQ=DAILY"}"#)
        #expect(plain.repeatFrom == nil && plain.repeatAnchor == nil && plain.repeatCatchUp == nil && plain.repeats == "FREQ=DAILY" && plain.unread.isEmpty, "an older sender says none of them")
    }
    /// A way of repeating this kit does not know is named, never guessed (H16).
    @Test func H19_aWayOfRepeatingThisKitDoesNotKnowIsNamed() throws {
        let i = try read(#"{"id":"made-up-1","name":"One","repeats":"FREQ=DAILY","repeatFrom":"sometimes","repeatAnchor":"finished","repeatCatchUp":"maybe","movedAt":"2027-01-08T16:59:00Z"}"#)
        #expect(i.repeatFrom == nil && i.repeatAnchor == nil && i.repeatCatchUp == nil)
        #expect(i.unread == ["repeatAnchor", "repeatCatchUp", "repeatFrom"] && !i.whole)
        #expect(Set(PriorityKit.HandOffField.allCases.map(\.rawValue)).contains("repeatHow"), "an app can say it keeps how a repeat runs")
    }
}
