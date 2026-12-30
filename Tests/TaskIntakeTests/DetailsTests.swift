import Foundation
import PriorityKit
@testable import TaskIntake
import Testing

@Suite struct DetailsTests {
    let utah = TimeZone(identifier: "America/Denver")!
    @Test func everyPartHasARowAndAMissingOneHasNone() {
        var r = IntakeRecord(item: whole("a", pressed: t(1)), takenAt: t(2), savedAt: t(3), finishedAt: t(4), ownID: "own", ownLink: URL(string: "sampleapp://item/1"), onlyCopy: true, leftListAt: t(5), extras: ["place": "Row 3"], later: ["mood": .text("calm")])
        let rows = IntakeDetails(r, locale: Locale(identifier: "en_US"), timeZone: utah).rows, fields = rows.map(\.field)
        check(Set(fields).isSuperset(of: whole("a", pressed: t(1)).parts.map { ["folders": "project", "attachment": "files", "repeatHow": "repeats"][$0] ?? $0 } + ["priorityFrom", "movedAt"]) && fields.count == Set(fields).count, "each part of the task once")
        check(Set(fields).isSuperset(of: ["takenAt", "savedAt", "finishedAt", "ownID", "ownLink", "onlyCopy", "leftListAt", "extras.place", "later.mood"]) && !rows.contains { $0.label.isEmpty || $0.text.isEmpty }, "and each field of the record")
        r = IntakeRecord(item: title("a"), takenAt: t(2))
        check(IntakeDetails(r, locale: Locale(identifier: "en_US"), timeZone: utah).rows.map(\.field) == ["name", "takenAt"], "a title only task has only those")
        r.unreadable = ["note", "shape"]
        let bad = IntakeDetails(r, locale: Locale(identifier: "en_US"), timeZone: utah).rows.filter(\.isUnreadable)
        check(bad.map(\.field) == ["note", "shape"] && bad.allSatisfy { $0.text == IntakeDetails.couldNotRead }, "one named as unreadable has a row that says so")
    }
    /// The exact words come from the system, so this looks only for the parts that are the same everywhere.
    @Test func datesFollowTheLocaleAndTimeZonePassedIn() {
        var i = title("a"); i.due = ISO8601DateFormatter().date(from: "2026-12-31T05:30:00Z"); let r = IntakeRecord(item: i, takenAt: t(1))
        func due(_ l: String, _ z: String) -> String { IntakeDetails(r, locale: Locale(identifier: l), timeZone: TimeZone(identifier: z) ?? .gmt).rows.first { $0.field == "due" }?.text ?? "" }
        let us = due("en_US", "America/Denver"), india = due("en_US", "Asia/Kolkata"), german = due("de_DE", "Europe/Berlin"), thai = due("th_TH", "Asia/Bangkok")
        check(us.contains("Wednesday") && us.contains("December 30, 2026") && us.contains("10:30"), "Utah: the evening before")
        check(india.contains("Thursday") && india.contains("December 31, 2026") && india.contains("11:00"), "India: the next morning")
        check(german.contains("Dezember") && german.contains("6:30") && !german.contains("AM"), "German words and a 24 hour clock")
        check(thai.contains("2569"), "the year of the Thai calendar")
    }
}
