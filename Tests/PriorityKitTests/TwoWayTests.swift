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

    /// H7: 0 minutes or less is no estimate, so it reads as unknown and the task still comes through. Plant: OFP_PLANT_ZEROMINUTES=1.
    @Test func H7_noMinutesAtAllIsNoEstimate() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        try put(#"{"format": "omnifocus-handoff-v1", "app": "S", "written": "2026-12-28T16:00:00Z", "count": 3, "items": [{"id": "a", "name": "A", "minutes": 0}, {"id": "b", "name": "B", "minutes": -5}, {"id": "c", "name": "C", "minutes": 1}]}"#,
                root.appendingPathComponent("Device1/Task Manager/For S.json"))
        let read = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true })   // outside #require, which refuses the closure
        let list = try #require(read)
        #expect(list.items.map(\.id) == ["a", "b", "c"] && list.items.map(\.minutes) == [nil, nil, 1])
    }

    /// H8 (SDK 1.15; the user, Dec 28 2026: "get all of the stuff cleaned out of OmniFocus and put in the apps that they belong in and knowing their
    /// priorities"): a moved task keeps its note, links, flag, priority and repeat. An old list still reads, and an old app reads a new list.
    /// Plants: OFP_PLANT_NOHANDOFFNOTE=1, OFP_PLANT_NOHANDOFFLINKS=1, OFP_PLANT_ANYPRIORITY=1.
    @Test func H8_aMovedTaskCarriesAllOfItself() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        let text = #"{"format": "omnifocus-handoff-v1", "app": "S", "written": "2026-12-28T16:00:00Z", "count": 3, "items": [{"id": "a", "name": "A", "note": "First line\nhttps://example.com/a", "links": ["https://example.com/a"], "omnifocus": "omnifocus:///task/a", "flagged": true, "priority": 2, "priorityFrom": "title", "repeats": "FREQ=WEEKLY", "attachment": false, "movedAt": "2026-12-28T15:00:00Z"}, {"id": "b", "name": "B"}, {"id": "c", "name": "C", "note": 5, "links": "x", "priority": 9, "priorityFrom": "title"}]}"#
        try put(text, root.appendingPathComponent("Device1/Task Manager/For S.json"))
        let read = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true }); let list = try #require(read)
        #expect(list.items.map(\.id) == ["a", "b", "c"])
        let a = list.items[0], b = list.items[1], c = list.items[2]
        #expect(a.note == "First line\nhttps://example.com/a")
        #expect(a.links == ["https://example.com/a"] && a.omnifocus == "omnifocus:///task/a")
        #expect(a.flagged == true && a.priority == 2 && a.priorityFrom == "title" && a.repeats == "FREQ=WEEKLY" && a.attachment == false)
        #expect(a.movedAt == ISO8601DateFormatter().date(from: "2026-12-28T15:00:00Z") && b.movedAt == nil)
        #expect(b.note == nil && b.links == nil && b.flagged == nil && b.priority == nil && b.attachment == nil)
        #expect(c.note == nil && c.links == nil && c.priority == nil && c.priorityFrom == nil)
        // An app that knows only the first fields, as every app before 1.15.
        struct Old: Decodable { struct Item: Decodable { var id: String, name: String }; var items: [Item] }
        #expect(try JSONDecoder().decode(Old.self, from: Data(text.utf8)).items.map(\.id) == ["a", "b", "c"])
        let said = PriorityKit.conformance(file: Data(text.utf8))
        #expect(said.contains { $0.hasPrefix("H8: c note") } && said.contains { $0.hasPrefix("H8: c links") } && said.contains { $0.hasPrefix("H8: c priority must") } && !said.contains { $0.contains(": a ") })
    }
    /// H8 and H9. The planned day is read as its
    /// own date, an app can say it keeps it, and a wrong kind is named. Plant: OFP_PLANT_NOHANDOFFPLANNED=1.
    @Test func H8_iCantLoseAnythingPlannedDates() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        let text = #"{"format": "omnifocus-handoff-v1", "app": "S", "written": "2026-12-28T16:00:00Z", "count": 2, "items": [{"id": "a", "name": "A", "due": "2027-01-09T17:00:00Z", "start": "2027-01-02T15:00:00Z", "planned": "2027-01-05T16:00:00Z", "movedAt": "2026-12-28T15:00:00Z"}, {"id": "b", "name": "B", "planned": 7}]}"#
        try put(text, root.appendingPathComponent("Device1/Task Manager/For S.json"))
        let read = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true }); let list = try #require(read)
        let iso = ISO8601DateFormatter(), a = list.items[0]
        #expect(a.planned == iso.date(from: "2027-01-05T16:00:00Z") && a.due == iso.date(from: "2027-01-09T17:00:00Z") && a.start == iso.date(from: "2027-01-02T15:00:00Z"))
        #expect(list.items[1].planned == nil && list.items.count == 2, "a wrong kind reads as missing and the task still comes")
        let said = PriorityKit.conformance(file: Data(text.utf8))
        #expect(said.contains { $0.hasPrefix("H8/G2: b planned") } && !said.contains { $0.contains(": a ") })
        let app = root.appendingPathComponent("Device1/S"); try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try PriorityKit.writeTaken(app: "S", taken: [.init(a, at: Date())], sentCount: 2, keeps: [.planned, .due], saved: true, to: app)
        let keeps = (try JSONSerialization.jsonObject(with: Data(contentsOf: app.appendingPathComponent("omnifocus-taken.json"))) as? [String: Any])?["keeps"] as? [String]
        #expect(keeps == ["due", "planned"])
    }
    /// H10.
    /// Plant: OFP_PLANT_NOMOVEDLIST=1.
    @Test func H10_theListNamesWhatWasMoved() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        let text = #"{"format": "omnifocus-handoff-v1", "app": "S", "written": "2026-12-28T16:00:00Z", "count": 1, "items": [{"id": "b", "name": "B"}], "moved": [{"id": "a", "at": "2026-12-28T15:00:00Z"}]}"#
        try put(text, root.appendingPathComponent("Device1/Task Manager/For S.json"))
        let read = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true }); let list = try #require(read)
        #expect(list.moved.map(\.id) == ["a"] && list.items.map(\.id) == ["b"])
        // Another Mac that never heard of the move writes last. Plant: OFP_PLANT_MOVEDNEWEST=1.
        try put(#"{"format": "omnifocus-handoff-v1", "app": "S", "written": "2026-12-28T17:00:00Z", "count": 1, "items": [{"id": "b", "name": "B2"}]}"#, root.appendingPathComponent("Device2/Task Manager/For S.json"))
        let later = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true }); let two = try #require(later)
        #expect(two.items.map(\.name) == ["B2"] && two.moved.map(\.id) == ["a"])
        #expect(PriorityKit.conformance(file: Data(text.utf8)).isEmpty)
        #expect(PriorityKit.conformance(file: Data(text.replacingOccurrences(of: #""id": "a", "at": "2026-12-28T15:00:00Z""#, with: #""id": "a""#).utf8)).contains { $0.hasPrefix("H10") })
    }
    /// H4: a Wrong App mark is kept only where it was pressed, and another device's newer list still offers the
    /// task. Plants: OFP_PLANT_REMOVEDNEWEST=1, OFP_PLANT_REMOVEDFOREVER=1, OFP_PLANT_REMOVEDMOVED=1.
    @Test func H4_aWrongAppMarkIsReadFromEveryDevice() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        func t(_ hours: Double) -> String { ISO8601DateFormatter().string(from: Date().addingTimeInterval(-hours * 3_600)) }
        func mark(_ id: String, _ hours: Double) -> String { #"{"id": "\#(id)", "at": "\#(t(hours))", "why": "wrong app"}"# }
        let marks = [mark("a", 48), mark("old", 40 * 24), mark("moved", 48), mark("going", 48), #"{"id": "odd", "at": 7}"#].joined(separator: ", ")
        try put(#"{"format": "omnifocus-handoff-v1", "app": "S", "written": "\#(t(47))", "count": 0, "items": [], "removed": [\#(marks)]}"#, root.appendingPathComponent("Device1/Task Manager/For S.json"))
        let items = ["a", "b", "old", "moved", "odd"].map { #"{"id": "\#($0)", "name": "Made up"}"# } + [#"{"id": "going", "name": "Made up", "movedAt": "\#(t(1))"}"#]
        try put(#"{"format": "omnifocus-handoff-v1", "app": "S", "written": "\#(t(1))", "count": 6, "items": [\#(items.joined(separator: ", "))], "moved": [{"id": "moved", "at": "\#(t(2))"}]}"#, root.appendingPathComponent("Device2/Task Manager/For S.json"))
        let read = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true }); let list = try #require(read)
        #expect(list.removed == ["a", "odd"] && list.items.map(\.id) == ["b", "old", "moved", "going"])
        #expect(list.count == 6, "the list's own count, to echo")
    }
    /// H9: the receipt says what the app keeps, and says nothing when the app doesn't.
    @Test func H9_theReceiptSaysWhatTheAppKeeps() throws {
        let dir = try folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let app = dir.appendingPathComponent("S"); try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let file = app.appendingPathComponent("omnifocus-taken.json")
        func keeps() throws -> [String]? { (try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])?["keeps"] as? [String] }
        try PriorityKit.writeTaken(app: "S", taken: [.init(id: "a", at: now)], sentCount: 1, keeps: [.priority, .note, .note], to: app)
        #expect(try keeps() == ["note", "priority"])
        #expect(PriorityKit.conformance(file: try Data(contentsOf: file)).isEmpty)
        try PriorityKit.writeTaken(app: "S", taken: [.init(id: "a", at: now)], sentCount: 1, to: app)
        #expect(try keeps() == nil)
    }

    /// H11: only an app that says so
    /// gets a move. Plant: OFP_PLANT_NOSAVED=1.
    @Test func H11_theReceiptPromisesOnlyWhatTheAppSays() throws {
        let dir = try folder(); defer { try? FileManager.default.removeItem(at: dir) }
        let app = dir.appendingPathComponent("S"); try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let file = app.appendingPathComponent("omnifocus-taken.json")
        func has() throws -> Bool? { (try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])?["saved"] as? Bool }
        try PriorityKit.writeTaken(app: "S", taken: [.init(id: "a", at: now)], sentCount: 1, to: app); #expect(try has() == nil)
        try PriorityKit.writeTaken(app: "S", taken: [.init(id: "a", at: now)], sentCount: 1, keeps: [.note], saved: true, to: app); #expect(try has() == true)
        #expect(PriorityKit.conformance(file: try Data(contentsOf: file)).isEmpty)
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
        // Opened again in the app: the receipt says so in words, never by leaving "done" out.
        for done in [true, false] {
            try PriorityKit.writeTaken(app: "S", taken: [.init(id: "a", at: now, done: done)], sentCount: 1, to: app)
            let now = try JSONSerialization.jsonObject(with: Data(contentsOf: app.appendingPathComponent("omnifocus-taken.json"))) as! [String: Any]
            #expect((now["taken"] as? [[String: Any]])?.first?["done"] as? Bool == done)
        }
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
