import Foundation
import PriorityKit
import ForemostTwoWay
import Testing

/// H25 and H26, kit 1.16: the acceptance tests of the OmniFocus handoff the user sent on Dec 30 2026 ("every app that imports OmniFocus actions to
/// support the same baseline fields ... including Defer, Planned, and Due as separate dates"), as far as the kit is concerned. Made-up tasks only.
@Suite struct FullRecordTests {
    typealias Item = PriorityKit.HandOffItem
    typealias Record = PriorityKit.HandOffRecord
    func item(_ json: String) throws -> Item { try PriorityKit.decoder().decode(Item.self, from: Data(json.utf8)) }
    func again(_ i: Item) throws -> Item {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        return try PriorityKit.decoder().decode(Item.self, from: e.encode(i))
    }
    func list(_ items: [Item]) -> PriorityKit.HandOffList { PriorityKit.HandOffList(written: Date(timeIntervalSince1970: 1_900_000_000), items: items) }
    func day(_ s: String) -> Date { ISO8601DateFormatter().date(from: s) ?? .distantPast }
    func say(_ i: Item) -> [String: String] {
        Dictionary(i.details { ISO8601DateFormatter().string(from: $0) }.map { ($0.word, $0.text) }, uniquingKeysWith: { a, _ in a })
    }
    /// A task whose three dates differ, one of them and the flag from the group around it.
    static let grouped = #"{"id":"made-up-1","name":"One","start":"2027-01-04T15:00:00Z","planned":"2027-01-05T15:00:00Z","due":"2027-01-08T23:00:00Z","flagged":true,"#
        + #""own":{"start":"2027-01-04T15:00:00Z","planned":"2027-01-05T15:00:00Z","flagged":false}}"#

