import Foundation
import PriorityKit
import ForemostTwoWay
import Testing

/// Kit 1.16, rule 3: old and new read each other both ways. These are fixed sample
/// lists, word for word in the form each kit version's the task manager wrote, with made-up tasks. Never change one: add the next version's.
/// The newest reader must read every one of them, and a reader must read a list with words it does not know yet without losing a task.
enum SampleLists {
    /// As written for kit 1.13 (SPEC part 6 at sdk/PriorityKit/v1.13.0): no dates, a Wrong App mark.
    static let v113 = #"""
    {"format": "omnifocus-handoff-v1", "app": "S", "written": "2026-12-21T20:10:00-07:00", "count": 2,
     "items": [{"id": "made-up-1", "name": "Made-up task one", "project": "Samples", "folders": ["Made-up"], "tags": ["sample"], "why": "a sample", "tagged": false},
               {"id": "made-up-2", "name": "Made-up task two", "project": "", "folders": [], "tags": [], "why": "", "tagged": true}],
     "removed": [{"id": "made-up-9", "at": "2026-12-21T19:00:00-07:00", "why": "wrong app"}]}
    """#
    /// As written for kit 1.14 (v1.14.1): due, start and minutes (H7).
    static let v114 = #"""
    {"format": "omnifocus-handoff-v1", "app": "S", "written": "2026-12-24T16:00:00-07:00", "count": 2,
     "items": [{"id": "made-up-1", "name": "Made-up task one", "project": "Samples", "folders": [], "tags": [], "why": "a sample", "tagged": false,
                "due": "2026-12-28T17:00:00-07:00", "start": "2026-12-26T08:00:00-07:00", "minutes": 45},
               {"id": "made-up-2", "name": "Made-up task two", "project": "", "folders": [], "tags": [], "why": "", "tagged": false}],
     "removed": [{"id": "made-up-9", "at": "2026-12-24T15:00:00-07:00", "why": "wrong app"}]}
    """#
    /// As written for kit 1.15: a task moved whole (H8), one already cleared (H10), one filed for another app (H14).
    static let v115 = #"""
    {"format": "omnifocus-handoff-v1", "app": "S", "written": "2026-12-29T10:00:00-07:00", "count": 1,
     "items": [{"id": "made-up-1", "name": "Made-up task one", "project": "Samples", "folders": [], "tags": ["sample"], "why": "a sample", "tagged": false,
                "due": "2027-01-04T17:00:00-07:00", "start": "2026-12-30T08:00:00-07:00", "planned": "2027-01-02T09:00:00-07:00", "minutes": 45,
                "note": "A made-up note.\nSecond line.", "links": ["https://example.com/sample"], "omnifocus": "omnifocus:///task/made-up-1",
                "flagged": true, "priority": 2, "priorityFrom": "title", "movedAt": "2026-12-29T09:59:00-07:00"}],
     "removed": [{"id": "made-up-9", "at": "2026-12-29T09:00:00-07:00", "why": "wrong app"}, {"id": "made-up-8", "at": "2026-12-29T09:30:00-07:00", "nowIn": "T"}],
     "moved": [{"id": "made-up-3", "at": "2026-12-29T08:00:00-07:00"}]}
    """#
    /// The same moved task with the words kit 1.16 plans to add, and a word nobody has planned.
    /// A reader that does not know them still gets the task whole in every part it does know, and its press.
    static let v116planned = #"""
    {"format": "omnifocus-handoff-v1", "app": "S", "written": "2027-01-08T10:00:00-07:00", "count": 1, "kit": "1.16.0", "someLaterWord": {"a": [1, 2]},
     "items": [{"id": "made-up-1", "name": "Made-up task one", "project": "Samples", "folders": [], "tags": ["sample"], "why": "a sample", "tagged": false,
                "due": "2027-01-11T17:00:00-07:00", "dueFrom": "project", "start": "2027-01-09T08:00:00-07:00", "startFrom": "task", "planned": "2027-01-10T09:00:00-07:00", "minutes": 45,
                "note": "A made-up note.", "links": ["https://example.com/sample"], "omnifocus": "omnifocus:///task/made-up-1",
                "flagged": true, "flaggedFrom": "task", "flagDate": "2027-01-10T00:00:00-07:00", "priority": 2, "priorityFrom": "title",
                "repeats": "FREQ=WEEKLY", "repeatFrom": "done", "repeatAnchor": "due", "repeatCatchUp": true, "place": 3, "inOrder": true,
                "reminders": [{"minutesFromDue": -30}], "floating": true, "doneWithSteps": false, "added": "2026-11-02T08:15:00-07:00", "changed": "2027-01-07T21:40:00-07:00",
                "steps": [{"id": "made-up-1a", "name": "Made-up second step", "place": 1, "doneAt": "2027-01-06T09:00:00-07:00"},
                          {"id": "made-up-1c", "name": "Made-up first step", "place": 0, "note": "Its own note.", "due": "2027-01-10T17:00:00-07:00",
                           "steps": [{"id": "made-up-1b", "name": "Made-up step inside", "place": 0}]}],
                "files": [{"name": "made-up.pdf", "sha256": "0000000000000000000000000000000000000000000000000000000000000000", "bytes": 12}],
                "movedAt": "2027-01-08T09:59:00-07:00", "someLaterWord": true}],
     "removed": [{"id": "made-up-9", "at": "2027-01-08T09:00:00-07:00", "why": "wrong app", "tookBack": "2027-01-07T09:00:00-07:00"}],
     "moved": [{"id": "made-up-3", "at": "2027-01-07T08:00:00-07:00", "someLaterWord": 1}],
     "returns": [{"id": "made-up-4", "at": "2027-01-08T09:30:00-07:00"}]}
    """#
    static let all: [(version: String, text: String)] = [("1.13", v113), ("1.14", v114), ("1.15", v115), ("1.16 as planned", v116planned)]
}

@Suite struct OldAndNewFilesTests {
    func read(_ text: String) throws -> PriorityKit.HandOffList {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("old-new-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: root) }
        let f = root.appendingPathComponent("Mac A/Task Manager/For S.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(text.utf8).write(to: f)
        let list = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true })
        return try #require(list, "the list was refused")
    }
    func day(_ s: String) -> Date? { ISO8601DateFormatter().date(from: s) }

    /// "I can't lose anything": every list an older the task manager wrote is read by this kit, each task and each mark, none left out.
    @Test func everyListAnOlderKitWroteIsStillReadWithEveryTaskAndMark() throws {
        let a = try read(SampleLists.v113)
        #expect(a.items.map(\.id) == ["made-up-1", "made-up-2"] && a.count == 2 && a.removed == ["made-up-9"])
        #expect(a.items[0].project == "Samples" && a.items[0].folders == ["Made-up"] && a.items[0].tags == ["sample"] && a.items[1].tagged)
        #expect(a.items[0].due == nil && a.items[0].movedAt == nil && a.moved.isEmpty, "a 1.13 list moves nothing")
        let b = try read(SampleLists.v114)
        #expect(b.items.map(\.id) == ["made-up-1", "made-up-2"] && b.removed == ["made-up-9"])
        #expect(b.items[0].due == day("2026-12-28T17:00:00-07:00") && b.items[0].start == day("2026-12-26T08:00:00-07:00") && b.items[0].minutes == 45)
        #expect(b.items[0].movedAt == nil && b.items[1].due == nil)
        let c = try read(SampleLists.v115), t = try #require(c.items.first)
        #expect(t.movedAt == day("2026-12-29T09:59:00-07:00") && t.planned == day("2027-01-02T09:00:00-07:00") && t.due == day("2027-01-04T17:00:00-07:00"))
        #expect(t.note == "A made-up note.\nSecond line." && t.links == ["https://example.com/sample"] && t.flagged == true && t.priority == 2 && t.priorityFrom == "title")
        #expect(c.moved.map(\.id) == ["made-up-3"] && c.nowIn["made-up-8"] == "T")
    }

    /// Old and new both ways: a list with words this reader does not know yet is read, the task whole in every part it knows, with its
    /// press, its moved ids and its marks. Nothing unknown stops the read or drops a task.
    @Test func aListWithWordsThisReaderDoesNotKnowStillGivesEveryTaskWhole() throws {
        let l = try read(SampleLists.v116planned), t = try #require(l.items.first)
        #expect(l.items.count == 1 && t.id == "made-up-1" && t.movedAt == day("2027-01-08T09:59:00-07:00"))
        #expect(t.due == day("2027-01-11T17:00:00-07:00") && t.start == day("2027-01-09T08:00:00-07:00") && t.planned == day("2027-01-10T09:00:00-07:00"))
        #expect(t.note == "A made-up note." && t.links == ["https://example.com/sample"] && t.flagged == true && t.priority == 2 && t.repeats == "FREQ=WEEKLY" && t.minutes == 45)
        // The words written so far (H17, H19, H20) are read whole: a sample with a word this kit can't read would prove nothing.
        #expect(t.unread.isEmpty && t.whole)
        #expect(t.repeatFrom == .done && t.repeatAnchor == .due && t.repeatCatchUp == true)
        #expect(t.steps?.map(\.id) == ["made-up-1c", "made-up-1a"] && t.allStepIds == ["made-up-1c", "made-up-1b", "made-up-1a"] && t.inOrder == true)
        #expect(t.reminders == [.init(minutesFromDue: -30)] && t.floating == true && t.doneWithSteps == false)
        #expect(t.added == day("2026-11-02T08:15:00-07:00") && t.changed == day("2027-01-07T21:40:00-07:00"))
        #expect(l.moved.map(\.id) == ["made-up-3"], "a moved id with a word it does not know is still the only copy's protection")
        // The press is in this list, so its own Wrong App mark for another task still counts and nothing else is dropped.
        #expect(l.removed == ["made-up-9"] && !l.drops("made-up-1", movedAt: t.movedAt))
    }

    /// The samples are made up and fixed: each parses as JSON, names its format, and holds nothing but made-up ids.
    @Test func theSampleListsAreMadeUpAndWellFormed() throws {
        for s in SampleLists.all {
            let j = try #require((try? JSONSerialization.jsonObject(with: Data(s.text.utf8))) as? [String: Any], "\(s.version) is not JSON")
            #expect(j["format"] as? String == "omnifocus-handoff-v1", "\(s.version)")
            for i in j["items"] as? [[String: Any]] ?? [] { #expect((i["id"] as? String ?? "").hasPrefix("made-up-"), "\(s.version)") }
        }
    }
}
