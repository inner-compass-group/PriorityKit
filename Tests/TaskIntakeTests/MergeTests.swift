import Foundation
@testable import ForemostTwoWay
import PriorityKit
@testable import TaskIntake
import Testing

/// One test for each rule of merging a list into the book. In memory only: no disk, no clock.
@Suite struct MergeTests {
    /// Plant: OFP_PLANT_INTAKE_NOLISTCLEARS=1.
    @Test func noListChangesNothingAtAll() {
        let book = IntakeBook().after(list([title("a"), whole("b", pressed: t(1))], at: t(2)))
        let out = IntakeMerge.merge(nil, into: book, now: t(3))
        check(book.records.count == 2 && out.book.matches(book) && out.news.isEmpty, "no list says nothing about any task (H10)")
    }

    /// Plant: OFP_PLANT_INTAKE_TAKESTWICE=1.
    @Test func eachIdIsTakenOnceAndNeverAfterItWasGivenBackOrRefused() throws {
        var book = IntakeBook().after(list([title("a"), title("a"), title("b")], at: t(1)))
        book = book.after(list([title("a"), title("b")], at: t(2)))
        check(book.records.map(\.id) == ["a", "b"], "taken once, whatever the list repeats")
        book.made("a", ownID: "own", extras: ["mark": "mine"])
        try book.giveBack("a", why: "not mine", at: t(3))
        let refusing = IntakeMerge.merge(list([title("a"), title("b"), title("c")], at: t(4)), into: book, now: t(4), refuse: { $0.id == "c" ? "not for this app" : nil })
        book = refusing.book
        check(refusing.refused == 1 && book.refused.map(\.id) == ["c"] && book.refused.first?.why == "not for this app", "refused, with why (H1)")
        book = book.after(list([title("a"), title("b"), title("c")], at: t(5)))
        check(book.records.map(\.id) == ["b"], "given back or refused is not taken again")
        // Move was pressed before the give back: still not taken. After it: taken, whole, with the app's own fields as they were.
        book = book.after(list([whole("a", pressed: t(2)), title("b"), title("c")], at: t(6)))
        check(book.records.map(\.id) == ["b"], "a press from before the give back does not bring it back")
        book = book.after(list([whole("a", pressed: t(7)), title("b"), whole("c", pressed: t(7))], at: t(8)))
        check(book.records.map(\.id) == ["b", "a", "c"] && book.givenBack.isEmpty && book.refused.isEmpty, "Move pressed after that takes it")
        check(book.record("a")?.extras == ["mark": "mine"] && book.record("a")?.ownID == "own", "its extras are not lost on the way")
        check(same(book.record("a")?.item, whole("a", pressed: t(7))), "and it is whole")
    }

    /// Plant: OFP_PLANT_INTAKE_OLDPRESS=1.
    @Test func aNewerPressBringsNewerPartsAndAnOlderOneNever() {
        var book = IntakeBook().after(list([title("a")], at: t(1)))
        book = book.after(list([whole("a", pressed: t(2), note: "first")], at: t(3)))
        check(same(book.record("a")?.item, whole("a", pressed: t(2), note: "first")) && book.records.count == 1, "the first press saves every part, in the same copy")
        let first = book.record("a")?.savedAt
        book = book.after(list([whole("a", pressed: t(4), note: "second")], at: t(5)))
        check(book.record("a")?.item.note == "second" && book.record("a")?.item.movedAt == t(4), "a newer press brings newer parts")
        check((book.record("a")?.savedAt ?? .distantPast) > (first ?? .distantFuture) && book.record("a")?.takenAt == t(1).addingTimeInterval(30), "it gets a new `at` (H8), and keeps when it was first taken")
        let now = book
        for at in [t(6), t(4.5)] {  // in a newer list from another device, and in an older list that arrives late
            book = now.after(list([whole("a", pressed: t(2), note: "first")], at: at), now: t(7))
            check(same(book.record("a")?.item, whole("a", pressed: t(4), note: "second")), "an older press never replaces a newer one")
        }
        // A part the newer press lacks stays. A press from a clock a day ahead loses to one that can be believed (G9).
        var short = Item(id: "a", name: "Made up new name"); short.movedAt = t(8)
        book = now.after(list([short], at: t(9)))
        check(book.record("a")?.item.name == "Made up new name" && book.record("a")?.item.note == "second", "a part that is not there never wipes one that is saved")
        book = IntakeBook().after(list([whole("a", pressed: t(1_500), note: "ahead")], at: t(10))).after(list([whole("a", pressed: t(11), note: "right")], at: t(12)))
        check(book.record("a")?.item.note == "right", "a clock a day ahead never wins")
    }