    @Test func H25_deferPlannedAndDueAreThreeDatesAndHisOwnStandApartFromInheritedOnes() throws {
        let i = try item(Self.grouped)
        #expect(i.start == day("2027-01-04T15:00:00Z") && i.planned == day("2027-01-05T15:00:00Z") && i.due == day("2027-01-08T23:00:00Z"))
        #expect(i.own?.start == i.start && i.own?.planned == i.planned && i.own?.due == nil && i.flagged == true && i.own?.flagged == false)
        #expect(try again(i) == i && i.unread.isEmpty)
        #expect(try item(#"{"id":"made-up-1","name":"One","due":"2027-01-08T23:00:00Z"}"#).own == nil, "an older sender said nothing about whose it is")
    }
    /// His own date and an earlier one from the group are both there: what counts is the earlier, his own is not lost.
    @Test func H25_hisOwnDueDateIsKeptWhenTheGroupsComesFirst() throws {
        let i = try item(#"{"id":"made-up-1","name":"One","due":"2027-01-05T23:00:00Z","own":{"due":"2027-01-08T23:00:00Z"}}"#)
        #expect(i.due == day("2027-01-05T23:00:00Z") && i.own?.due == day("2027-01-08T23:00:00Z"))
    }
    @Test func H25_aFieldThisOmniFocusDoesNotHaveIsNotAnEmptyOne() throws {
        let without = try item(#"{"id":"made-up-1","name":"One","movedAt":"2027-01-08T16:59:00Z","notGiven":{"planned":"unsupported"}}"#)
        let empty = try item(#"{"id":"made-up-1","name":"One","movedAt":"2027-01-08T16:59:00Z"}"#)
        #expect(without.notGiven == ["planned": "unsupported"] && empty.notGiven.isEmpty)
        #expect(without.whole && empty.whole, "neither loses anything")
        #expect(say(without)["planned"] != say(empty)["planned"] && say(empty)["planned"] == "None")
        #expect(try again(without) == without)
    }
    @Test(arguments: ["failed", "leftOut", "a reason of a later kit"]) func H25_aFieldThatCouldNotBeHadMakesTheTaskNotWhole(_ why: String) throws {
        let i = try item(#"{"id":"made-up-1","name":"One","movedAt":"2027-01-08T16:59:00Z","notGiven":{"planned":"\#(why)"}}"#)
        #expect(!i.whole && i.unread == ["planned"] && PriorityKit.Taken(i).movedAt == nil, "its press is not answered, so it stays in OmniFocus")
        #expect(say(i)["planned"] != "None")
        let outer = try item(#"{"id":"made-up-0","name":"Outer","steps":[{"id":"made-up-1","name":"One","notGiven":{"note":"\#(why)"}}]}"#)
        #expect(outer.unread == ["steps"], "nor is a task whole with such a step")
    }
    @Test func H25_twoTagsWithOneNameAreToldApart() throws {
        let i = try item(#"{"id":"made-up-1","name":"One","tags":["Calls","Calls"],"tagRefs":[{"id":"t1","name":"Calls","path":["Home"]},{"id":"t2","name":"Calls","path":["Work"]}]}"#)
        #expect(i.tagRefs?.map(\.id) == ["t1", "t2"] && i.tags == ["Calls", "Calls"] && say(i)["tags"] == "Home : Calls, Work : Calls")
        #expect(try again(i) == i)
    }
    @Test func H25_anInboxTaskSaysWhereItIsMeantToGo() throws {
        let i = try item(#"{"id":"made-up-1","name":"One","inbox":true,"tentative":{"id":"p1","name":"Samples","kind":"project"},"projectId":null}"#)
        #expect(i.inbox == true && i.tentative == .init(id: "p1", name: "Samples", kind: "project") && i.project.isEmpty && say(i)["tentative"] == "Samples")
        #expect(try again(i) == i)
    }
    @Test func H25_remindersKeepWhenTheyRingNextAndThatOneIsSnoozed() throws {
        let i = try item(#"{"id":"made-up-1","name":"One","reminders":[{"at":"2027-01-04T15:00:00Z","next":"2027-01-04T15:10:00Z","snoozed":true,"floating":true,"laterWord":1}]}"#)
        let r = try #require(i.reminders?.first)
        #expect(r.next == day("2027-01-04T15:10:00Z") && r.snoozed == true && r.floating == true && r.extra == ["laterWord": .int(1)] && i.unread.isEmpty)
        #expect(try again(i) == i)
    }
    /// OmniFocus's unit is not proven, so such a reminder is kept and shown, never rung, and the task stays where it rings.
    @Test func H25_aReminderCountedInAnUnprovenUnitIsKeptAndTheTaskIsNotWhole() throws {
        let i = try item(#"{"id":"made-up-1","name":"One","movedAt":"2027-01-08T16:59:00Z","reminders":[{"offset":-30,"offsetFrom":"due"}]}"#)
        #expect(i.reminders == [.init(offset: -30, offsetFrom: "due")] && i.unread == ["reminders"] && !i.whole)
        #expect(say(i)["reminders"] == "Counted from its due date", "no number is shown as minutes")
        #expect(try again(i) == i)
    }
    @Test func H25_aRepeatBasedOnThePlannedDayAndAnOldOneAreKeptAsOmniFocusSaysThem() throws {
        for s in [#"{"schedule":"Regularly","from":"PlannedDate","catchUp":true}"#, #"{"method":"DueDate"}"#] {
            let i = try item(#"{"id":"made-up-1","name":"One","repeats":"FREQ=WEEKLY","repeatFrom":"dates","repeatAnchor":"planned","repeatSource":\#(s)}"#)
            #expect(i.repeatAnchor == .planned && i.repeatSource?.isEmpty == false && i.unread.isEmpty)
            #expect(try again(i) == i)
        }
    }
    @Test func H25_namesOfFilesComeAlongAndLinkedOnesStandApart() throws {
        let i = try item(#"{"id":"made-up-1","name":"One","attachment":true,"files":[{"name":"made-up.pdf","kind":"file","bytes":12,"sha256":"00"}],"linkedFiles":["file:///made-up.txt"]}"#)
        #expect(i.files?.first?.name == "made-up.pdf" && i.files?.first?.extra == ["sha256": .text("00")] && i.linkedFiles == ["file:///made-up.txt"] && i.attachment == true)
        #expect(try again(i) == i && say(i)["files"] == "made-up.pdf")
    }

    @Test func H23_aWordOfALaterKitInsideAPartIsKeptToo() throws {
        let i = try item(#"{"id":"made-up-1","name":"One","own":{"later":1},"tagRefs":[{"id":"t1","name":"Calls","later":2}],"tentative":{"name":"Samples","later":3}}"#)
        let back = try again(i)
        #expect(back == i && back.own?.extra == ["later": .int(1)] && back.tagRefs?.first?.extra == ["later": .int(2)] && back.tentative?.extra == ["later": .int(3)])
    }
    func read(_ text: String) throws -> PriorityKit.HandOffList {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("full-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: root) }
        let f = root.appendingPathComponent("Mac A/Task Manager/For S.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try Data(text.utf8).write(to: f)
        let list = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true })
        return try #require(list, "the list was refused")
    }
    @Test func H25_aPartialListSaysSoAndTakesNoTaskOffTheList() throws {
        let head = #"{"format":"omnifocus-handoff-v1","app":"S","written":"2027-01-08T10:00:00Z","source":{"omniFocus":"4.10.3"},"items":[{"id":"made-up-2","name":"Two"}]"#
        let part = try read(head + #","partial":true}"#), all = try read(head + "}")
        #expect(part.partial && !all.partial && part.source == ["omniFocus": .text("4.10.3")])
        let saved = [Record(try item(#"{"id":"made-up-1","name":"One"}"#), own: ["Sample": ["a": .int(1)]])]
        #expect(Record.refresh(saved, with: part).map(\.listed) == [true, true], "missing from a partial list means nothing")
        #expect(Record.refresh(saved, with: all).map(\.listed) == [false, true])
    }
    @Test func H25_aFieldThatFailsThisTimeKeepsItsLastValueAndSaysSo() throws {
        let was = try item(#"{"id":"made-up-1","name":"One","planned":"2027-01-05T15:00:00Z","own":{"planned":"2027-01-05T15:00:00Z"}}"#)
        let now = try item(#"{"id":"made-up-1","name":"New name","own":{},"notGiven":{"planned":"failed","own.planned":"failed"}}"#)
        let r = Record.refresh([Record(was)], with: list([now]))[0].item
        #expect(r.name == "New name" && r.planned == was.planned && r.own?.planned == was.planned && r.unread == ["own.planned", "planned"] && r.movedAt == nil)
        #expect(say(r)["planned"]?.contains("last known") == true)
        let gone = try item(#"{"id":"made-up-1","name":"New name"}"#)
        #expect(Record.refresh([Record(was)], with: list([gone]))[0].item.planned == nil, "one he cleared is cleared")
    }
    /// Renamed, moved to another project, its group's deadline changed, and a repeat rolled on: one record, by its id.
    @Test func H25_aTaskRenamedMovedAndRolledOnStaysOneRecord() throws {
        let was = Record(try item(Self.grouped), own: ["Sample": ["a": .int(1)]])
        let now = try item(#"{"id":"made-up-1","name":"Renamed","project":"Elsewhere","due":"2027-02-08T23:00:00Z","repeats":"FREQ=MONTHLY","own":{}}"#)
        let r = Record.refresh([was], with: list([now]))
        #expect(r.count == 1 && r[0].item == now && r[0].own == was.own && r[0].item.start == nil)
    }

    @Test func H26_theDetailsNameEveryPartOfHisListAndSayNoneWhenEmpty() throws {
        let rows = try item(#"{"id":"made-up-1","name":"One"}"#).details { _ in "a day" }
        let labels = Set(rows.map(\.label))
        #expect(Set(["Title", "Project", "Tags", "Defer", "Planned", "Due", "Repeat", "Duration", "Status", "Flag", "Notifications", "Completed", "Dropped", "Added",
                     "Changed", "Note", "Attachments", "Subactions"]).subtracting(labels).isEmpty)
        #expect(Set(rows.map(\.word)).count == rows.count && rows.allSatisfy { !$0.text.isEmpty } && rows.first { $0.word == "due" }?.text == "None")
    }
    @Test func H26_theDetailsSayWhichDateComesFromTheGroup() throws {
        let s = say(try item(Self.grouped))
        #expect(s["due"] == "2027-01-08T23:00:00Z (from its project or group)" && s["planned"] == "2027-01-05T15:00:00Z" && s["flagged"] == "Yes (from its project or group)")
        #expect(say(try item(#"{"id":"made-up-1","name":"One","minutes":0,"laterWord":1}"#))["minutes"] == "0 minutes")
    }
}
