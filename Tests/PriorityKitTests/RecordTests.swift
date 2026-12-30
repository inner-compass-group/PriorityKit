import Foundation
import PriorityKit
import ForemostTwoWay
import Testing

/// H23 and H24, kit 1.16. the user, Dec 30 2026: every app that takes OmniFocus actions keeps the full record and can "add its own fields".
/// Made-up tasks only.
@Suite struct RecordTests {
    typealias Item = PriorityKit.HandOffItem
    typealias Record = PriorityKit.HandOffRecord
    func item(_ json: String) throws -> Item {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode(Item.self, from: Data(json.utf8))
    }
    func again(_ i: Item) throws -> Item {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode(Item.self, from: e.encode(i))
    }
    func list(_ items: [Item]) -> PriorityKit.HandOffList { PriorityKit.HandOffList(written: Date(timeIntervalSince1970: 1_900_000_000), items: items) }

    @Test func H23_aWordThisKitDoesNotKnowIsKept() throws {
        let i = try item(#"{"id":"made-up-1","name":"One","laterWord":{"a":[1,2.5,null,"x",true]}}"#)
        #expect(i.extra == ["laterWord": .object(["a": .list([.int(1), .number(2.5), .null, .text("x"), .bool(true)])])] && i.unread.isEmpty)
    }
    @Test func H23_aWordThisKitDoesNotKnowIsWrittenBackAsItCame() throws {
        let i = try item(#"{"id":"made-up-1","name":"One","laterWord":{"a":[1,2.5,null,"x",true]},"steps":[{"id":"made-up-2","name":"Two","laterToo":7}]}"#)
        let back = try again(i)
        #expect(back == i && back.extra["laterWord"] != nil && back.steps?.first?.extra == ["laterToo": .int(7)])
    }
    @Test func H23_aWordThatCantBeReadKeepsItsRawValueAndStaysUnread() throws {
        let i = try item(#"{"id":"made-up-1","name":"One","due":"some day","priority":9,"tagged":"maybe"}"#)
        #expect(i.extra == ["due": .text("some day"), "priority": .int(9), "tagged": .text("maybe")])
        let back = try again(i)
        #expect(back == i && back.unread == ["due", "priority", "tagged"], "saved and read again, it is still not whole")
    }
    /// Zero minutes is what OmniFocus has, and still no estimate to plan with.
    @Test func H23_zeroMinutesIsKeptAsSetAndIsNoEstimate() throws {
        let i = try item(#"{"id":"made-up-1","name":"One","minutes":0}"#), back = try again(i)
        #expect(i.minutes == nil && i.minutesAsSet == 0 && i.unread.isEmpty && back.minutes == nil && back.minutesAsSet == 0)
        #expect(try item(#"{"id":"made-up-1","name":"One","minutes":45}"#).minutesAsSet == 45)
        #expect(try item(#"{"id":"made-up-1","name":"One"}"#).minutesAsSet == nil, "none set is not zero")
    }
    /// Every word a full task has comes back the same after a save, words of other alphabets and line breaks too.
    @Test func H23_aFullTaskSavedAndReadAgainIsTheSame() throws {
        let sample = try #require((try? JSONSerialization.jsonObject(with: Data(SampleLists.v116planned.utf8))) as? [String: Any])
        let first = try #require((sample["items"] as? [[String: Any]])?.first)
        var full = first; full["note"] = "Line one\nLine two \u{e9} \u{65e5}\u{672c} \u{1f3b5}"
        let data = try JSONSerialization.data(withJSONObject: full)
        let i = try item(String(decoding: data, as: UTF8.self)), back = try again(i)
        #expect(back == i && back.note == "Line one\nLine two \u{e9} \u{65e5}\u{672c} \u{1f3b5}")
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        let out = try #require(try JSONSerialization.jsonObject(with: e.encode(i)) as? [String: Any])
        #expect(Set(first.keys).subtracting(out.keys).isEmpty, "a word of the file is gone after a save")
    }

    @Test func H24_aRefreshBringsTheNewWordsAndKeepsTheAppsOwnFields() throws {
        let own: [String: [String: PriorityKit.JSONValue]] = ["Sample": ["color": .text("blue"), "stars": .int(3)]]
        let saved = [Record(try item(#"{"id":"made-up-1","name":"Old name","project":"Samples"}"#), own: own)]
        let new = Record.refresh(saved, with: list([try item(#"{"id":"made-up-1","name":"New name","project":"Other"}"#), try item(#"{"id":"made-up-2","name":"Two"}"#)]))
        #expect(new.map(\.item.id) == ["made-up-1", "made-up-2"] && new[0].item.name == "New name" && new[0].item.project == "Other")
        #expect(new[0].own == own && new[1].own.isEmpty)
        #expect(Record.refresh(new, with: list(new.map(\.item))) == new, "the same list again changes nothing and doubles nothing")
    }
    @Test func H24_aListWithoutATaskNeverRemovesItsRecord() throws {
        let saved = [Record(try item(#"{"id":"made-up-1","name":"One"}"#)), Record(try item(#"{"id":"made-up-2","name":"Two"}"#))]
        let new = Record.refresh(saved, with: list([saved[1].item]))
        #expect(new.map(\.item.id) == ["made-up-1", "made-up-2"] && new.map(\.listed) == [false, true])
        #expect(Record.refresh(new, with: list(saved.map(\.item))).map(\.listed) == [true, true], "back in the list, back as before")
    }
    @Test func H24_aListThatCouldNotBeReadChangesNothing() throws {
        let saved = [Record(try item(#"{"id":"made-up-1","name":"One"}"#), own: ["Sample": ["a": .int(1)]])]
        #expect(Record.refresh(saved, with: nil) == saved)
    }
    @Test func H24_aTaskMovedWholeIsNotReplacedByAnOlderPress() throws {
        let whole = try item(#"{"id":"made-up-1","name":"One","note":"Made-up note","movedAt":"2027-01-08T16:59:00Z"}"#)
        for older in [#"{"id":"made-up-1","name":"One"}"#, #"{"id":"made-up-1","name":"One","movedAt":"2027-01-07T16:59:00Z"}"#] {
            #expect(Record.refresh([Record(whole)], with: list([try item(older)]))[0].item == whole)
        }
        let newer = try item(#"{"id":"made-up-1","name":"One","note":"Changed","movedAt":"2027-01-09T16:59:00Z"}"#)
        #expect(Record.refresh([Record(whole)], with: list([newer]))[0].item == newer)
    }
}
