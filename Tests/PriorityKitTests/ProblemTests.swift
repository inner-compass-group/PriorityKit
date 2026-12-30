import Foundation
@testable import ForemostTwoWay
import Testing
@testable import PriorityKit
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// One small test for each real problem in PriorityKit 1.15.0. Each fails on 1.15.0 and passes with "Suggested fixes.patch".
@Suite(.serialized) struct ProblemTests {
    /// A time some hours from now, as the files write it.
    func t(_ hours: Double) -> String { ISO8601DateFormatter().string(from: Date().addingTimeInterval(hours * 3_600)) }
    func list(_ items: String, written: Double = 0, count: Int = 1) -> String {
        #"{"format": "omnifocus-handoff-v1", "app": "S", "written": "\#(t(written))", "count": \#(count), "items": [\#(items)]}"#
    }

    /// 1. The note can't be read, so the app has a task with no note. The receipt still answers the press of Move, says "saved" and "keeps note",
    /// and that is all the task manager needs to clear the only whole copy (H9, H11, H13).
    @Test func problem1_aReceiptNeverAnswersForAPartThatWasNotRead() throws {
        for bad in [#""note": ["line one", "line two"]"#, #""minutes": 45.5"#, #""priority": 9"#, #""links": ["https://example.com", null]"#, #""tags": ["a", 5]"#, #""due": "2026-12-28T17:00:00+0530""#] {
            let s = try Shared(); try s.put(list(#"{"id": "a", "name": "Made up", \#(bad), "movedAt": "\#(t(-1))"}"#), "For S.json")
            let item = try #require(s.handOff()?.items.first)
            // Also after the app saved its copy and opened again.
            let saved = try JSONDecoder().decode(PriorityKit.HandOffItem.self, from: JSONEncoder().encode(item))
            for i in [item, saved] {
                try PriorityKit.writeTaken(app: "S", taken: [.init(i)], sentCount: 1, keeps: PriorityKit.HandOffField.allCases, saved: true, to: s.app)
                let rows = try s.receipt["taken"] as? [[String: Any]], row = try #require(rows?.first)
                #expect(row["movedAt"] == nil, "the receipt lets the task be cleared, and this was lost: \(bad)")
            }
        }
    }
    /// 2. PROTOCOL-SEMANTICS says a date alone means 5 PM local that day. The reader throws it away.
    @Test func problem2_aDateWithNoTimeIsStillADate() throws {
        let s = try Shared(); try s.put(list(#"{"id": "a", "name": "Made up", "due": "2026-12-28", "start": "2026-12-27", "planned": "2026-11-01"}"#), "For S.json")
        let i = try #require(s.handOff()?.items.first); var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
        for (d, day) in [(i.due, [2026, 12, 28]), (i.start, [2026, 12, 27]), (i.planned, [2026, 11, 1])] {
            let c = d.map { cal.dateComponents([.year, .month, .day, .hour], from: $0) }
            #expect(c?.year == day[0] && c?.month == day[1] && c?.day == day[2] && c?.hour == 17)
        }
    }
    /// 3. A day planned on a Mac set to another calendar (Thai, Japanese) goes out as the year 2569 or 8, and a real day comes in as the wrong one.
    @Test func problem3_aPlannedDayIsTheSameDayInEveryCalendar() throws {
        let zone = TimeZone(identifier: "America/Denver")!, noon = try #require(PriorityKit.date("2026-12-22T12:00:00-07:00"))
        var plain = Calendar(identifier: .gregorian); plain.timeZone = zone
        for id in [Calendar.Identifier.buddhist, .japanese, .hebrew, .islamicUmmAlQura] {
            var theirs = Calendar(identifier: id); theirs.timeZone = zone
            #expect(PriorityKit.Change(op: "o", kind: .plan, id: "a", date: noon, calendar: theirs).day == "2026-12-22")
            #expect(PriorityKit.day("2026-12-22", calendar: theirs) == plain.startOfDay(for: noon))
        }
    }
    /// 4. The list says 3 tasks and holds 2, or gives two tasks one id. The missing one looks withdrawn, so the app drops its copy (H10), and the
    /// echoed count (H3) is 3, so no red notice shows.
    @Test func problem4_aListThatDoesNotAddUpIsNotTrusted() throws {
        let short = try Shared(); try short.put(list(#"{"id": "a", "name": "A"}, {"id": "b", "name": "B"}"#, count: 3), "For S.json")
        #expect(short.handOff() == nil)
        let twins = list(#"{"id": "a", "name": "Call the made-up studio"}, {"id": "a", "name": "Pay the made-up bill"}"#, count: 2)
        let two = try Shared(); try two.put(twins, "For S.json")
        #expect(two.handOff() == nil)
        #expect(PriorityKit.conformance(file: Data(twins.utf8)).contains { $0.hasPrefix("H1") })
        // The very same task listed twice loses nothing, so it still reads.
        let same = try Shared(); try same.put(list(#"{"id": "a", "name": "A"}, {"id": "a", "name": "A"}"#, count: 2), "For S.json")
        #expect(same.handOff()?.items.count == 1)
    }
    /// 5. One Mac's newer done file is half written. The older one from another Mac is used as if it were the newest, and the state says all is well.
    @Test func problem5_aHalfWrittenNewerDoneFileIsNotReplacedByAnOlderOne() throws {
        let s = try Shared()
        try s.put(#"{"format": "priority-done-v1", "app": "S", "written": "\#(t(-5))", "items": []}"#, "Done for S.json", device: "D1")
        try s.put(#"{"format": "priority-done-v1", "app": "S", "written": "\#(t(0))", "items": [{"id": "a", "at""#, "Done for S.json", device: "D2")
        #expect(PriorityKit.readDoneList(app: "S", macs: s.root, isLocal: { _ in true }) == nil)
        #expect(PriorityKit.doneState(app: "S", macs: s.root, isLocal: { _ in true }) == .invalid)
        // A broken file older than the good one holds nothing up.
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-86_400)], ofItemAtPath: s.root.appendingPathComponent("D2/Task Manager/Done for S.json").path)
        #expect(PriorityKit.readDoneList(app: "S", macs: s.root, isLocal: { _ in true }) != nil)
    }
    /// 6. The disk fills up during a write. The good file that was there is gone, and for calendar requests the safety copy (C5) goes with it.
    @Test func problem6_aFullDiskNeverCostsTheFileThatWasThere() throws {
        let s = try Shared(), at = Date(timeIntervalSince1970: 1_797_000_000), big = String(repeating: "x", count: 17_000_000)
        func meeting(_ note: String) -> [PriorityKit.CalendarRequest] { [.init(id: "m", title: "Made up", start: at, end: at.addingTimeInterval(3_600), note: note)] }
        func size(_ n: String) -> Int { (try? Data(contentsOf: s.app.appendingPathComponent(n)))?.count ?? -1 }
        try PriorityKit.writeFeed(app: "S", items: [.init(id: "a", title: "Made up", priority: 1)], to: s.app)
        try PriorityKit.writeTaken(app: "S", taken: [.init(id: "a", at: at)], sentCount: 1, to: s.app)
        try PriorityKit.writeChanges(app: "S", changes: [.init(op: "1", kind: .complete, id: "a")], accepts: [.complete], to: s.app)
        try PriorityKit.writeCalendarRequests(app: "S", items: meeting("ok"), to: s.app)
        let names = ["S priorities.json", "omnifocus-taken.json", "Actions for S.json", "calendar-requests.json"], before = names.map(size)
        try filled {
            #expect(throws: (any Error).self) { try PriorityKit.writeFeed(app: "S", items: [.init(id: "a", title: "Made up", priority: 1, note: big)], to: s.app, seconds: 60) }
            #expect(throws: (any Error).self) { try PriorityKit.writeTaken(app: "S", taken: [.init(id: "a", at: at)], refused: [.init(id: "b", at: at, why: big)], sentCount: 1, to: s.app, seconds: 60) }
            #expect(throws: (any Error).self) { try PriorityKit.writeChanges(app: "S", changes: [.init(op: "2", rawKind: "complete", id: big, at: at)], accepts: [.complete], to: s.app, seconds: 60) }
            #expect(throws: (any Error).self) { try PriorityKit.writeCalendarRequests(app: "S", items: meeting(big), to: s.app, seconds: 60) }
        }
        for (n, was) in zip(names, before) { #expect(size(n) == was, "\(n) held \(was) bytes") }
    }
    /// Files can't grow past 16 MB while `work` runs: the write fails partway, as on a full disk. No other test here writes that much.
    /// One at a time: the limit is the whole program's, and tests in other suites run at once.
    static let oneAtATime = NSLock()
    func filled(_ work: () throws -> Void) throws {
        Self.oneAtATime.lock(); defer { Self.oneAtATime.unlock() }
        signal(SIGXFSZ, SIG_IGN)
        #if canImport(Glibc)
        let kind = __rlimit_resource_t(RLIMIT_FSIZE.rawValue)
        #else
        let kind = RLIMIT_FSIZE
        #endif
        var was = rlimit(); getrlimit(kind, &was); var small = was; small.rlim_cur = 16_000_000
        try #require(setrlimit(kind, &small) == 0); defer { setrlimit(kind, &was) }
        try work()
    }
    /// 7. Two devices list the same task with the same press of Move. Which text is read goes by the order of the folders, not by which list is newer.
    @Test func problem7_theNewerTextWinsWhicheverFolderIsFirst() throws {
        for (older, newer) in [("D1", "D2"), ("D2", "D1")] {
            let s = try Shared()
            try s.put(list(#"{"id": "a", "name": "Made up", "note": "old words", "movedAt": "\#(t(-3))"}"#, written: -2), "For S.json", device: older)
            try s.put(list(#"{"id": "a", "name": "Made up", "note": "new words", "movedAt": "\#(t(-3))"}"#, written: -1), "For S.json", device: newer)
            #expect(s.handOff()?.items.first?.note == "new words")
        }
    }
    /// 8. G9 says a clock a day ahead never wins. For a moved task it does, over a later press from a Mac whose clock is right.
    @Test func problem8_aFastClockNeverWinsAMovedTask() throws {
        let s = try Shared()
        try s.put(list(#"{"id": "a", "name": "Made up", "note": "old words", "movedAt": "\#(t(23))"}"#, written: 23), "For S.json", device: "Fast")
        try s.put(list(#"{"id": "a", "name": "Made up", "note": "new words", "movedAt": "\#(t(-1))"}"#), "For S.json", device: "Right")
        #expect(s.handOff()?.items.first?.note == "new words")
    }
    /// 9. One folder reached by two paths (a shortcut) gets two lines of writes, so an older list lands after a newer one, with a higher number.
    @Test func problem9_twoPathsToOneFolderStillWriteInOrder() throws {
        let s = try Shared(), link = s.root.appendingPathComponent("shortcut"), app = s.app
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app)
        let done = DispatchSemaphore(value: 0), started = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            try? PriorityKit.writeFeed(app: "S", items: [.init(id: "a", title: "older", priority: 1)], to: app, before: { _ in started.signal(); Thread.sleep(forTimeInterval: 0.4) }); done.signal()
        }
        started.wait()
        try PriorityKit.writeFeed(app: "S", items: [.init(id: "a", title: "older", priority: 1), .init(id: "b", title: "newer", priority: 1)], to: link)
        done.wait()
        let kept = try s.json(app.appendingPathComponent("S priorities.json"))["items"] as? [Any]
        #expect(kept?.count == 2, "the newer list was written over")
    }
    /// 10. The checker is how a person hears that a part is wrong. It says nothing about these.
    @Test func problem10_theCheckerNamesEveryPartItCanNotRead() {
        for bad in [#""tags": ["a", 5]"#, #""folders": "x""#, #""project": 7"#, #""why": 7"#, #""tagged": "yes""#] {
            #expect(!PriorityKit.conformance(file: Data(list(#"{"id": "a", "name": "A", \#(bad)}"#).utf8)).isEmpty, "\(bad)")
        }
        for bad in [#""saved": "yes", "taken": []"#, #""taken": [{"id": "a", "at": "2026-12-28T10:00:00Z", "done": "no"}]"#] {
            #expect(!PriorityKit.conformance(file: Data(#"{"format": "omnifocus-taken-v2", "app": "S", \#(bad)}"#.utf8)).isEmpty, "\(bad)")
        }
    }
}