    /// Plant: OFP_PLANT_INTAKE_TITLEWIPES=1.
    @Test func aListWithOnlyTheTitleNeverWipesSavedParts() {
        let book = IntakeBook().after(list([whole("a", pressed: t(1)), whole("b", pressed: nil)], at: t(2)))
        let after = book.after(list([title("a"), title("b")], at: t(3)))
        check(same(after.record("a")?.item, whole("a", pressed: t(1))), "a moved task keeps every part")
        check(same(after.record("b")?.item, whole("b", pressed: nil)), "and so does one that was never moved")
        // A part that comes later without a new press fills the gap, so `keeps` never stays short because of an old copy.
        var dated = title("c"); let bare = after.after(list([title("c")], at: t(4))); dated.due = t(900)
        check(bare.after(list([dated], at: t(5))).record("c")?.item.due == t(900), "a missing part is filled in")
    }

    /// H8: what the user changed in the app is theirs.
    @Test func aLaterPressNeverWritesOverWhatTheUserChangedHere() {
        var book = IntakeBook().after(list([whole("a", pressed: t(1), note: "first")], at: t(2)))
        book.edit("a") { $0.note = "theirs"; $0.due = nil }
        book = book.after(list([whole("a", pressed: t(3), note: "second")], at: t(4)))
        let r = book.record("a")
        check(r?.item.note == "theirs" && r?.item.due == nil && r?.item.movedAt == t(3) && r?.editedHere == ["note", "due"], "their note and their cleared date stay, and the press is answered")
    }

    /// Plant: OFP_PLANT_INTAKE_DROPSMOVED=1.
    @Test func aWrongAppMarkRemovesOnlyWhatTheRulesAllow() {
        let start = IntakeBook().after(list([title("title"), whole("older", pressed: t(1)), whole("newer", pressed: t(5)), whole("only", pressed: t(1)), title("filed"), whole("filedMoved", pressed: t(1))], at: t(6)))
            .after(list([title("title"), whole("older", pressed: t(1)), whole("newer", pressed: t(5)), title("filed"), whole("filedMoved", pressed: t(1))], at: t(7), moved: ["only"]))
        check(start.records.count == 6 && start.record("only")?.onlyCopy == true, "the start is right")
        let marks = Dictionary(uniqueKeysWithValues: ["title", "older", "newer", "only", "filed", "filedMoved"].map { ($0, t(3)) })
        let out = IntakeMerge.merge(list([], at: t(8), removed: marks, nowIn: ["filed": "Other App", "filedMoved": "Other App"]), into: start, now: t(9))
        check(out.book.records.map(\.id) == ["older", "newer", "only", "filedMoved"], "a mark takes a task known by its title; one moved here never goes on a mark that does not say which device took the press back (H15, MarksTests)")
        let told = out.news.compactMap { if case .dropped(let r, let to) = $0 { r.id + ":" + (to ?? "") } else { nil } }.sorted()
        check(told == ["filed:Other App", "title:"], "the app hears which, and where a filed one went (H14)")
        // An older list that still offers it, arriving late, does not bring it back. A newer one does.
        check(out.book.after(list([title("title")], at: t(2)), now: t(10)).record("title") == nil, "the mark holds against an older list")
        check(out.book.after(list([title("title")], at: t(11))).record("title") != nil, "a list written after the mark offers it again")
    }

    @Test func aMovedTaskIsTheOnlyCopyAndStaysWhateverAnyListSays() {
        var book = IntakeBook().after(list([whole("a", pressed: t(1)), title("b")], at: t(2)))
        let out = IntakeMerge.merge(list([title("b")], at: t(3), moved: ["a", "elsewhere"]), into: book, now: t(4)); book = out.book
        check(book.record("a")?.onlyCopy == true && book.forYourFeed.map(\.id) == ["a"], "kept, and now for the app's own feed (H10)")
        check(out.movedElsewhere == 1 && out.news.contains { if case .onlyCopy(let r) = $0 { r.id == "a" } else { false } }, "the app is told, and one this device never held is counted")
        // The list forgets the move, an old one offers the task again, a mark names it.
        for l in [list([title("b")], at: t(5)), list([title("a"), title("b")], at: t(1)), list([title("a"), title("b")], at: t(6)), list([title("b")], at: t(7), removed: ["a": t(7)]), list([], at: t(8))] {
            book = book.after(l, now: t(9)); check(same(book.record("a")?.item, whole("a", pressed: t(1))) && book.record("a")?.onlyCopy == true, "the only copy stays, whole")
        }
    }

