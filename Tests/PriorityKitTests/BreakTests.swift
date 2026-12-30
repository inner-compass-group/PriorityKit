import Foundation
import Testing
import PriorityKit
@testable import ForemostTwoWay

/// A fresh reader's tries to break H4 and H8 to H11. Scratch folders, made-up tasks.
@Suite(.serialized) struct BreakTests {
    final class Desk {
        let macs = FileManager.default.temporaryDirectory.appendingPathComponent("break-\(UUID().uuidString)")
        deinit { try? FileManager.default.removeItem(at: macs) }
        let now = Date()
        func t(_ s: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(s)) }
        @discardableResult func put(_ mac: String, _ text: String) throws -> URL {
            let f = macs.appendingPathComponent("\(mac)/Task Manager/For App.json")
            try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(text.utf8).write(to: f); return f
        }
        func list(_ s: Double, _ items: String, _ more: String = "", count: Int = 1) -> String { #"{"format":"omnifocus-handoff-v1","app":"App","written":"\#(t(s))","count":\#(count),"items":[\#(items)]\#(more)}"# }
        func read(_ local: @escaping @Sendable (URL) -> Bool = { _ in true }) -> PriorityKit.HandOffList? { PriorityKit.readHandOff(app: "App", macs: macs, isLocal: local) }
        func keptAlive(_ id: String, _ l: PriorityKit.HandOffList?) -> Bool { l.map { r in (r.items.contains { $0.id == id } || r.moved.contains { $0.id == id }) && !r.removed.contains(id) } ?? true }   // nil: drop nothing
    }
    let a = #"{"id":"a","name":"A"}"#, b = #"{"id":"b","name":"B"}"#

