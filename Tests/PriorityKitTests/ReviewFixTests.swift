import Foundation
@testable import PriorityKit
import ForemostLinks
import ForemostTwoWay
import Testing

/// Findings from an outside review of SDK 1.3.0, each checked against the code and fixed. Spec rules G1 G2 G3 D2 D6.
@Suite struct ReviewFixTests {
    func json(_ s: String) -> Data { Data(s.utf8) }
    let feedTop = #"{"format": "priority-feed-v1", "app": "A", "written": "2026-12-21T12:00:00Z", "items": [ITEM]}"#
    func feed(_ item: String) -> Data { json(feedTop.replacingOccurrences(of: "ITEM", with: item)) }

    /// G2: Feb 30, junk after the date, and a date with no time zone are refused; fractions and offsets pass.
    @Test func G2_datesAreStrict() {
        for bad in ["2026-02-30T12:00:00Z", "2026-12-21T12:00:00Zjunk", "2026-12-21T12:00:00"] {
            #expect(!PriorityKit.conformance(feed: json(#"{"format": "priority-feed-v1", "app": "A", "written": "\#(bad)", "items": []}"#)).isEmpty, "\(bad)")
        }
        for good in ["2026-12-21T12:00:00Z", "2026-12-21T12:00:00.123Z", "2026-12-21T05:00:00-07:00"] {
            #expect(PriorityKit.conformance(feed: json(#"{"format": "priority-feed-v1", "app": "A", "written": "\#(good)", "items": []}"#)).isEmpty, "\(good)")
        }
    }
    /// F3: a number that only looks whole is not a priority.
    @Test func F3_priorityMustBeExactlyWhole() {
        #expect(!PriorityKit.conformance(feed: feed(#"{"id": "1", "title": "T", "priority": 1.00000000000000001}"#)).isEmpty)
        #expect(PriorityKit.conformance(feed: feed(#"{"id": "1", "title": "T", "priority": 1}"#)).isEmpty)
    }
    /// D2 D6 G3: undone must be a real true or false; a null count is the same as no count.
    @Test func D2_undoneMustBeTrueOrFalse_G3_nullCountIsMissing() {
        let base = #"{"format": "priority-done-v1", "app": "A", "written": "2026-12-21T12:00:00Z", "count": null, "items": [ENTRY]}"#
        #expect(!PriorityKit.conformance(done: json(base.replacingOccurrences(of: "ENTRY", with: #"{"id": "t", "at": "2026-12-21T12:00:00Z", "undone": 1}"#))).isEmpty)
        #expect(PriorityKit.conformance(done: json(base.replacingOccurrences(of: "ENTRY", with: #"{"id": "t", "at": "2026-12-21T12:00:00Z", "undone": true}"#))).isEmpty)
    }
    /// C2: a calendar link that is not text is refused.
    @Test func C2_aLinkMustBeText() {
        let f = #"{"format": "calendar-requests-v1", "app": "A", "items": [{"id": "1", "title": "T", "start": "2026-12-21T12:00:00Z", "end": "2026-12-21T13:00:00Z", "link": 42}]}"#
        #expect(!PriorityKit.conformance(calendar: json(f)).isEmpty)
    }
    /// G1: the SDK never writes a file its own check would refuse, never lets an extra take a kit key, and never writes outside the folder.
    @Test func G1_writersRefuseWhatTheCheckRefuses() throws {
        #expect(throws: PriorityKit.KitError.self) { _ = try PriorityKit.feed(app: "A", items: [.init(id: "1", title: "T", priority: 1, minutes: 0)]) }
        #expect(throws: PriorityKit.KitError.self) { _ = try PriorityKit.feed(app: "../Other", items: []) }
        let d = try PriorityKit.feed(app: "A", items: [], extras: ["doneSeen": .text("bad"), "sentCount": .number(2)])
        let top = try #require(try JSONSerialization.jsonObject(with: d) as? [String: Any])
        #expect(top["doneSeen"] == nil && top["sentCount"] as? Int == 2)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("A")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent()) }
        #expect(throws: PriorityKit.KitError.self) { try PriorityKit.writeTaken(app: "A", taken: [], refused: [.init(id: "x", at: .now, why: " ")], sentCount: 1, to: dir) }
        #expect(throws: PriorityKit.KitError.self) { try PriorityKit.writeTaken(app: "A", taken: [], sentCount: -1, to: dir) }
    }
    /// D1: a newer done file whose list is broken never wins over an older good one.
    @Test func D1_aBrokenNewerDoneFileDoesNotWin() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); defer { try? FileManager.default.removeItem(at: root) }
        for (mac, body) in [("A", #"{"format": "priority-done-v1", "app": "S", "written": "2026-12-21T10:00:00Z", "items": [{"id": "t", "at": "2026-12-21T10:00:00Z"}]}"#),
                            ("B", #"{"format": "priority-done-v1", "app": "S", "written": "2026-12-21T11:00:00Z", "items": "broken"}"#)] {
            let f = root.appendingPathComponent("\(mac)/Task Manager/Done for S.json")
            try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(body.utf8).write(to: f)
        }
        let read = PriorityKit.readDoneList(app: "S", macs: root, isLocal: { _ in true })
        #expect(read?.items.map(\.id) == ["t"])
    }
    /// P2: a listener that is let go stops hearing, and nothing touches it afterwards.
    @Test func P2_aReleasedListenerHearsNothing() async throws {
        final class Count: @unchecked Sendable { let l = NSLock(); var n = 0; func add() { l.withLock { n += 1 } } }
        let c = Count(), app = "Gone\(UUID().uuidString.prefix(6))"
        var l: PriorityKit.Listener? = PriorityKit.listen(.foremostChanged(app)) { c.add() }
        #expect(l != nil); l = nil
        PriorityKit.ping(.foremostChanged(app))
        try await Task.sleep(for: .milliseconds(400))
        #expect(c.l.withLock { c.n } == 0)
    }
}

/// a frozen drive leaves each timed-out read running forever, so stuck reads are capped; past the cap a
/// read answers nil at once instead of starting one more thread. Spec rule G7.
@Test func G7_stuckReadsAreCappedSoAFrozenDriveCannotPileUpThreads() {
    // Its own count, so other tests' reads running at the same time never fill it.
    let gate = DispatchSemaphore(value: 0), pool = PriorityKit.Running()
    for _ in 0..<PriorityKit.maxStuck { _ = PriorityKit.limited(0.001, pool: pool) { gate.wait(); return 1 } }
    #expect(pool.now == PriorityKit.maxStuck)
    let started = Date()
    #expect(PriorityKit.limited(5, pool: pool) { 2 } == nil)
    #expect(Date().timeIntervalSince(started) < 1)
    for _ in 0..<PriorityKit.maxStuck { gate.signal() }
    var waited = 0; while pool.now > 0 && waited < 200 { usleep(10_000); waited += 1 }
    #expect(PriorityKit.limited(5, pool: pool) { 3 } == 3)
}
