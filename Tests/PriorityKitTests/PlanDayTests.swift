import Foundation
import Testing
@testable import PriorityKit

/// SDK 1.9.1: a planned day read in another zone, or as UTC, landed a day early, and an app
/// had no way to say what start or planned day it applied. Made-up items only.
@Suite struct PlanDayTests {
    static func cal(_ zone: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!; return c }

    @Test func planCarriesTheSendersDayAndReadsAsThatDayAnywhere() throws {
        let denver = Self.cal("America/Denver"), tokyo = Self.cal("Asia/Tokyo"), utc = Self.cal("UTC")
        let midnight = denver.date(from: DateComponents(year: 2026, month: 12, day: 23))!
        let c = PriorityKit.Change(kind: .plan, id: "a", date: midnight, calendar: denver)
        #expect(c.day == "2026-12-23")
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        let back = try d.decode(PriorityKit.Change.self, from: e.encode(c))
        for reader in [denver, tokyo, utc, Self.cal("Pacific/Honolulu")] {
            let day = try #require(back.plannedDay(calendar: reader))
            #expect(reader.dateComponents([.year, .month, .day], from: day) == DateComponents(year: 2026, month: 12, day: 23))
        }
    }
    @Test func olderRequestsWithoutDayStillRead() {
        var c = PriorityKit.Change(kind: .plan, id: "a", date: Date(timeIntervalSince1970: 1_800_000_000))
        c.day = nil
        #expect(c.plannedDay(calendar: Self.cal("UTC")) == Self.cal("UTC").startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000)))
        #expect(PriorityKit.Change(kind: .snooze, id: "a", date: .now).day == nil)
    }
    @Test func A9_badDaysAreCaught() throws {
        #expect(PriorityKit.day("2026-02-30") == nil)
        #expect(PriorityKit.day("2026-12-3") == nil)
        #expect(PriorityKit.day("2026-12-23") != nil)
        let file = #"{"format":"priority-action-v1","app":"X","written":"2026-12-22T10:00:00Z","count":1,"changes":[{"op":"op-1","kind":"plan","id":"a","at":"2026-12-22T10:00:00Z","date":"2026-12-23T07:00:00Z","day":"Dec 23"}]}"#
        #expect(PriorityKit.conformance(changes: Data(file.utf8)).contains { $0.hasPrefix("A9") })
    }
    /// F21: start and planned go out on each item.
    @Test func F21_feedItemsCarryStartAndPlanned() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000), planned = Date(timeIntervalSince1970: 1_800_086_400)
        let data = try PriorityKit.feed(app: "Made Up", items: [.init(id: "a", title: "Try it", priority: 2, start: start, planned: planned)])
        let item = try #require(((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["items"] as? [[String: Any]])?.first)
        #expect(item["start"] as? String == "2027-01-15T08:00:00Z")
        #expect(item["planned"] as? String == "2027-01-16T08:00:00Z")
    }
    /// F5, the user's words: "Can they all put them in s Group 1: Awareness & Action, Group 2: Bonds & Bliss, Group 3:
    /// Currency & Cognition". A, B, C and 1, 2, 3 are taken and written as AA, BB, CC; no time tag is sent (F22 was dropped).
    @Test func F5_appsPutItemsInTheThreeGroups() throws {
        let data = try PriorityKit.feed(app: "Made Up", items: [.init(id: "a", title: "A movie", priority: 3, group: "B"), .init(id: "b", title: "B", priority: 3, group: "1")])
        let items = try #require((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["items"] as? [[String: Any]])
        #expect(items.map { $0["group"] as? String } == ["BB", "AA"] && items.allSatisfy { $0["when"] == nil })
        #expect(!PriorityKit.problems([.init(id: "c", title: "C", priority: 3, group: "D")]).isEmpty)
        #expect(PriorityKit.group("c") == "CC" && PriorityKit.group("morning") == nil)
    }
}
