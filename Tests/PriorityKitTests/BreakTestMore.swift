import Foundation
@testable import ForemostTwoWay
import Testing
@testable import PriorityKit

/// What the Dec 30 2026 break test left open: rank and request files (5), and saying why (H27). Made-up tasks, temporary folders.
@Suite(.serialized) struct BreakTestMore {
    func t(_ hours: Double) -> String { ISO8601DateFormatter().string(from: Date().addingTimeInterval(hours * 3_600)) }
    func list(_ items: String, count: Int = 1, format: String = "omnifocus-handoff-v1") -> String { #"{"format": "\#(format)", "app": "S", "written": "\#(t(0))", "count": \#(count), "items": [\#(items)]}"# }
    func age(_ s: Shared, _ name: String) throws { try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-86_400)], ofItemAtPath: s.root.appendingPathComponent("D2/Task Manager/\(name)").path) }
    let whole = #"{"id": "a", "name": "A"}"#

    @Test func problem5_aHalfWrittenNewerRankFileIsNotReplacedByAnOlderOne() throws {
        let s = try Shared(), name = "Ranked for S.json"
        try s.put(PriorityKit.rankedFile(app: "S", items: [.init(id: "a", rank: 1, inTodayTop: true)], now: Date().addingTimeInterval(-18_000)), name, device: "D1")
        let newer = try PriorityKit.rankedFile(app: "S", items: [.init(id: "a", rank: 9, inTodayTop: false)]); try s.put(newer.prefix(newer.count / 2), name, device: "D2")
        #expect(PriorityKit.readRanked(app: "S", macs: s.root, isLocal: { _ in true }) == nil)
        try age(s, name); #expect(PriorityKit.readRanked(app: "S", macs: s.root, isLocal: { _ in true })?.items.first?.rank == 1, "one broken before the good one was written holds nothing up")
        try s.put(newer, name, device: "D2"); #expect(PriorityKit.readRanked(app: "S", macs: s.root, isLocal: { _ in true })?.items.first?.rank == 9)
    }
    @Test func problem5_aHalfWrittenNewerRequestFileIsNotReplacedByAnOlderOne() throws {
        let s = try Shared(), name = "Actions for S.json"
        func asks(_ op: String, _ at: Date) throws -> Data { try PriorityKit.changesFile(app: "S", changes: [.init(op: op, kind: .complete, id: "a")], accepts: [.complete], now: at) }
        try s.put(asks("old", Date().addingTimeInterval(-18_000)), name, device: "D1")
        let newer = try asks("new", Date()); try s.put(newer.prefix(newer.count / 2), name, device: "D2")
        #expect(PriorityKit.readChanges(app: "S", macs: s.root, isLocal: { _ in true }) == nil)
        try age(s, name); #expect(PriorityKit.readChanges(app: "S", macs: s.root, isLocal: { _ in true })?.changes.first?.op == "old")
        try s.put(newer, name, device: "D2"); #expect(PriorityKit.readChanges(app: "S", macs: s.root, isLocal: { _ in true })?.changes.first?.op == "new")
    }
    /// On a disk with no old file, a failed write leaves no piece of one behind.
    @Test func problem6_aFailedFirstWriteLeavesNoHalfFile() throws {
        let s = try Shared(), big = String(repeating: "x", count: 17_000_000)
        try ProblemTests().filled { #expect(throws: (any Error).self) { try PriorityKit.writeFeed(app: "S", items: [.init(id: "a", title: "Made up", priority: 1, note: big)], to: s.app, seconds: 60) } }
        #expect(!FileManager.default.fileExists(atPath: s.app.appendingPathComponent("S priorities.json").path))
    }
    // Plant: HANDOFFSILENT.
    @Test func H27_theAppCanSayWhyAHandOffListCantBeRead() throws {
        typealias State = PriorityKit.HandOffState
        func look(_ text: String?, local: Bool = true) throws -> State { let s = try Shared(); if let text { try s.put(text, "For S.json") }
            let st = PriorityKit.handOffState(app: "S", macs: s.root, isLocal: { _ in local }); #expect((s.handOff() != nil) == (st.why == nil && st.state != .missing) || !local); return st }
        #expect(try look(nil) == State(state: .missing)); #expect(try look(list(whole)) == State(state: .ok(count: 1)))
        #expect(try look(list(whole), local: false) == State(state: .downloading, why: .downloading, device: "D1"))
        #expect(try look(String(list(whole).dropLast(9))) == State(state: .invalid, why: .cutShort, device: "D1"))
        #expect(try look("").why == .cutShort); #expect(try look(list(whole, format: "omnifocus-handoff-v2")).why == .newerFormat)
        let short = try look(list(whole, count: 3)); #expect(short.why == .doesNotAddUp(says: 3, holds: 1) && short.plain == "The list from D1 says 3 tasks and holds 1. Nothing changes until it is written again.")
        #expect(try look(list(whole + #", {"id": "a", "name": "B"}"#, count: 2)).why == .sameId)
    }
    /// Two broken files: the newest is the one that is named. A broken one that no longer holds anything up is not.
    @Test func H27_itNamesTheFileThatHoldsTheAnswerBack() throws {
        let s = try Shared(); try s.put(list(whole, count: 3), "For S.json", device: "D1"); try s.put("{", "For S.json", device: "D2"); try age(s, "For S.json")
        #expect(PriorityKit.handOffState(app: "S", macs: s.root, isLocal: { _ in true }).device == "D1")
        let old = try Shared(); try old.put(list(whole), "For S.json", device: "D1"); try old.put("{", "For S.json", device: "D2")
        #expect(PriorityKit.handOffState(app: "S", macs: old.root, isLocal: { _ in true }).device == "D2")
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-61 * 86_400)], ofItemAtPath: old.root.appendingPathComponent("D2/Task Manager/For S.json").path)
        #expect(PriorityKit.handOffState(app: "S", macs: old.root, isLocal: { _ in true }).state == .ok(count: 1))
    }
    // Plant: RAWNAMES.
    @Test func H28_thePersonSeesNamesNotWords() throws {
        let i = try PriorityKit.decoder().decode(PriorityKit.HandOffItem.self, from: Data(#"{"id": "a", "name": "A", "note": 7, "due": "soon", "folders": 1, "priority": 9, "repeats": 5, "notGiven": {"own.due": "failed"}}"#.utf8))
        #expect(i.unreadNames == ["Project", "Due", "Repeat", "Note", "Priority"])
        #expect(i.unreadLine == "Did not come through: Project, Due, Repeat, Note, Priority. The whole task is still in OmniFocus.")
        #expect(PriorityKit.HandOffItem(id: "a", name: "A").unreadLine == nil)
        // Every word the reader knows has a name a person knows.
        for k in PriorityKit.HandOffItem.CodingKeys.allCases where !["id", "notGiven"].contains(k.rawValue) { var j = PriorityKit.HandOffItem(id: "a", name: "A"); j.unread = [k.rawValue]; #expect(j.unreadNames.count == 1 && j.unreadNames != [k.rawValue], "\(k.rawValue)") }
    }
    @Test func H29_theSameTaskTwiceStillReadsAndTwoTasksWithOneIdDoNot() throws {
        for (second, count) in [(whole, 1 as Int?), (#"{"id": "a", "name": "B"}"#, nil)] { let s = try Shared(); try s.put(list(whole + ", " + second, count: 2), "For S.json"); #expect(s.handOff()?.items.count == count) }
    }
    @Test func problem2_aDayAloneInHisOwnDatesReadsTheSameWay() throws {
        let i = try PriorityKit.decoder().decode(PriorityKit.HandOffItem.self, from: Data(#"{"id": "a", "name": "A", "due": "2026-12-28", "own": {"due": "2026-12-28"}}"#.utf8))
        #expect(i.due != nil && i.own?.due == i.due && i.unread.isEmpty)
        let bad = try PriorityKit.decoder().decode(PriorityKit.HandOffItem.self, from: Data(#"{"id": "a", "name": "A", "due": "2026-02-30"}"#.utf8)); #expect(bad.due == nil && bad.unread == ["due"])
    }

    /// the task manager build 436 asks for both words; with one for the two, no app could say it keeps the folders.
    @Test func H21_projectAndFoldersAreTwoWordsAndSurviveASaveAndReopen() throws {
        #expect(PriorityKit.HandOffField(rawValue: "project") != nil && PriorityKit.HandOffField(rawValue: "folders") != nil)
        for folders in [[], ["Home"], ["Home", "A: b / c", "D > e"]] as [[String]] {
            let sent = PriorityKit.HandOffItem(id: "a", name: "A", project: "Made-up project", folders: folders)
            let back = try PriorityKit.decoder().decode(PriorityKit.HandOffRecord.self, from: JSONEncoder().encode(PriorityKit.HandOffRecord(sent)))
            #expect(back.item.project == sent.project && back.item.folders == folders)
        }
        let s = try Shared(); try PriorityKit.writeTaken(app: "S", taken: [], sentCount: 0, keeps: [.folders, .project], to: s.app)
        let top = try JSONSerialization.jsonObject(with: Data(contentsOf: s.app.appendingPathComponent("omnifocus-taken.json"))) as? [String: Any]
        #expect(top?["keeps"] as? [String] == ["folders", "project"])
    }
}
