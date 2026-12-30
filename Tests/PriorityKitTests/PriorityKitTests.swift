import Foundation
import PriorityKit
import ForemostLinks
import ForemostTwoWay
import Testing

/// "an API kit for any future apps ... so they can hook into the task manager appropriately".
@Suite struct PriorityKitTests {
    let now = Date(timeIntervalSince1970: 1_797_900_000)

    @Test func aListWithoutAPriorityOrWithAGoalAfterItsDeadlineIsNeverSent() {
        let bad = [PriorityKit.Item(id: "a", title: "One", priority: 0), PriorityKit.Item(id: "a", title: "", priority: 3),
                   PriorityKit.Item(id: "b", title: "Two", priority: 2, deadline: now, goal: now.addingTimeInterval(86_400))]
        let p = PriorityKit.problems(bad)
        #expect(p.contains("a: priority must be 1 to 5") && p.contains("a: the same id twice") && p.contains("a: no title") && p.contains("b: its goal is after its deadline"))
        #expect(throws: PriorityKit.KitError.self) { try PriorityKit.feed(app: "Sample", items: bad) }
        #expect(PriorityKit.problems([PriorityKit.Item(id: "c", title: "Fine", priority: 5)]).isEmpty)
    }

    /// a true deadline is "due"; a day he'd like it done by is a flag with a date, never "due".
    @Test func deadlinesGoOutAsDueAndGoalsAsFlags() throws {
        let items = [PriorityKit.Item(id: "paper", title: "Paper", priority: 1, deadline: now),
                     PriorityKit.Item(id: "exam", title: "Exam", priority: 2, goal: now, nextStep: "Watch lesson 3", link: URL(string: "sample://exam"))]
        let j = try JSONSerialization.jsonObject(with: PriorityKit.feed(app: "Sample", items: items, now: now)) as! [String: Any]
        #expect(j["format"] as? String == "priority-feed-v1" && j["open"] as? Int == 2)
        let rows = j["items"] as! [[String: Any]]
        #expect(rows[0]["due"] != nil && rows[0]["flagged"] as? Bool == false && rows[0]["priority"] as? Int == 1)
        #expect(rows[1]["due"] == nil && rows[1]["flagged"] as? Bool == true && rows[1]["flagDate"] != nil)
        #expect(rows[1]["note"] as? String == "Next: Watch lesson 3" && rows[1]["link"] as? String == "sample://exam")
    }

    /// Spec rules D1 D4 D5.
    @Test func theNewestDoneFileIsReadAndEachCheckOffActedOnOnce() throws {
        let macs = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: macs) }
        func put(_ mac: String, _ written: String, _ items: String) throws {
            let f = macs.appendingPathComponent(mac).appendingPathComponent("Task Manager")
            try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
            try Data(#"{"format":"priority-done-v1","app":"Sample","written":"\#(written)","items":[\#(items)]}"#.utf8).write(to: f.appendingPathComponent("Done for Sample.json"))
        }
        try put("Old", "2026-12-20T10:00:00Z", #"{"id":"x","at":"2026-12-20T09:00:00Z","undone":false}"#)
        try put("New", "2026-12-21T10:00:00Z", #"{"id":"a","at":"2026-12-21T09:00:00Z","undone":false},{"id":"b","at":"2026-12-21T09:30:00Z","undone":true}"#)
        let done = try #require(PriorityKit.readDone(app: "Sample", macs: macs))
        #expect(done.items.map(\.id) == ["a", "b"])
        let first = PriorityKit.actions(done.items, alreadyHandled: [])
        #expect(first.finish == ["a"] && first.reopen == ["b"])
        let again = PriorityKit.actions(done.items, alreadyHandled: Set(done.items.map(PriorityKit.key)))
        #expect(again.finish.isEmpty && again.reopen.isEmpty)
    }

    /// a folder picked in iCloud Drive. The done file sits straight in it, and the folder is remembered.
    /// Spec rules G1.
    @Test func aPickedFolderHoldsTheDoneFileAndIsRemembered() throws {
        let picked = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: picked) }
        try FileManager.default.createDirectory(at: picked, withIntermediateDirectories: true)
        try Data(#"{"format":"priority-done-v1","app":"Sample","written":"2026-12-21T10:00:00Z","items":[{"id":"a","at":"2026-12-21T09:00:00Z","undone":false}]}"#.utf8)
            .write(to: picked.appendingPathComponent("Done for Sample.json"))
        #expect(PriorityKit.readDone(app: "Sample", macs: picked)?.items.map(\.id) == ["a"])
        let d = UserDefaults(suiteName: "kit-" + UUID().uuidString)!
        #expect(PriorityKit.SharedFolder.save(picked, d))
        #expect(PriorityKit.SharedFolder.url(d)?.standardizedFileURL.path == picked.standardizedFileURL.path)
        PriorityKit.SharedFolder.clear(d); #expect(PriorityKit.SharedFolder.url(d) == nil)
    }
}