    @Test func aTaskThatLeftTheListIsReportedAndNeverDeletedSilently() throws {
        var book = IntakeBook().after(list([title("a"), title("b"), whole("c", pressed: t(1))], at: t(2)))
        let out = IntakeMerge.merge(list([title("b")], at: t(3)), into: book, now: t(4)); book = out.book
        let left = out.news.compactMap { if case .left(let r) = $0 { r.id } else { nil } }
        check(left == ["a", "c"] && book.records.count == 3 && book.record("a")?.leftListAt == t(4), "told once, and still in the book")
        check(IntakeMerge.merge(list([title("b")], at: t(5)), into: book, now: t(6)).news.isEmpty, "not told again")
        check(book.after(list([title("a"), title("b")], at: t(7))).record("a")?.leftListAt == nil, "back on the list, it is an ordinary task again")
        // Nothing is taken to have left because of an older list, or one that does not add up.
        let whole = IntakeBook().after(list([title("a"), title("b")], at: t(10)))
        check(whole.after(list([title("b")], at: t(9)), now: t(11)).record("a")?.leftListAt == nil, "an older list says nothing about what is missing from it")
        check(IntakeMerge.merge(list([title("b")], at: t(12)), into: whole, notes: .init(addsUp: false), now: t(13)).news.isEmpty, "nor does one that holds fewer tasks than it says")
        // The app lets go of it itself, and only of that.
        try book.remove("a", at: t(8)); check(book.record("a") == nil, "the app removes it")
        #expect(throws: IntakeRefusal.stillOnTheList) { try book.remove("b", at: t(8)) }
        // The only copy goes only once it is finished here.
        var moved = book.after(list([title("b")], at: t(9), moved: ["c"]))
        #expect(throws: IntakeRefusal.onlyCopy) { try moved.remove("c", at: t(10)) }
        moved.finish("c", at: t(10)); try moved.remove("c", at: t(11)); check(moved.record("c") == nil, "done here, so it may go")
    }

    /// Plant: OFP_PLANT_INTAKE_EXTRASLOST=1.
    @Test func theAppsOwnIdAndExtraFieldsAreNeverLost() {
        var book = IntakeBook().after(list([title("a")], at: t(1)))
        book.made("a", ownID: "own-1", ownLink: URL(string: "sampleapp://item/1"), extras: ["place": "Row 3"])
        for l in [list([title("a")], at: t(2)), list([whole("a", pressed: t(3))], at: t(4)), list([whole("a", pressed: t(5), note: "again")], at: t(6)), list([], at: t(7), moved: ["a"]), list([], at: t(8))] { book = book.after(l) }
        let r = book.record("a")
        check(r?.ownID == "own-1" && r?.ownLink == URL(string: "sampleapp://item/1") && r?.extras == ["place": "Row 3"], "kept through a second press, a third, the move and after")
    }

    /// Finished here, then moved here again while open there: it is open again, or the task would be cleared as done.
    @Test func aPressAfterItWasFinishedHereOpensItAgain() {
        var book = IntakeBook().after(list([whole("a", pressed: t(1))], at: t(2))); book.finish("a", at: t(3))
        check(book.after(list([whole("a", pressed: t(1))], at: t(4))).record("a")?.finishedAt == t(3), "the same press leaves it finished")
        check(book.after(list([whole("a", pressed: t(5))], at: t(6))).record("a")?.finishedAt == nil, "a later press opens it")
    }

    /// Plant: OFP_PLANT_INTAKE_BACKAFTERMOVE=1.
    @Test func aMovedTaskCanNotBeGivenBackAndUndoBringsAllOfItBack() throws {
        var book = IntakeBook().after(list([title("a"), whole("pressed", pressed: t(1)), title("only"), title("left")], at: t(2))).after(list([title("a"), whole("pressed", pressed: t(1))], at: t(3), moved: ["only"]))
        book.made("a", ownID: "own", extras: ["mark": "mine"])
        for (id, why) in [("pressed", IntakeRefusal.moveWasPressed), ("only", .onlyCopy), ("left", .leftTheList), ("nobody", .notHeld)] {
            let before = book
            #expect(throws: why) { try book.giveBack(id, why: "not mine", at: t(4)) }
            check(book.matches(before) && !why.why.isEmpty, "refused, with a reason to show, and nothing changed")
        }
        #expect(throws: IntakeRefusal.needsAReason) { try book.giveBack("a", why: " \n", at: t(4)) }
        let was = book.record("a")
        try book.giveBack("a", why: "not mine", at: t(4)); check(book.record("a") == nil && book.givenBack.map(\.id) == ["a"], "given back")
        try book.undoGiveBack("a", at: t(5)); var now = book.record("a"); now?.savedAt = was?.savedAt ?? .distantPast
        check(now == was && book.givenBack.isEmpty, "undone: just as it was")
        #expect(throws: IntakeRefusal.alreadyHeld) { try book.undoGiveBack("a", at: t(6)) }
        #expect(throws: IntakeRefusal.notGivenBack) { try book.undoGiveBack("nobody", at: t(6)) }
    }
}
