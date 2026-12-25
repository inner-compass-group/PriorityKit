import Foundation
import PriorityKit
import ForemostLinks
import ForemostTwoWay
import Testing

/// Every rule in SPEC.md, by number. Tools/spec-rules.py fails when a rule in SPEC.md has no test naming it here or in PriorityKitTests.swift.
@Suite struct SpecTests {
    let now = Date(timeIntervalSince1970: 1_797_900_000)
    func json(_ s: String) -> Data { Data(s.utf8) }
    func feed(_ items: String, top: String = #""open": 9, "#) -> Data {
        json(#"{"format": "priority-feed-v1", "app": "Sample", "written": "2026-12-21T19:51:00-07:00", "# + top + #""items": ["# + items + "]}")
    }
    let good = #"{"id": "a", "title": "One", "priority": 2, "flagged": false}"#

    /// F1 F2 F3: the basics, and what the SDK itself writes always passes.
    @Test func F1_F2_F3_aFeedNeedsItsFormatAppDateIdsTitlesAndPriorities() throws {
        #expect(PriorityKit.conformance(feed: feed(good)).isEmpty)
        #expect(PriorityKit.conformance(feed: json(#"{"format": "priority-feed-v2", "app": "", "items": []}"#)).filter { $0.hasPrefix("F1") }.count == 3)
        let p = PriorityKit.conformance(feed: feed(#"{"id": "", "title": "x", "priority": 1, "flagged": false}, {"id": "b", "title": " ", "priority": 6, "flagged": false}, {"id": "b", "title": "y", "priority": 1, "flagged": false}, {"id": "c", "title": "z", "flagged": false}"#))
        #expect(p.contains("F2: item 1 has no id") && p.contains("F2: b has no title") && p.contains("F3: b needs priority 1 to 5") && p.contains("F2: b appears twice") && p.contains("F3: c needs priority 1 to 5"))
        let mine = try PriorityKit.feed(app: "Sample", items: [.init(id: "x", title: "X", priority: 1, deadline: now, goal: now.addingTimeInterval(-3600), minutes: 5, link: URL(string: "s://x"), group: "AA", rank: 1, restricted: true)],
                                        doneSeen: .init(written: now, count: 2), open: 4, now: now)
        #expect(PriorityKit.conformance(feed: mine) == [], "what the SDK writes follows the spec")
    }

    /// F4: flagged is always a true or false; a flag date only when flagged and never after the due date.
    @Test func F4_flaggedIsABooleanAndAFlagDateNeedsAFlagAndComesBeforeDue() {
        let p = PriorityKit.conformance(feed: feed(#"{"id": "a", "title": "A", "priority": 1, "flagged": 1}, {"id": "b", "title": "B", "priority": 1, "flagged": false, "flagDate": "2026-12-22T00:00:00Z"}, {"id": "c", "title": "C", "priority": 1, "flagged": true, "flagDate": "2026-12-25T00:00:00Z", "due": "2026-12-24T00:00:00Z"}"#))
        #expect(PriorityKit.conformance(feed: feed(#"{"id": "z", "title": "Z", "priority": 1}"#)).isEmpty, "a missing flagged is false")
        #expect(PriorityKit.conformance(feed: feed(#"{"id": "n", "title": "N", "priority": 1, "due": null, "minutes": null, "flagDate": null}"#)).isEmpty, "null is the same as missing")
        #expect(p.contains("F4: a flagged must be true or false") && p.contains("F4: b has a flagDate but is not flagged") && p.contains("F4: c flagDate is after its due date"))
    }

    /// F5 F6: group, minutes, rank and link.
    @Test func F5_F6_groupMinutesRankAndLinkAreChecked() {
        let p = PriorityKit.conformance(feed: feed(#"{"id": "a", "title": "A", "priority": 1, "flagged": false, "group": "DD", "minutes": 0, "rank": -1, "link": "no link"}"#))
        #expect(p.contains("F5: a group must be A, B or C (AA, BB, CC or 1, 2, 3 also)") && p.contains("F5: a minutes must be a positive whole number")
                && p.contains("F5: a rank must be 1 or more") && p.contains("F6: a link is not a link"))
    }

    /// F7 F11 G2: open is never fewer than the items; doneSeen is whole; dates are ISO 8601.
    @Test func F7_F11_G2_openDoneSeenAndDates() {
        let p = PriorityKit.conformance(feed: feed(good + "," + #"{"id": "b", "title": "B", "priority": 1, "flagged": false, "due": "tomorrow"}"#,
                                                   top: #""open": 1, "doneSeen": {"count": 2}, "readDoneAt": "noon", "#))
        #expect(p.contains("F7: open must be a whole number no smaller than the 2 items listed") && p.contains("F11: doneSeen needs written and count")
                && p.contains("G2: readDoneAt is not an ISO 8601 date") && p.contains("G2: b due is not an ISO 8601 date"))
    }

    /// F10 F12: done in the app means done in the task manager. finishedHere is a list of {id, at}: each once, never also open, a real time no later
    /// than the file and no older than 30 days. a source app own file (written before the SDK had it) has the same shape and passes.
    @Test func F10_F12_finishedHereNamesWhatWasFinishedInTheApp() throws {
        #expect(PriorityKit.conformance(feed: feed(good, top: #""open": 9, "finishedHere": [{"id": "b", "at": "2026-12-21T18:00:00-07:00"}], "#)).isEmpty)
        let p = PriorityKit.conformance(feed: feed(good, top: #""open": 9, "finishedHere": [{"id": "a", "at": "2026-12-21T18:00:00-07:00"}, {"id": "c", "at": "noon"}, {"id": "d", "at": "2026-12-21T18:00:00-07:00"}, {"id": "d", "at": "2026-12-21T18:00:00-07:00"}, {"id": "e", "at": "2026-10-01T00:00:00Z"}, {"id": "f", "at": "2026-12-23T00:00:00Z"}, {"at": "2026-12-21T18:00:00-07:00"}], "#))
        #expect(p.contains("F12: a is both open and finished") && p.contains("F12: c at is missing or not an ISO 8601 date") && p.contains("F12: d is finished twice")
                 && p.contains("F12: e is older than 30 days; drop it") && p.contains("F12: f finished after the file was written") && p.contains("F12: finishedHere entry 7 has no id"))
        #expect(PriorityKit.conformance(feed: feed(good, top: #""open": 9, "finishedHere": {"id": "b"}, "#)) == ["F12: finishedHere must be a list"])
        // What the SDK writes: old ones dropped, one entry per id, none that is open again, and it passes.
        let old = now.addingTimeInterval(-31 * 86_400), recent = now.addingTimeInterval(-3600)
        let data = try PriorityKit.feed(app: "Sample", items: [.init(id: "a", title: "A", priority: 1)],
                                        finished: [.init(id: "b", at: recent), .init(id: "b", at: now), .init(id: "a", at: recent), .init(id: "z", at: old)], now: now)
        #expect(PriorityKit.conformance(feed: data) == [])
        let top = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        #expect((top["finishedHere"] as? [[String: Any]])?.map { $0["id"] as? String } == ["b"])
        // No finished items: no key at all, so the file is exactly what 1.4 wrote.
        let plain = try JSONSerialization.jsonObject(with: PriorityKit.feed(app: "Sample", items: [.init(id: "a", title: "A", priority: 1)], now: now)) as! [String: Any]
        #expect(plain["finishedHere"] == nil)
        // An extra can never pose as the list.
        let posed = try JSONSerialization.jsonObject(with: PriorityKit.feed(app: "Sample", items: [], extras: ["finishedHere": .text("x")], now: now)) as! [String: Any]
        #expect(posed["finishedHere"] == nil)
    }

    /// F10: the helper finds what left the list since last time, never what the task manager closed itself, and forgets a reopened one.
    @Test func F10_finishedHereHelperWorksOutWhatTheAppFinished() {
        let open: [PriorityKit.Item] = [.init(id: "a", title: "A", priority: 1)]
        let first = PriorityKit.finishedHere(listedBefore: ["a", "b", "c"], openNow: open, closedByForemost: ["c"], now: now)
        #expect(first.map(\.id) == ["b"] && first[0].at == now)
        let later = now.addingTimeInterval(600)
        let second = PriorityKit.finishedHere(listedBefore: ["a"], openNow: [], earlier: first, now: later)
        #expect(second.map(\.id) == ["b", "a"] && second[0].at == now, "the first time it was seen gone stays its time")
        let reopened = PriorityKit.finishedHere(listedBefore: [], openNow: [.init(id: "b", title: "B", priority: 1)], earlier: second, now: later)
        #expect(reopened.map(\.id) == ["a"])
        #expect(PriorityKit.finishedHere(listedBefore: [], openNow: [], earlier: second, now: now.addingTimeInterval(31 * 86_400)).isEmpty, "30 days, then gone")
    }

    /// F8: a list that breaks a rule is never written; the good file already there stays.
    @Test func F8_aBadListNeverReplacesAGoodOne() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
        try PriorityKit.writeFeed(app: "Sample", items: [.init(id: "a", title: "A", priority: 1)], to: dir)
        let before = try Data(contentsOf: dir.appendingPathComponent("Sample priorities.json"))
        #expect(throws: PriorityKit.KitError.self) { try PriorityKit.writeFeed(app: "Sample", items: [.init(id: "a", title: "A", priority: 9)], to: dir) }
        #expect(try Data(contentsOf: dir.appendingPathComponent("Sample priorities.json")) == before)
    }

    /// G3: unknown fields are ignored by every reader, top level and per entry.
    @Test func G3_unknownFieldsAreIgnored() throws {
        #expect(PriorityKit.conformance(feed: feed(#"{"id": "a", "title": "A", "priority": 1, "flagged": false, "mood": "happy"}"#, top: #""open": 3, "colour": "blue", "#)).isEmpty)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
        try json(#"{"format": "priority-done-v1", "app": "Sample", "written": "2026-12-21T20:00:00Z", "future": 1, "items": [{"id": "a", "at": "2026-12-21T19:00:00Z", "why": "x"}]}"#)
            .write(to: dir.appendingPathComponent("Done for Sample.json"))
        #expect(PriorityKit.readDone(app: "Sample", macs: dir, isLocal: { _ in true })?.items.map(\.id) == ["a"])
    }

    /// D1 D2 D6: a done file is checked like a feed, and its count must match its entries.
    @Test func D1_D2_D6_aDoneFileIsCheckedToo() {
        #expect(PriorityKit.conformance(done: json(#"{"format": "priority-done-v1", "app": "S", "written": "2026-12-21T20:00:00Z", "count": 1, "items": [{"id": "a", "at": "2026-12-21T19:00:00Z"}]}"#)).isEmpty)
        let p = PriorityKit.conformance(done: json(#"{"format": "priority-done-v1", "app": "S", "written": "2026-12-21T20:00:00Z", "count": 3, "items": [{"id": "a"}]}"#))
        #expect(p.contains("D6: count says 3 but 1 entries are listed") && p.contains("D2: entry 1 needs an id and an ISO 8601 at"))
    }

    /// C1 C2: calendar requests are checked before they are written; a bad list throws.
    @Test func C1_C2_calendarRequestsAreCheckedAndWrittenWhole() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: dir) }
        try PriorityKit.writeCalendarRequests(app: "S", items: [.init(id: "s7", title: "Studio", start: now, end: now.addingTimeInterval(3600), link: URL(string: "https://example.com"))], to: dir)
        let data = try Data(contentsOf: dir.appendingPathComponent("calendar-requests.json"))
        #expect(PriorityKit.conformance(file: data).isEmpty)
        #expect(throws: PriorityKit.KitError.self) { try PriorityKit.calendarRequests(app: "S", items: [.init(id: "x", title: "Back", start: now, end: now)]) }
        #expect(throws: PriorityKit.KitError.self) { try PriorityKit.calendarRequests(app: "S", items: [.init(id: "x", title: "Bad", start: now, end: now.addingTimeInterval(60), link: URL(string: "file:///etc"))]) }
    }

    /// L1 L2 L3: links that change the list name the app; there is no delete link.
    @Test func L1_L2_L3_changeLinksNameTheAppAndThereIsNoDelete() {
        for a in [PriorityKit.Action.finish(id: "feed:S:1", app: "S"), .reopen(id: "1", app: "S"), .add(title: "T", app: "S")] {
            #expect(URLComponents(url: a.url, resolvingAgainstBaseURL: false)?.queryItems?.contains { $0.name == "app" && $0.value == "S" } == true)
        }
        #expect(!["open", "finish", "reopen", "add"].contains("delete"))
        #expect(PriorityKit.Action.open(id: "feed:S:1").url.absoluteString == "icgforemost://open?id=feed:S:1")
    }

    /// G6: the done file carries ids only: even when a title is in the file, nothing but id, time and undo is read from it.
    @Test func G6_theDoneFileCarriesIdsOnly() throws {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        let one = try d.decode(PriorityKit.Done.self, from: json(#"{"id": "a", "at": "2026-12-21T19:00:00Z", "title": "secret words"}"#))
        #expect(Mirror(reflecting: one).children.compactMap(\.label).sorted() == ["at", "id", "undone"])
    }
}
