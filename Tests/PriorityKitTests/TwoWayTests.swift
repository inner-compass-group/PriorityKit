import Foundation
import PriorityKit
import ForemostLinks
import ForemostTwoWay
import Testing

/// SPEC.md part 6.
@Suite struct TwoWayTests {
    let now = Date(timeIntervalSince1970: 1_797_900_000)
    func folder() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
    }
    func put(_ text: String, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(text.utf8).write(to: url)
    }

    /// H1 H4: the newest hand-off list from any Mac is read, with its count and the ids to drop; another app's list is ignored.
    @Test func H1_H4_theNewestHandOffListIsReadWithItsRemovals() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        try put(#"{"format": "omnifocus-handoff-v1", "app": "S", "written": "2026-12-21T10:00:00Z", "count": 1, "items": [{"id": "old", "name": "Old"}]}"#,
                root.appendingPathComponent("Device2/Task Manager/For S.json"))
        try put(#"{"format": "omnifocus-handoff-v1", "app": "S", "written": "2026-12-21T11:00:00Z", "count": 2, "items": [{"id": "a", "name": "A", "why": "song"}, {"id": "b", "name": "B"}], "removed": [{"id": "x", "at": "2026-12-21T09:00:00Z"}]}"#,
                root.appendingPathComponent("Device1/Task Manager/For S.json"))
        try put(#"{"format": "omnifocus-handoff-v1", "app": "T", "written": "2026-12-21T12:00:00Z", "count": 1, "items": [{"id": "t", "name": "T"}]}"#,
                root.appendingPathComponent("Device3/Task Manager/For S.json"))
        let read = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true }); let list = try #require(read)
        #expect(list.items.map(\.id) == ["a", "b"] && list.count == 2 && list.removed == ["x"] && list.items[0].why == "song")
    }

    /// H7: a hand-off
    /// carries the task's due date, minutes and start date when OmniFocus has them; a list without them still reads.
    @Test func H7_aHandOffCarriesItsDatesAndLength() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        try put(#"{"format": "omnifocus-handoff-v1", "app": "S", "written": "2026-12-24T16:00:00Z", "count": 2, "items": [{"id": "a", "name": "A", "due": "2026-12-28T17:00:00Z", "minutes": 45, "start": "2026-12-26T08:00:00Z"}, {"id": "b", "name": "B"}]}"#,
                root.appendingPathComponent("Device1/Task Manager/For S.json"))
        let read = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true }); let list = try #require(read)
        let byID = Dictionary(uniqueKeysWithValues: list.items.map { ($0.id, $0) })
        let a = try #require(byID["a"]), b = try #require(byID["b"])
        #expect(a.minutes == 45 && a.due == ISO8601DateFormatter().date(from: "2026-12-28T17:00:00Z") && a.start != nil)
        #expect(b.due == nil && b.minutes == nil && b.start == nil)
    }

    /// H2 H3: the receipt lists each taken id once with the count read, and refuses to list one twice.
    @Test func H2_H3_theReceiptEchoesTheCountAndNeverListsAnIdTwice() throws {
        let dir = try folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let app = dir.appendingPathComponent("S"); try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try PriorityKit.writeTaken(app: "S", taken: [.init(id: "a", at: now)], refused: [.init(id: "b", at: now, why: "not a song")], sentCount: 2, to: app)
        let j = try JSONSerialization.jsonObject(with: Data(contentsOf: app.appendingPathComponent("omnifocus-taken.json"))) as! [String: Any]
        #expect(j["format"] as? String == "omnifocus-taken-v2" && j["sentCount"] as? Int == 2)
        #expect((j["taken"] as? [[String: Any]])?.map { $0["id"] as? String } == ["a"] && (j["refused"] as? [[String: Any]])?.first?["why"] as? String == "not a song")
        #expect(throws: PriorityKit.KitError.self) { try PriorityKit.writeTaken(app: "S", taken: [.init(id: "a", at: now), .init(id: "a", at: now)], sentCount: 2, to: app) }
        #expect(throws: PriorityKit.KitError.self) { try PriorityKit.writeTaken(app: "S", taken: [], sentCount: 0, to: dir.appendingPathComponent("missing").appendingPathComponent("S")) }
    }

    /// P1 P2: a ping from one side reaches a listener on the other, by a name every app spells the same way.
    @Test func P1_P2_aPingReachesItsListener() async throws {
        #expect(PriorityKit.Ping.appChanged("Sample App").name == "com.icgforemost.app-changed.SampleApp")
        #expect(PriorityKit.Ping.foremostChanged("Sample App!").name == "com.icgforemost.foremost-changed.SampleApp")
        final class Count: @unchecked Sendable { var n = 0; let lock = NSLock(); func add() { lock.lock(); n += 1; lock.unlock() }; var value: Int { lock.lock(); defer { lock.unlock() }; return n } }
        let heard = Count(), other = Count()
        let l = PriorityKit.listen(.foremostChanged("Test\(UUID().uuidString.prefix(6))")) { heard.add() }
        let m = PriorityKit.listen(.foremostChanged("Other")) { other.add() }
        PriorityKit.ping(PriorityKit.Ping.foremostChanged(String(l.name.split(separator: ".").last!)))
        for _ in 0..<40 where heard.value == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(heard.value == 1 && other.value == 0)
        _ = m
    }
}

