import Foundation
@testable import ForemostTwoWay
import PriorityKit
@testable import TaskIntake
import Testing

/// What SDK 1.16 added to a task: its parts are saved, answered for and brought up to date like the first ones (the user, Dec 29 2026: "I don't
/// wanna lose any data that comes from OmniFocus").
@Suite struct EveryPartTests {
    func read(_ more: String, press: Double) throws -> Item {
        try PriorityKit.decoder().decode(Item.self, from: Data(#"{"id": "a", "name": "A", "movedAt": "\#(ISO8601DateFormatter().string(from: t(press)))", \#(more)}"#.utf8))
    }
    func saved(_ b: IntakeBook) throws -> IntakeRecord? { try JSONDecoder().decode(IntakeBook.self, from: JSONEncoder().encode(b)).record("a") }

    /// Plant: OFP_PLANT_INTAKE_NEWPARTSLOST=1.
    @Test func everyPartIsSavedAndReadBack() throws {
        for f in PriorityKit.HandOffField.allCases { check(whole("a", pressed: t(1)).parts.contains(f.rawValue), "the made-up task has every part an app can keep: \(f.rawValue)") }
        let i = whole("a", pressed: t(1)), r = try saved(IntakeBook().after(list([i], at: t(2))))
        check(same(r?.item, i) && r?.unreadable.isEmpty == true, "the same, down to the last letter")
    }
    /// H20: a task with steps is cleared only when each is named. Plant: OFP_PLANT_INTAKE_NOSTEPNAMES=1.
    @Test func theReceiptNamesEveryStepThatIsHeld() {
        let l = list([whole("a", pressed: t(1))], at: t(2))
        check(IntakeReceipt(IntakeBook().after(l), list: l, shows: allFields).taken.first?.steps == ["a s1"], "the step is named")
    }
    /// A due date taken away there before a second press goes here too, when the sender says it tells everything. Plant: OFP_PLANT_INTAKE_STALEPARTS=1.
    @Test func aPartTakenAwayThereGoesWithTheNextPress() throws {
        let first = try read(#""due": "2027-01-05T17:00:00Z", "note": "n", "repeats": "FREQ=DAILY", "repeatFrom": "done", "own": {"due": "2027-01-05T17:00:00Z"}, "laterWord": 1"#, press: 1), book = IntakeBook().after(list([first], at: t(2)))
        let full = book.after(list([try read(#""note": "n", "own": {}"#, press: 3)], at: t(4))).record("a")
        check(full?.item.due == nil && full?.item.repeats == nil && full?.item.repeatFrom == nil && full?.item.note == "n" && full?.item.extra["laterWord"] == .int(1) && full?.item.movedAt == t(3), "the date and the repeat are gone, the rest is here")
        let l = list([], at: t(5), moved: ["a"]); check(IntakeReceipt(IntakeBook(records: [full].compactMap { $0 }), list: l, shows: allFields).keeps == allFields, "and nothing counts as lost")
        // An older sender does not say what it leaves out.
        check(book.after(list([try read(#""note": "n""#, press: 3)], at: t(4))).record("a")?.item.due != nil, "it stays")
        // A date the user set here stays as well.
        var mine = book; mine.edit("a") { $0.due = t(9) }
        check(mine.after(list([try read(#""note": "n", "own": {}"#, press: 3)], at: t(4))).record("a")?.item.due == t(9), "theirs stays")
    }
    /// A raw value that could not be read is kept, is never taken for a good one after a restart, and gives way to what the user sets or a list brings.
    @Test func aRawValueIsKeptAndGivesWay() throws {
        let bad = try read(#""due": 5, "steps": [{"id": "s", "name": "S", "due": 7}], "minutes": 0"#, press: 1); var book = IntakeBook().after(list([bad], at: t(2)))
        let r = try saved(book)
        check(r?.unreadable == ["due", "steps"] && r?.item.due == nil && r?.item.extra["due"] == .int(5) && r?.item.steps?.first?.extra["due"] == .int(7) && r?.item.minutesAsSet == 0, "still unread, and still there")
        book.edit("a") { $0.due = t(9) }
        let mine = try saved(book); check(mine?.item.due == t(9) && mine?.item.extra["due"] == nil && mine?.unreadable == ["steps"] && mine?.editedHere == ["due"], "what the user sets is good")
        let good = try read(#""due": "2027-01-05T17:00:00Z", "steps": [{"id": "s", "name": "S"}]"#, press: 3), after = try saved(IntakeBook().after(list([bad], at: t(2))).after(list([good], at: t(4))))
        check(after?.unreadable.isEmpty == true && after?.item.due == good.due && after?.item.extra["due"] == nil && after?.item.steps == good.steps, "and so is what a newer list brings")
    }
    /// One OmniFocus could not give, and a reminder whose unit nobody knows, are not whole; a good value held here is not lost to them.
    @Test func whatTheSenderCouldNotGiveNeverReplacesAGoodPart() throws {
        let book = IntakeBook().after(list([try read(#""note": "good", "reminders": [{"minutesFromDue": -5}]"#, press: 1)], at: t(2)))
        let r = book.after(list([try read(#""notGiven": {"note": "failed"}, "own": {}, "reminders": [{"offset": 5, "offsetFrom": "due"}]"#, press: 3)], at: t(4))).record("a")
        check(r?.item.note == "good" && r?.item.reminders == [.init(minutesFromDue: -5)] && r?.unreadable == ["note", "reminders"], "both are kept, and the press is not answered")
    }
    @Test func aDateSetHereIsItsOwnNotItsProjects() throws {
        var book = IntakeBook().after(list([try read(#""due": "2027-01-05T17:00:00Z", "own": {}"#, press: 1)], at: t(2))); book.edit("a") { $0.due = t(9) }
        check(book.record("a")?.item.own?.due == t(9), "set on the task itself")
    }
}
