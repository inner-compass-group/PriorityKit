import Foundation
import PriorityKit
import ForemostTwoWay
import Testing

/// H17 and H18, kit 1.16. the user, Dec 29 2026: "I don't wanna lose any data that comes from OmniFocus." Found that day by reading Omni's own
/// reference: reminders set by hand, dates that follow the time zone, and a task that finishes with its last step were read by nothing.
/// Made-up tasks only.
@Suite struct MoreOfATaskTests {
    func root() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("more-\(UUID().uuidString)") }
    func put(_ items: String, in root: URL, device: String = "Mac A", written: Date = Date().addingTimeInterval(-60)) throws -> URL {
        let f = root.appendingPathComponent(device).appendingPathComponent("Task Manager/For S.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"format":"omnifocus-handoff-v1","app":"S","written":"\#(ISO8601DateFormatter().string(from: written))","items":[\#(items)]}"#.utf8).write(to: f)
        return f
    }
    func read(_ items: String) throws -> PriorityKit.HandOffItem {
        let r = root(); defer { try? FileManager.default.removeItem(at: r) }
        _ = try put(items, in: r)
        let list = PriorityKit.readHandOff(app: "S", macs: r, isLocal: { _ in true })
        let got = try #require(list, "the list was refused")
        return try #require(got.items.first)
    }

    @Test func H17_iDontWannaLoseAnyDataThatComesFromOmniFocus_remindersTimeZoneAndFinishingWithItsSteps() throws {
        let i = try read(#"{"id":"made-up-1","name":"One","due":"2027-01-05T16:00:00Z","floating":true,"doneWithSteps":false,"#
                       + #""reminders":[{"at":"2027-01-04T15:00:00Z"},{"minutesFromDue":-30,"repeatSeconds":300}]}"#)
        let at = try #require(ISO8601DateFormatter().date(from: "2027-01-04T15:00:00Z"))
        #expect(i.reminders == [.init(at: at), .init(minutesFromDue: -30, repeatSeconds: 300)], "both reminders, in his order, as he set them")
        #expect(i.floating == true, "its dates follow the time zone he is in")
        #expect(i.doneWithSteps == false, "it does not finish by itself")
        #expect(i.unread.isEmpty)
        let plain = try read(#"{"id":"made-up-2","name":"Two"}"#)
        #expect(plain.reminders == nil && plain.floating == nil && plain.doneWithSteps == nil && plain.unread.isEmpty, "nothing is made up for a task that has none")
        #expect(Set(PriorityKit.HandOffField.allCases.map(\.rawValue)).isSuperset(of: ["reminders", "floating", "doneWithSteps"]), "an app can say it keeps each")
    }

    /// One test for each of the three words, so a fault in one names one test (asked after the Device2 run of Dec 29 2026, where the fault
    /// for the time zone was seen only through the test for reminders).
    @Test func H17_remindersHeSetByHandArrive() throws {
        let i = try read(#"{"id":"made-up-1","name":"One","reminders":[{"minutesFromDue":-30}]}"#)
        #expect(i.reminders == [.init(minutesFromDue: -30)] && i.unread.isEmpty)
    }
    @Test func H17_aDateThatFollowsHisTimeZoneArrivesAsSuch() throws {
        #expect(try read(#"{"id":"made-up-1","name":"One","floating":true}"#).floating == true)
        #expect(try read(#"{"id":"made-up-1","name":"One","floating":false}"#).floating == false)
    }
    @Test func H17_aTaskThatFinishesWithItsLastStepArrivesAsSuch() throws {
        #expect(try read(#"{"id":"made-up-1","name":"One","doneWithSteps":true}"#).doneWithSteps == true)
        #expect(try read(#"{"id":"made-up-1","name":"One","doneWithSteps":false}"#).doneWithSteps == false)
    }

    /// Half a reminder is not rung as he set it: the word is unread and the task is not whole (H16).
    @Test func aReminderThatIsNeitherOrBothIsNamedNotGuessed() throws {
        for bad in [#"[{"repeatSeconds":60}]"#, #"[{"at":"2027-01-04T15:00:00Z","minutesFromDue":-5}]"#, #"[{"at":"soon"}]"#, #""at nine""#] {
            let i = try read(#"{"id":"made-up-1","name":"One","reminders":\#(bad)}"#)
            #expect(i.reminders == nil && i.unread == ["reminders"], "\(bad)")
        }
    }

    /// The same second, different words: the stamp tells them apart, and the same words again give the same stamp.
    @Test func H18_twoListsWrittenInOneSecondAreNotTakenForOne() throws {
        let r = root(); defer { try? FileManager.default.removeItem(at: r) }
        let when = Date(timeIntervalSince1970: 1_900_000_000)
        func write(_ items: String) throws -> String {
            let f = try put(items, in: r, written: when)
            try FileManager.default.setAttributes([.modificationDate: when], ofItemAtPath: f.path)
            return PriorityKit.handOffStamp(app: "S", macs: r, isLocal: { _ in true })
        }
        let first = try write(#"{"id":"made-up-1","name":"One"}"#)
        let second = try write(#"{"id":"made-up-1","name":"One"},{"id":"made-up-2","name":"Two"}"#)
        #expect(first != second, "the second list has the same file time and one more task: it must be read")
        #expect(try write(#"{"id":"made-up-1","name":"One"},{"id":"made-up-2","name":"Two"}"#) == second, "the same words are the same stamp, so skipping is safe")
        _ = try put(#"{"id":"made-up-1","name":"One"}"#, in: r, device: "Mac B", written: when)
        #expect(PriorityKit.handOffStamp(app: "S", macs: r, isLocal: { _ in true }) != second, "another device's list changes it too")
        #expect(PriorityKit.handOffStamp(app: "S", macs: r, isLocal: { _ in true }) != PriorityKit.handOffStamp(app: "S", macs: r, isLocal: { _ in false }), "a copy not on this device yet is stamped another way")
    }
}