/// SPEC part 7.
@Suite struct RankedTests {
    /// R1 R2: the file is checked, read back newest first, and a bad rank or a repeated id is refused.
    @Test func R1_R2_rankedFileRoundTripsAndIsChecked() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); defer { try? FileManager.default.removeItem(at: root) }
        let old = try PriorityKit.rankedFile(app: "S", items: [.init(id: "a", rank: 9, inTodayTop: false)], now: Date(timeIntervalSince1970: 1_797_000_000))
        let new = try PriorityKit.rankedFile(app: "S", items: [.init(id: "a", rank: 2, inTodayTop: true), .init(id: "b", rank: nil, inTodayTop: false)], now: Date(timeIntervalSince1970: 1_797_100_000))
        for (mac, data) in [("A", old), ("B", new)] {
            let f = root.appendingPathComponent("\(mac)/Task Manager/Ranked for S.json")
            try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try data.write(to: f)
        }
        let read = PriorityKit.readRanked(app: "S", macs: root, isLocal: { _ in true })
        #expect(read?.items == [.init(id: "a", rank: 2, inTodayTop: true), .init(id: "b", rank: nil, inTodayTop: false)])
        #expect(throws: PriorityKit.KitError.self) { _ = try PriorityKit.rankedFile(app: "S", items: [.init(id: "a", rank: 0, inTodayTop: true)]) }
        #expect(throws: PriorityKit.KitError.self) { _ = try PriorityKit.rankedFile(app: "S", items: [.init(id: "a", rank: 1, inTodayTop: true), .init(id: "a", rank: 2, inTodayTop: false)]) }
        #expect(!PriorityKit.conformance(ranked: Data(#"{"format": "foremost-ranked-v1", "app": "S", "written": "2026-12-21T12:00:00Z", "items": [{"id": "a", "inTodayTop": 1}]}"#.utf8)).isEmpty)
    }

    /// Master Coordinator, Dec 23 2026, 9:53 PM: writeTaken always wrote done false, so a Swift app could never say it finished a
    /// hand-off. The default output stays byte for byte what 1.12.2 wrote.
    @Test func takenCanSayDoneAndDefaultsToBefore() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let at = Date(timeIntervalSince1970: 1_766_500_000), app = dir.appendingPathComponent("S")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try PriorityKit.writeTaken(app: "S", taken: [.init(id: "a", at: at), .init(id: "b", at: at, done: true)], sentCount: 2, to: app)
        let o = try JSONSerialization.jsonObject(with: Data(contentsOf: app.appendingPathComponent("omnifocus-taken.json"))) as? [String: Any]
        let rows = (o?["taken"] as? [[String: Any]]) ?? []
        #expect(rows.map { $0["id"] as? String } == ["a", "b"])
        #expect(rows.map { $0["done"] as? Bool } == [false, true])
    }

    /// H6: a receipt beside the feed, in <shared folder>/, is
    /// never read by the task manager and is overwritten by every other app's. The SDK refuses it and writes nothing.
    @Test func H6_aReceiptBesideTheFeedIsRefused() throws {
        let now = Date(timeIntervalSince1970: 1_797_900_000), macs = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: macs) }
        let mac = macs.appendingPathComponent("Device1"), own = mac.appendingPathComponent("Pace Rings")
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        #expect(throws: PriorityKit.KitError.self) { try PriorityKit.writeTaken(app: "Pace Rings", taken: [.init(id: "a", at: now)], sentCount: 1, to: mac) }
        #expect(!FileManager.default.fileExists(atPath: mac.appendingPathComponent("omnifocus-taken.json").path))
        try PriorityKit.writeTaken(app: "Pace Rings", taken: [.init(id: "a", at: now)], sentCount: 1, to: own)
        #expect(FileManager.default.fileExists(atPath: own.appendingPathComponent("omnifocus-taken.json").path))
    }
}