/// five gaps before it could use the kit's own calls.
@Suite struct PriorityKitGapTests {
    let now = Date(timeIntervalSince1970: 1_797_900_000)
    func temp() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }

    /// Spec rules G5.
    @Test func G5_aMissingFolderIsNotMadeAndTheFileIsWrittenInPlace() throws {
        let gone = temp()
        #expect(throws: PriorityKit.KitError.noFolder(gone.path)) { try PriorityKit.writeFeed(app: "S", items: [], to: gone) }
        #expect(!FileManager.default.fileExists(atPath: gone.path))
        let f = temp(); try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: f) }
        let file = f.appendingPathComponent("S priorities.json")
        try Data("old".utf8).write(to: file)
        let before = try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int
        try PriorityKit.writeFeed(app: "S", items: [.init(id: "a", title: "A", priority: 3)], to: f)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int == before, "same file, not a rename")
    }

    @Test func theFeedKeepsDoneSeenRankRestrictedAndAFalseFlag() throws {
        let j = try JSONSerialization.jsonObject(with: PriorityKit.feed(app: "S", items: [.init(id: "a", title: "A", priority: 2, rank: 4, restricted: true)],
                                                                        doneSeen: .init(written: now, count: 7), now: now)) as! [String: Any]
        let row = (j["items"] as! [[String: Any]])[0]
        #expect(row["flagged"] as? Bool == false && row["rank"] as? Int == 4 && row["restricted"] as? Bool == true)
        #expect((j["doneSeen"] as? [String: Any])?["count"] as? Int == 7)
    }

    /// Spec rules G4 D7.
    @Test func G4_D7_aFileNotOnThisDeviceIsNotOpenedAndANewerOneIsWaitedFor() throws {
        let macs = temp(); defer { try? FileManager.default.removeItem(at: macs) }
        func put(_ mac: String, _ written: String) throws -> URL {
            let f = macs.appendingPathComponent(mac).appendingPathComponent("Task Manager")
            try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
            let u = f.appendingPathComponent("Done for S.json")
            try Data(#"{"format":"priority-done-v1","app":"S","written":"\#(written)","items":[{"id":"\#(mac)","at":"\#(written)","undone":false}]}"#.utf8).write(to: u)
            return u
        }
        _ = try put("Here", "2026-12-21T10:00:00Z")
        let away = try put("Away", "2026-12-21T09:00:00Z")
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)], ofItemAtPath: away.path)
        #expect(PriorityKit.readDone(app: "S", macs: macs, isLocal: { $0 != away })?.items.map(\.id) == ["Here"])
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_900_000_000)], ofItemAtPath: away.path)
        #expect(PriorityKit.readDone(app: "S", macs: macs, isLocal: { $0 != away }) == nil, "a newer file is still coming")
    }

    /// Spec rules D3 D4.
    @Test func D3_D4_anUndoAtTheSameMomentWinsAndMillisecondsAreKept() {
        let a = PriorityKit.Done(id: "x", at: now, undone: false), b = PriorityKit.Done(id: "x", at: now, undone: true)
        let r = PriorityKit.actions([a, b], alreadyHandled: [])
        #expect(r.finish.isEmpty && r.reopen == ["x"])
        let c = PriorityKit.Done(id: "y", at: now.addingTimeInterval(0.2), undone: false), d = PriorityKit.Done(id: "y", at: now.addingTimeInterval(0.7), undone: false)
        #expect(PriorityKit.key(c) != PriorityKit.key(d))
        #expect(PriorityKit.actions([d], alreadyHandled: [PriorityKit.key(c)]).finish == ["y"])
    }
}

/// three gaps before it could use the kit's own calls.
@Suite struct PriorityKitGapTestsA {
    let now = Date(timeIntervalSince1970: 1_797_900_000)

    /// Spec rules G4.
    @Test func aHungDiskNeverHoldsTheAppLongerThanItsLimit() throws {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: f) }
        let start = Date()
        #expect(throws: PriorityKit.KitError.timedOut(f.path)) {
            try PriorityKit.writeFeed(app: "S", items: [], to: f, seconds: 0.2, before: { _ in Thread.sleep(forTimeInterval: 2) })
        }
        #expect(PriorityKit.readDone(app: "S", macs: f, isLocal: { _ in Thread.sleep(forTimeInterval: 2); return true }, seconds: 0.2) == nil)
        #expect(Date().timeIntervalSince(start) < 1.5)
    }

    /// Spec rules D5.
    @Test func D5_onlyWhatThisAppFinishedIsReopened() {
        let undo = [PriorityKit.Done(id: "mine", at: now, undone: true), PriorityKit.Done(id: "never", at: now, undone: true)]
        #expect(PriorityKit.actions(undo, alreadyHandled: [], finishedHere: ["mine"]).reopen == ["mine"])
        #expect(PriorityKit.actions(undo, alreadyHandled: []).reopen == ["mine", "never"])
    }

    @Test func theAppsOwnFieldsRideAlongAndAGuardCanStopTheWrite() throws {
        let data = try PriorityKit.feed(app: "S", items: [], extras: ["sentCount": .number(3), "from": .text("Device1"), "open": .number(99)], now: now)
        let j = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        #expect(j["sentCount"] as? Int == 3 && j["from"] as? String == "Device1" && j["open"] as? Int == 0)
        let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: f) }
        struct NotMine: Error {}
        #expect(throws: NotMine.self) { try PriorityKit.writeFeed(app: "S", items: [], to: f, before: { _ in throw NotMine() }) }
        #expect(!FileManager.default.fileExists(atPath: f.appendingPathComponent("S priorities.json").path))
    }
}

