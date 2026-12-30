import Foundation
import Testing
@testable import PriorityKit

/// C5: a calendar-requests.json cut short mid-write must not lose every request.
/// The writer keeps the whole list it replaces beside it, in place. Made-up requests only.
@Suite struct LastGoodTests {
    @Test func C5_theListItReplacesIsKeptWhole() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lastgood-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        try PriorityKit.writeCalendarRequests(app: "S", items: [.init(id: "one", title: "First", start: t, end: t.addingTimeInterval(3600))], to: folder)
        let file = folder.appendingPathComponent("calendar-requests.json"), kept = PriorityKit.lastGood(file)
        #expect(!FileManager.default.fileExists(atPath: kept.path))
        let first = try Data(contentsOf: file)
        try PriorityKit.writeCalendarRequests(app: "S", items: [.init(id: "two", title: "Second", start: t, end: t.addingTimeInterval(1800))], to: folder)
        #expect(try Data(contentsOf: kept) == first)
        // A write cut short: the main file is broken; the kept copy is not replaced by it on the next write.
        try Data("{\"format\":\"calendar-req".utf8).write(to: file)
        let good = try Data(contentsOf: kept)
        try PriorityKit.writeCalendarRequests(app: "S", items: [.init(id: "three", title: "Third", start: t, end: t.addingTimeInterval(900))], to: folder)
        #expect(try Data(contentsOf: kept) == good)
        #expect(PriorityKit.conformance(calendar: try Data(contentsOf: kept)).isEmpty)
    }
}

/// C6: each list is numbered and counted,
/// and says which events were taken back on purpose, so the task manager tells a cancel from a list that lost its events.
@Suite struct CalendarSealTests {
    /// C6: the last seq is read inside the file's queue and time limit, so writers
    /// at the same moment each take the next number and none is lost.
    @Test func C6_writersAtOnceNeverShareASeq() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("calseq-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let a = PriorityKit.CalendarRequest(id: "a", title: "Made-up A", start: t, end: t.addingTimeInterval(3600))
        let start = Int(Date().timeIntervalSince1970)
        DispatchQueue.concurrentPerform(iterations: 40) { _ in try? PriorityKit.writeCalendarRequests(app: "S", items: [a], removed: [], to: folder) }
        let top = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("calendar-requests.json"))) as? [String: Any]
        #expect((top?["seq"] as? Int ?? 0) >= start + 39, "40 writers, 40 numbers (from SDK 1.13.1 counted up from the clock)")
        // A folder that is not there still fails before anything is written.
        #expect(throws: (any Error).self) { try PriorityKit.writeCalendarRequests(app: "S", items: [a], removed: [], to: folder.appendingPathComponent("nope")) }
    }
    @Test func C6_listsAreNumberedCountedAndSayWhatWasTakenBack() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("calseal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let t = Date(timeIntervalSince1970: 1_800_000_000), file = folder.appendingPathComponent("calendar-requests.json")
        let a = PriorityKit.CalendarRequest(id: "a", title: "Made-up A", start: t, end: t.addingTimeInterval(3600))
        let b = PriorityKit.CalendarRequest(id: "b", title: "Made-up B", start: t, end: t.addingTimeInterval(1800))
        func top() throws -> [String: Any] { (try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]) ?? [:] }
        try PriorityKit.writeCalendarRequests(app: "S", items: [a, b], removed: [], to: folder)
        let s1 = try top()["seq"] as? Int ?? 0
        #expect(try s1 >= 1 && top()["count"] as? Int == 2 && top()["removed"] == nil)
        try PriorityKit.writeCalendarRequests(app: "S", items: [a], removed: ["b", "b", "a"], to: folder)
        #expect(try (top()["seq"] as? Int ?? 0) > s1 && top()["count"] as? Int == 1 && top()["removed"] as? [String] == ["b"])
        #expect(PriorityKit.conformance(calendar: try Data(contentsOf: file)).isEmpty)
        // The old call still writes the plain list (no seq), as before.
        try PriorityKit.writeCalendarRequests(app: "S", items: [a], to: folder)
        #expect(try top()["seq"] == nil)
        // Wrong ones are caught.
        let base = #"{"format":"calendar-requests-v1","app":"S","items":[{"id":"a","title":"A","start":"2026-12-23T16:00:00Z","end":"2026-12-23T17:00:00Z"}]"#
        func problems(_ extra: String) -> [String] { PriorityKit.conformance(calendar: Data((base + extra + "}").utf8)) }
        #expect(problems(#","count":2"#).contains { $0.hasPrefix("C6: count") })
        #expect(problems(#","seq":0"#).contains { $0.hasPrefix("C6: seq") })
        #expect(problems(#","removed":["a"]"#).contains { $0.contains("both listed and removed") })
        #expect(problems(#","removed":"a""#).contains { $0.contains("must be a list") })
        #expect(problems(#","seq":3,"count":1,"removed":["z"]"#).isEmpty)
    }
}