    // Half written files. nil says nothing about any task (H10). Plants: OFP_PLANT_HALFLIST=1, OFP_PLANT_OLDCLOUD=1 (the one still in the cloud).
    @Test func aHalfWrittenNewestListDropsNothing() throws {
        let d = Desk(); try d.put("Old", d.list(-9000, a))
        let whole = d.list(-60, a + "," + b, count: 2); try d.put("New", String(whole.prefix(whole.count - 12)))
        // b is held by the app; the older whole list doesn't know it. Handing that over as the newest says b was withdrawn.
        #expect(d.keptAlive("b", d.read()))
    }
    @Test func aHalfWrittenListThatNamedAMoveDropsNothing() throws {
        let d = Desk(); try d.put("New", d.list(-10, b))
        let whole = d.list(-600, b, #","moved":[{"id":"a","at":"\#(d.t(-700))"}]"#); try d.put("Moved here", String(whole.prefix(whole.count - 5)))
        #expect(d.keptAlive("a", d.read()), "the only copy of a moved task")
    }
    @Test func aMoveInAListStillInTheCloudDropsNothing() throws {
        let d = Desk(); try d.put("New", d.list(-10, b))
        let f = try d.put("Moved here", d.list(-600, b, #","moved":[{"id":"a","at":"\#(d.t(-700))"}]"#)); try FileManager.default.setAttributes([.modificationDate: d.now.addingTimeInterval(-600)], ofItemAtPath: f.path)
        #expect(d.keptAlive("a", d.read { !$0.path.contains("Moved here") }))
    }
    @Test func anEmptyFileDropsNothing() throws { let d = Desk(); try d.put("Old", d.list(-9000, a)); try d.put("New", ""); #expect(d.keptAlive("b", d.read())) }

    /// A retired Mac's broken list stops holding the others up after 60 days.
    @Test func anOldBrokenListDoesNotHoldTheOthersUp() throws {
        let d = Desk(); try d.put("New", d.list(-10, a)); let f = try d.put("Retired", "{")
        try FileManager.default.setAttributes([.modificationDate: d.now.addingTimeInterval(-61 * 86_400)], ofItemAtPath: f.path)
        #expect(d.read()?.items.map(\.id) == ["a"])
        try d.put("Other", d.list(-5, b).replacingOccurrences(of: "\"app\":\"App\"", with: "\"app\":\"Else\"")); #expect(d.read()?.items.map(\.id) == ["a"], "another app's list is not ours")
    }

    // One odd entry. A move or item with no id could be any task: nothing is said. Plants: OFP_PLANT_NAMELESSLOST=1, OFP_PLANT_ONEBADMARK=1.
    @Test func aMoveWithNoIdSaysNothing() throws { let d = Desk(); try d.put("M", d.list(-10, b, #","moved":[{"at":"\#(d.t(-9))"}]"#)); #expect(d.read() == nil) }
    @Test func oneBadItemDoesNotLoseTheList() throws { let d = Desk(); try d.put("M", d.list(-10, a + #",{"id":"x"}"#, count: 2)); let r = d.read(); #expect(r?.items.map(\.id) == ["a", "x"], "left out, it would read as withdrawn"); #expect(r?.items.last?.name == "") }
    @Test func oneBadMoveDoesNotLoseTheList() throws { let d = Desk(); try d.put("M", d.list(-10, b, #","moved":[{"id":"a","at":"\#(d.t(-9))"},{"id":"z","at":"soon"}]"#)); let r = d.read(); #expect(r?.items.map(\.id) == ["b"]); #expect(r?.moved.map(\.id) == ["a", "z"]) }
    @Test func oneBadMarkDoesNotLoseTheList() throws { let d = Desk(); try d.put("M", d.list(-10, a, #","removed":[{"at":"x"},{"id":"z"}]"#)); #expect(d.read()?.items.map(\.id) == ["a"]) }
    @Test func everyPartOfTheWrongKindReadsAsMissing() throws {
        let d = Desk(); try d.put("M", d.list(-10, #"{"id":"a","name":"A","project":7,"folders":"x","tags":[1],"why":null,"tagged":"yes","due":"soon","minutes":"30","start":5,"note":["n"],"links":"http://x","omnifocus":1,"flagged":"true","priority":"1","priorityFrom":3,"repeats":{},"attachment":0,"movedAt":"then"}"#))
        var want = PriorityKit.HandOffItem(id: "a", name: "A")
        // SDK 1.16 (H16): each is still missing, and now named. `why` is null, which is simply missing; `priorityFrom` is not looked at without a priority.
        want.unread = ["attachment", "due", "flagged", "folders", "links", "minutes", "movedAt", "note", "omnifocus", "priority", "project", "repeats", "start", "tagged", "tags"]
        // SDK 1.16 (H23): and the raw value of each is kept, so saving it loses nothing.
        want.extra = ["project": .int(7), "folders": .text("x"), "tags": .list([.int(1)]), "tagged": .text("yes"), "due": .text("soon"), "minutes": .text("30"), "start": .int(5),
                      "note": .list([.text("n")]), "links": .text("http://x"), "omnifocus": .int(1), "flagged": .text("true"), "priority": .text("1"), "priorityFrom": .int(3),
                      "repeats": .object([:]), "attachment": .int(0), "movedAt": .text("then")]
        let i = d.read()?.items.first; #expect(i == want)
    }
    @Test func aWrongPriorityIsNone() throws {
        for p in ["0", "6", "-1", "99999999999999999999", "2.5", "null"] { let d = Desk(); try d.put("M", d.list(-10, #"{"id":"a","name":"A","priority":\#(p),"priorityFrom":"title"}"#)); let i = d.read()?.items.first; #expect(i?.id == "a" && i?.priority == nil && i?.priorityFrom == nil, "\(p)") }
    }

    // Words
    @Test func aVeryLongNoteAndOddCharactersComeWhole() throws {
        let note = String(repeating: "Line with \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}, e\u{301}, \u{202E}rtl, \u{0}\u{1}\u{2028} \"quotes\" \\ back / slash\r\n\t", count: 40_000)
        let d = Desk(), item: [String: Any] = ["id": "a/b\\ \"c\" \u{1F600}", "name": "Odd \u{7}", "note": note, "links": ["https://example.com/a%20b?q=1&r=é#x", "https://例え.jp/", ""], "movedAt": d.t(-5)]
        let j = String(decoding: try JSONSerialization.data(withJSONObject: item), as: UTF8.self); try d.put("M", d.list(-10, j))
        let i = d.read()?.items.first; #expect(i.map { Data($0.note!.utf8) } == Data(note.utf8)); #expect(i?.links == item["links"] as? [String]); #expect(i?.id == item["id"] as? String)
    }
    @Test func aBrokenEmojiInOneNoteDoesNotLoseTheList() throws { let d = Desk(); try d.put("M", d.list(-10, #"{"id":"a","name":"A","note":"cut \ud83d here"},"# + b, count: 2)); #expect(d.read()?.items.map(\.id).contains("b") == true) }

    // The same id twice. Plants: OFP_PLANT_LISTEDTWICE=1, OFP_PLANT_OWNMARK=1.
    @Test func aTaskListedTwiceIsOne() throws { let d = Desk(); try d.put("M", d.list(-10, a + "," + a, count: 2)); #expect(d.read()?.items.count == 1) }
    @Test func openedAgainIsInTheListWhileAnOlderMacStillSaysMoved() throws {
        let d = Desk(); try d.put("Old", d.list(-900, b, #","moved":[{"id":"a","at":"\#(d.t(-1000))"}]"#)); try d.put("New", d.list(-10, a)); let r = d.read(); #expect(d.keptAlive("a", r)); #expect(r?.items.map(\.id) == ["a"])
    }
    @Test func theNewestListsOwnMarkNeverTakesAMovedTask() throws {
        let d = Desk(); try d.put("M", d.list(-10, b, #","moved":[{"id":"a","at":"\#(d.t(-900))"}],"removed":[{"id":"a","at":"\#(d.t(-1000))"}]"#)); #expect(d.keptAlive("a", d.read()), "yours may be the only copy (H4)")
    }
    @Test func aMarkInTheSameListLeavesTheTaskOutOfItems() throws { let d = Desk(); try d.put("M", d.list(-10, a, #","removed":[{"id":"a","at":"\#(d.t(-20))"}]"#)); let r = d.read(); #expect(r?.items.isEmpty == true && r?.removed == ["a"]) }

    // Clocks
    @Test func anItemMovedAfterAnotherMacsMarkStays() throws {
        let d = Desk(); try d.put("Old", d.list(-900, "", #","removed":[{"id":"a","at":"\#(d.t(-900))"}]"#, count: 0)); try d.put("New", d.list(-10, #"{"id":"a","name":"A","movedAt":"\#(d.t(-20))"}"#)); #expect(d.keptAlive("a", d.read()))
    }
    @Test func aListADayAheadDoesNotHideTheRest() throws { let d = Desk(); try d.put("Fast", d.list(86_400, a)); try d.put("Right", d.list(-10, a + "," + b, count: 2)); #expect(d.read()?.items.map(\.id) == ["a", "b"]) }

    // The receipt
    func receipt(_ taken: [PriorityKit.Taken], back: [PriorityKit.GivenBack] = [], keeps: [PriorityKit.HandOffField]? = [.note], saved: Bool = true) throws -> [String: Any] {
        let d = Desk(), f = d.macs.appendingPathComponent("M/App"); try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        try PriorityKit.writeTaken(app: "App", taken: taken, givenBack: back, sentCount: 1, keeps: keeps, saved: saved, to: f)
        return try JSONSerialization.jsonObject(with: Data(contentsOf: f.appendingPathComponent("omnifocus-taken.json"))) as! [String: Any]
    }
    /// Plant: OFP_PLANT_ATCUT=1.
    @Test func atIsRoundedUpNeverDown() throws {
        let r = try receipt([.init(id: "a", at: Date(timeIntervalSince1970: 1_800_000_000.4))]); let at = ISO8601DateFormatter().date(from: (r["taken"] as! [[String: Any]])[0]["at"] as! String)!
        #expect(at.timeIntervalSince1970 == 1_800_000_001, "H10: round your at up")
        let whole = try receipt([.init(id: "a", at: Date(timeIntervalSince1970: 1_800_000_000))]); #expect(((whole["taken"] as! [[String: Any]])[0]["at"] as! String).hasSuffix("00Z"), "a whole second stays")
    }
    /// Given back wins, and the receipt is still written: refusing it would leave the last one standing. Plant: OFP_PLANT_TAKENANDBACK=1.
    @Test func oneTaskIsNeverTakenAndGivenBack() throws {
        let r = try receipt([.init(id: "a", at: Date()), .init(id: "b", at: Date())], back: [.init(id: "a", at: Date(), why: "no")])
        #expect((r["taken"] as! [[String: Any]]).map { $0["id"] as! String } == ["b"] && (r["sentBack"] as! [[String: Any]]).count == 1)
    }
    /// This device's clock is behind the one where Move was pressed. Plant: OFP_PLANT_SLOWCLOCK=1.
    @Test func aSlowClockNeverHidesAMove() {
        var i = PriorityKit.HandOffItem(id: "a", name: "A"); let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(PriorityKit.Taken(i, at: now).at == now); i.movedAt = now.addingTimeInterval(90)
        #expect(PriorityKit.Taken(i, at: now).at == i.movedAt); #expect(PriorityKit.Taken(i, at: now.addingTimeInterval(200)).at == now.addingTimeInterval(200))
    }
}