/// writeFeed from many tasks at once must not wait out its limit for no disk reason.
@Test func twentyWritesAtOnceAllFinishInTime() async throws {
    let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: f) }
    let start = Date()
    let ok = await withTaskGroup(of: Bool.self) { g in
        for n in 0..<20 { g.addTask { (try? PriorityKit.writeFeed(app: "S\(n)", items: [], to: f, seconds: 3, before: { _ in Thread.sleep(forTimeInterval: 0.3) })) != nil } }
        var all = true; for await r in g { all = all && r }; return all
    }
    #expect(ok && Date().timeIntervalSince(start) < 2.5)
}

/// its red notice needs which feed the Done file answered and the file's own count.
@Test func theWholeDoneFileIsRead() throws {
    let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: f) }
    try Data(#"{"format":"priority-done-v1","app":"S","written":"2026-12-21T10:00:00Z","feedWritten":"2026-12-21T09:00:00Z","feedCount":12,"count":1,"items":[{"id":"a","at":"2026-12-21T09:30:00Z","undone":false}]}"#.utf8)
        .write(to: f.appendingPathComponent("Done for S.json"))
    let read = PriorityKit.readDoneList(app: "S", macs: f, isLocal: { _ in true })
    let list = try #require(read)
    #expect(list.feedCount == 12 && list.count == 1 && list.feedWritten == ISO8601DateFormatter().date(from: "2026-12-21T09:00:00Z") && list.items.map(\.id) == ["a"])
}

/// "open" is every open item in the app, even when only some rows are sent; and finish, put back,
/// finish again ends finished.
@Test func openCountsEveryOpenItemAndTheLastCheckOffDecides() throws {
    let j = try JSONSerialization.jsonObject(with: PriorityKit.feed(app: "S", items: [.init(id: "a", title: "A", priority: 3)], open: 40)) as! [String: Any]
    #expect(j["open"] as? Int == 40)
    let t = Date(timeIntervalSince1970: 1_797_900_000)
    let r = PriorityKit.actions([.init(id: "x", at: t, undone: false), .init(id: "x", at: t + 60, undone: true), .init(id: "x", at: t + 120, undone: false)], alreadyHandled: [])
    #expect(r.finish == ["x"] && r.reopen.isEmpty)
}

/// three kit faults.
@Suite struct PriorityKitGapTestsB {
    func temp() throws -> URL {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); return f
    }
    /// Spec rules D2.
    @Test func aMissingUndoneIsFalseAndABadEntryIsSkippedAlone() throws {
        let f = try temp(); defer { try? FileManager.default.removeItem(at: f) }
        try Data(#"{"format":"priority-done-v1","app":"S","written":"2026-12-21T10:00:00Z","items":[{"id":"a","at":"2026-12-21T09:00:00Z"},{"id":"bad"},{"id":"c","at":"2026-12-21T09:10:00Z","undone":true}]}"#.utf8)
            .write(to: f.appendingPathComponent("Done for S.json"))
        let read = PriorityKit.readDoneList(app: "S", macs: f, isLocal: { _ in true })
        #expect(read?.items.map(\.id) == ["a", "c"] && read?.items.first?.undone == false && read?.file.lastPathComponent == "Done for S.json")
    }
    /// Spec rules G5.
    @Test func aLateWriteNeverLandsAfterANewerOne() throws {
        let f = try temp(); defer { try? FileManager.default.removeItem(at: f) }
        #expect(throws: PriorityKit.KitError.timedOut(f.path)) {
            try PriorityKit.writeFeed(app: "S", items: [.init(id: "old", title: "Old", priority: 3)], to: f, seconds: 0.1,
                                      before: { _ in Thread.sleep(forTimeInterval: 0.6) })
        }
        try PriorityKit.writeFeed(app: "S", items: [.init(id: "new", title: "New", priority: 3)], to: f, seconds: 3)
        Thread.sleep(forTimeInterval: 1.0)   // long after the late write would have landed
        let text = try String(contentsOf: f.appendingPathComponent("S priorities.json"), encoding: .utf8)
        #expect(text.contains("\"new\"") && !text.contains("\"old\""))
    }
}

/// The SDK's instant actions make exactly the links the task manager reads (Exports/ForemostLinks.swift).
@Test func actionLinksMatchWhatICGForemostReads() {
    #expect(PriorityKit.Action.open(id: "abc").url.absoluteString == "icgforemost://open?id=abc")
    #expect(PriorityKit.Action.finish(id: "abc", app: "Sample App").url.absoluteString == "icgforemost://finish?id=abc&app=Sample%20App")
    #expect(PriorityKit.Action.add(title: "Call the bank & pay", app: "Sample").url.absoluteString == "icgforemost://add?title=Call%20the%20bank%20%26%20pay&app=Sample")
}
