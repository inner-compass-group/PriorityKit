import Foundation
@testable import ForemostTwoWay
import PriorityKit
@testable import TaskIntake
import Testing

/// SDK 1.18: a repeating task that comes round again. The task manager finishes its own copy, and the next turn keeps the same id with later dates.
@Suite struct NextTurnTests {
    static let week = 10_080.0
    func turn(_ due: Double, _ more: (inout Item) -> Void = { _ in }) -> Item { var i = title("a"); i.due = t(due); i.repeats = "FREQ=WEEKLY"; more(&i); return i }
    func answer(_ b: IntakeBook, _ l: List) -> Bool? { IntakeReceipt(b, list: l, shows: allFields).taken.first { $0.id == "a" }?.done }
    /// Finished at minute 2, on the turn of day 5,000.
    func finished(_ i: Item? = nil) -> IntakeBook { var b = IntakeBook().after(list([i ?? turn(5_000)], at: t(1))); b.finish("a", at: t(2)); return b }
    func saved(_ b: IntakeBook) throws -> IntakeBook { try JSONDecoder().decode(IntakeBook.self, from: JSONEncoder().encode(b)) }

    // MARK: the fault

    /// The fault in 1.17.0, with only what 1.17.0 has: the done mark stayed on the id, so the next turn was answered as finished. Plant: OFP_PLANT_INTAKE_DONEBYID=1.
    @Test func theNextTurnOfAFinishedTaskIsOpenAndAnsweredSo() {
        func turn(_ due: Double) -> Item { var i = title("a"); i.due = t(due); i.repeats = "FREQ=WEEKLY"; return i }
        func answer(_ b: IntakeBook, _ l: List) -> Bool? { IntakeReceipt(b, list: l, shows: allFields).taken.first { $0.id == "a" }?.done }
        let first = list([turn(5_000)], at: t(1)); var book = IntakeBook().after(first)
        book.finish("a", at: t(2)); check(answer(book, first) == true, "finished here, and answered so")
        let next = list([turn(15_080)], at: t(3)); book = book.after(next)
        check(book.record("a")?.finishedAt == nil, "the next turn is open")
        check(answer(book, next) == false, "and answered \"done\": false")
        check(book.record("a")?.item.due == t(15_080), "with its own date")
    }

    /// The same through the real files of both sides, with an app that tells the book of its finished task again in every round. Found in a review of an
    /// app part built on 1.17.0. Plant: OFP_PLANT_INTAKE_DONEBYID=1.
    @Test func theNextTurnThroughRealFilesAndAnAppThatRepeatsItself() throws {
        let s = try Shared(), store = IntakeFileStore(file: s.root.appendingPathComponent("book.json")), iso = ISO8601DateFormatter()
        var finishedInTheApp: Date?, opened = 0
        func round(due: Double, written: Double) throws -> Bool? {
            try s.put(#"{"format": "omnifocus-handoff-v1", "app": "Sample App", "written": "\#(iso.string(from: t(written)))", "count": 1, "items": [{"id": "a", "name": "Made up", "repeats": "FREQ=WEEKLY", "repeatFrom": "dates", "repeatAnchor": "due", "due": "\#(iso.string(from: t(due)))"}]}"#)
            let r = IntakeRound.run(app: "Sample App", shared: s.root, receipts: try s.appFolder(), store: store, shows: allFields, now: t(written + 0.5), make: { news, book in
                for case .newerParts(let r, let changed) in news where changed.contains(IntakeNews.nextTurn) && r.finishedAt == nil { finishedInTheApp = nil; opened += 1 }
                if let at = finishedInTheApp { book.finish("a", at: at) }
            })
            check(r.stopped == nil, "the round went through")
            return try s.receipt()?.taken.first { $0.id == "a" }?.done
        }
        check(try round(due: 5_000, written: 1) == false, "taken in, open")
        finishedInTheApp = t(2)
        check(try round(due: 5_000, written: 3) == true, "finished in the app, and answered so")
        check(try round(due: 15_080, written: 4) == false, "the next turn is answered as open")
        check(try round(due: 15_080, written: 5) == false && opened == 1, "and stays so, told once")
    }

    // MARK: 1 and 2. A mark is for one turn

    @Test func theAppIsToldAndCanFinishTheNextTurnToo() throws {
        var book = finished(); book.made("a", ownID: "own", extras: ["mark": "mine"]); book.edit("a") { $0.note = "theirs"; $0.due = t(5_100) }
        let out = IntakeMerge.merge(list([turn(15_080) { $0.note = "from there"; $0.minutes = 20 }], at: t(3)), into: book, now: t(4)); book = try saved(out.book)
        let told = out.news.compactMap { if case .newerParts(let r, let c) = $0 { (r, c) } else { nil } }
        check(told.count == 1 && told.first?.1.isSuperset(of: [IntakeNews.nextTurn, "due"]) == true && told.first?.0.finishedAt == nil, "the app hears that it came round, once")
        let r = book.record("a")
        check(r?.item.due == t(15_080) && r?.item.minutes == 20 && r?.editedHere == ["note"], "the date the user set was for the turn that is over")
        check(r?.item.note == "theirs" && r?.ownID == "own" && r?.extras == ["mark": "mine"] && r?.takenAt == t(1).addingTimeInterval(30) && r?.savedAt == t(4), "what else is theirs stays, and it gets a new `at` (H8)")
        check(IntakeMerge.merge(list([turn(15_080) { $0.note = "from there"; $0.minutes = 20 }], at: t(5)), into: book, now: t(6)).news.isEmpty, "not told again")
        // An app that tells the book of every finish it knows, each time, does not finish the next turn with the old one.
        book.finish("a", at: t(2)); check(book.record("a")?.finishedAt == nil, "the old finish told again changes nothing")
        book.finish("a", at: t(7)); check(book.record("a")?.finishedAt == t(7) && book.record("a")?.finishedTurn == IntakeTurn(due: t(15_080)), "finished again, this turn")
        let same = list([turn(15_080)], at: t(8)); book = try saved(book.after(same)); check(answer(book, same) == true && book.record("a")?.stays == .sameTurn, "the same turn stays finished")
        let third = list([turn(25_160)], at: t(9)); book = book.after(third); check(answer(book, third) == false && book.record("a")?.item.due == t(25_160), "and the one after it is open")
    }

    /// Plant: OFP_PLANT_INTAKE_OLDLISTOPENS=1.
    @Test func aListWrittenBeforeTheFinishNeverOpensIt() {
        var book = IntakeBook().after(list([turn(5_000)], at: t(1))); book.finish("a", at: t(10))
        for w in [2.0, 9, 10] {
            let old = list([turn(15_080)], at: t(w)), after = book.after(old, now: t(20))
            check(after.record("a")?.finishedAt == t(10) && answer(after, old) == true && after.record("a")?.stays == .olderList, "a list from minute \(w) never opens what was finished at minute 10")
            // Whatever is read next, only one written after the finish opens it.
            check(after.after(list([turn(15_080)], at: t(3)), now: t(21)).record("a")?.finishedAt == t(10), "nor does another old one after it")
            check(after.after(list([turn(15_080)], at: t(11)), now: t(21)).record("a")?.finishedAt == nil, "one written after it does")
        }
    }
    /// A task that was moved here on another device is read from that device's list, which can be older than the newest one.
    @Test func aWholeTaskFromAnOlderListOfAnotherDeviceDoesNotOpenItEither() {
        let i = turn(5_000) { $0.movedAt = t(0.5) }; var next = i; next.due = t(15_080)
        var book = IntakeBook().after(list([i], at: t(1))); book.finish("a", at: t(10))
        var l = list([next], at: t(12)); l.pressedOn = ["a": "Device1"]; l.listWritten = ["Device1": t(9), "Device2": t(12)]
        check(book.after(l).record("a")?.finishedAt == t(10), "the task is from minute 9")
        l.listWritten["Device1"] = t(12); check(book.after(l).record("a")?.finishedAt == nil, "and now from minute 12")
    }

    /// Plant: OFP_PLANT_INTAKE_ANYDATEOPENS=1.
    @Test func aTaskThatDoesNotRepeatStaysFinishedWhateverItsDate() {
        var one = title("a"); one.due = t(5_000)
        for start in [one, title("a")] {
            var book = finished(start)
            for (n, due) in [15_080.0, 3_000, 25_000].enumerated() {
                var moved = one; moved.due = t(due); let l = list([moved], at: t(3 + Double(n))); book = book.after(l)
                check(book.record("a")?.finishedAt == t(2) && answer(book, l) == true && book.record("a")?.stays == .doesNotRepeat, "finished for good")
            }
        }
        // It repeated when it was finished here, and the list says it does not any more.
        var last = turn(15_080); last.repeats = nil
        check(finished().after(list([last], at: t(3))).record("a")?.finishedAt == t(2), "a later date with no repeat does not open it")
    }

    @Test func anEarlierDateOrNoneLeavesItAsItWasAndSaysWhy() throws {
        func after(_ i: Item, finishedOn: Item? = nil, bad: Set<String> = []) throws -> IntakeRecord? {
            var i = i; if !bad.isEmpty { i.unread = bad.sorted() }
            return try saved(IntakeMerge.merge(list([i], at: t(3)), into: finished(finishedOn), notes: .init(unreadable: ["a": bad]), now: t(4)).book).record("a")
        }
        var none = turn(0); none.due = nil; var start = none; start.start = t(9_000)
        let cases: [(IntakeRecord?, IntakeStays, String)] = [
            (try after(turn(4_000)), .earlierDate, "an earlier date"), (try after(none), .noDates, "no dates"), (try after(turn(5_000)), .sameTurn, "the same turn"),
            (try after(title("a")), .noDates, "only a title"), (try after(start), .otherDates, "no date in common"), (try after(none, bad: ["due"]), .unreadable, "a date that can't be read"),
            (try after(turn(15_080) { $0.doneAt = t(3) }), .finishedThere, "a finished copy in the list")]
        for (r, why, name) in cases {
            check(r?.finishedAt == t(2) && r?.item.due == t(5_000), "\(name): it stays finished, as it was"); check(r?.stays == why, "\(name): the reason is \(r?.stays?.rawValue ?? "none")")
            check(IntakeDetails(r!, locale: Locale(identifier: "en_US"), timeZone: .gmt).rows.first { $0.field == "stays" }?.text == why.why, "\(name): and it can be read")
        }
        check(Set(IntakeStays.allCases.map(\.why)).count == IntakeStays.allCases.count, "each reason has words of its own")
        // An open one keeps the later date, with the reason.
        let open = IntakeBook().after(list([turn(5_000)], at: t(1))).after(list([turn(4_000)], at: t(3))).record("a")
        check(open?.finishedAt == nil && open?.item.due == t(5_000) && open?.stays == .earlierDate, "an open one is left as it was too")
        // After any of them, the next turn still opens it.
        for i in [turn(4_000), none, title("a"), start] { check(finished().after(list([i], at: t(3))).after(list([turn(15_080)], at: t(5))).record("a")?.finishedAt == nil, "the next turn opens it all the same") }
    }

    /// The date the repeat moves decides, not one the user moved beside it.
    @Test func theDateTheRepeatMovesDecides() {
        func both(_ due: Double, _ planned: Double, _ a: Item.RepeatAnchor?) -> Item { turn(due) { $0.planned = t(planned); $0.repeatAnchor = a } }
        func opens(_ a: Item, _ b: Item) -> Bool { finished(a).after(list([b], at: t(3))).record("a")?.finishedAt == nil }
        check(!opens(both(5_000, 4_000, .due), both(5_000, 4_500, .due)), "only planned anew: the same turn")
        check(opens(both(5_000, 4_000, .due), both(15_080, 3_900, .due)) && opens(both(5_000, 4_000, .planned), both(5_000, 14_080, .planned)), "the date that moves is later")
        check(!opens(both(5_000, 4_000, nil), both(5_000, 4_500, nil)) && opens(both(5_000, 4_000, nil), both(15_080, 4_000, nil)), "not said: the due date first")
        // A date that comes from the project around it says nothing about the turn.
        func inherited(_ due: Double, start: Double) -> Item { turn(due) { $0.start = t(start); $0.own = { var o = Item.Own(); o.start = t(start); return o }() } }
        check(!opens(inherited(5_000, start: 1_000), inherited(9_000, start: 1_000)) && opens(inherited(5_000, start: 1_000), inherited(5_000, start: 11_080)), "its own date decides")
    }

    // MARK: 3. Dropped, undone, finished again

    @Test func aDroppedTurnIsOneTurnToo() throws {
        var book = IntakeBook().after(list([turn(5_000)], at: t(1))); book.drop("a", at: t(2)); book = try saved(book)
        let same = list([turn(5_000)], at: t(3)); book = book.after(same)
        check(book.record("a")?.droppedHere == true && book.record("a")?.finishedAt == t(2) && answer(book, same) == true, "dropped, and not open")
        check(book.after(list([turn(15_080)], at: t(1.5)), now: t(9)).record("a")?.droppedHere == true && book.after(list([turn(4_000)], at: t(4))).record("a")?.droppedHere == true, "an older list or an earlier date leaves it")
        let next = list([turn(15_080)], at: t(4)), after = book.after(next); check(after.record("a")?.droppedHere == false && answer(after, next) == false && after.record("a")?.item.due == t(15_080), "the next turn is open")
        var one = IntakeBook().after(list([title("a")], at: t(1))); one.drop("a", at: t(2)); var later = title("a"); later.due = t(9_000)
        check(one.after(list([later], at: t(3))).record("a")?.droppedHere == true, "one that does not repeat stays dropped")
    }

    @Test func finishUndoAndFinishAgain() throws {
        var book = finished(); book.reopen("a"); check(book.record("a")?.finishedAt == nil, "undone")
        book.finish("a", at: t(2)); check(book.record("a")?.finishedAt == t(2), "finished again, at the same time even")
        book.reopen("a", at: t(3)); check(book.record("a")?.finishedAt == nil, "undone at a time")
        book.finish("a", at: t(4)); book = try saved(book); check(book.record("a")?.finishedAt == t(4) && book.record("a")?.finishedTurn?.due == t(5_000), "and finished again")
        check(book.after(list([turn(15_080)], at: t(3.5)), now: t(5)).record("a")?.finishedAt == t(4), "a list from before the last finish does not open it")
        book = book.after(list([turn(15_080)], at: t(5))); check(book.record("a")?.finishedAt == nil, "the next turn does")
        // The next turn, finished and undone: it is that turn that is open, not the first one.
        book.finish("a", at: t(6)); book.reopen("a"); check(book.record("a")?.finishedAt == nil && book.record("a")?.item.due == t(15_080), "the next turn is open")
        book.finish("a", at: t(7)); check(book.record("a")?.finishedTurn?.due == t(15_080), "and finished again")
        // Undone before the sender heard of it: the same turn is open, and a later one later on.
        var undone = finished(); undone.reopen("a"); let same = list([turn(5_000)], at: t(3)); undone = undone.after(same); check(answer(undone, same) == false, "answered as open")
    }

    @Test func aPressOfMoveAfterTheFinishStillOpensIt() {
        let book = finished(turn(5_000) { $0.movedAt = t(0.5) })
        check(book.after(list([turn(5_000) { $0.movedAt = t(5) }], at: t(6))).record("a")?.finishedAt == nil, "as before 1.18")
        var again = book.after(list([turn(5_000) { $0.movedAt = t(5) }], at: t(6))); again.finish("a", at: t(4)); check(again.record("a")?.finishedAt == t(4), "and it can be finished again, by a clock behind the other's too")
        let next = book.after(list([turn(15_080) { $0.movedAt = t(0.5) }], at: t(6))); check(next.record("a")?.finishedAt == nil && next.record("a")?.item.movedAt == t(0.5) && next.record("a")?.item.due == t(15_080), "the next turn under the same press is whole, and answers that press")
        check(book.after(list([turn(15_080) { $0.movedAt = t(0.2) }], at: t(6))).record("a")?.stays == .olderPress, "an older press brings nothing")
        check(book.after(list([turn(15_080)], at: t(6))).record("a")?.finishedAt == nil, "a next turn that was not moved yet is open too")
    }

    /// Found by the random orders of RandomOrderTests (seeds 163 and 310): a press from before the finish, heard after it, brought its parts, and the
    /// dates went back to those of the turn that was finished. The receipt answered that press with dates it did not have.
    @Test func aPressAnsweredIsHeldWholeThoughTheTaskIsFinished() {
        var book = finished(); let late = turn(9_000) { $0.movedAt = t(1.5); $0.start = t(8_000) }
        for w in [3.0, 4] { book = book.after(list([late], at: t(w))); check(same(book.record("a")?.item, late), "every part is as that press had it") }
        book = finished(); let old = list([late], at: t(1.8)); book = book.after(old, now: t(3))
        check(same(book.record("a")?.item, late) && book.record("a")?.finishedAt == t(2) && IntakeReceipt(book, list: old, shows: allFields).taken.first?.movedAt == t(1.5), "finished, and whole")
    }

    @Test func theOnlyCopyIsLeftAloneWhileItIsOpen() {
        let start = IntakeBook().after(list([turn(5_000) { $0.movedAt = t(0.5) }], at: t(1))).after(list([], at: t(2), moved: ["a"]))
        let offered = start.after(list([turn(15_080)], at: t(3))); check(offered.record("a")?.item.due == t(5_000) && offered.record("a")?.onlyCopy == true, "open here: nothing changes it (H10)")
        var done = start; done.finish("a", at: t(3))
        check(done.after(list([turn(15_080)], at: t(4), moved: ["a"])).record("a")?.stays == .movedHere, "named as moved and still listed: not offered")
        check(done.after(list([turn(15_080)], at: t(4))).record("a")?.finishedAt == nil, "finished here, and the sender lists its next turn")
    }

    // MARK: two devices

    /// 500 random orders, seed 20261230: two devices hear of the same lists, finishes, drops and undos, each in an order of its own. After each one, and at
    /// the end, each device is compared with what one person would have on paper. Plants: OFP_PLANT_INTAKE_DEVICESDISAGREE=1 and the three above.
    @Test(arguments: 0..<10) func twoDevicesInAnyOrderEndTheSame(part: Int) throws {
        for seed in part * 50..<(part + 1) * 50 {
            var r = Seeded(seed); let events = Paper.events(&r), byTalk = r.one(in: 3)
            let start = IntakeBook().after(list([turn(Self.week)], at: t(0)), now: t(1)); var books = [start, start], heard: [[Paper.Event]] = [[], []]
            for d in 0..<2 {
                for e in events.shuffled(using: &r) {
                    // Told only to one device, now and then; the books then tell each other.
                    if byTalk, (e.at.truncatingRemainder(dividingBy: 2) == 0) != (d == 0) { continue }
                    books[d] = try saved(e.tell(books[d], turn)); heard[d].append(e)
                    if let bad = Paper(heard[d]).differs(from: books[d]) { check(false, "seed \(seed), device \(d + 1), after \(heard[d].count) things: \(bad). It heard \(heard[d].map(\.words))"); return }
                }
            }
            if byTalk { let one = books[0]; books[0].agree(with: books[1]); books[1].agree(with: one) }
            for b in books { if let bad = Paper(events).differs(from: b) { check(false, "seed \(seed), at the end: \(bad)"); return } }
            check(books[0].record("a")?.finishedAt == books[1].record("a")?.finishedAt && books[0].record("a")?.item.due == books[1].record("a")?.item.due, "seed \(seed): two devices disagree")
            let once = books[0]; check(books[0].agree(with: books[1]).isEmpty && books[1].agree(with: once).isEmpty, "seed \(seed): they have nothing left to tell")
            Paper.count(events, books[0])
        }
    }
    /// Plain finishes, with only a time: each device works out by itself which turn was meant.
    @Test func aFinishThatArrivesAfterTheNextTurnIsForTheTurnBefore() throws {
        let l1 = list([turn(5_000)], at: t(1)), l2 = list([turn(15_080)], at: t(5)), base = IntakeBook().after(l1)
        var one = base; one.finish("a", at: t(3)); one = one.after(l2)
        var two = base.after(l2); two.finish("a", at: t(3))
        for b in [one, two] { check(b.record("a")?.finishedAt == nil && b.record("a")?.item.due == t(15_080) && answer(b, l2) == false, "open at the next turn, in either order") }
        // An older list that names the next turn already makes no difference, nor does telling it again.
        var three = base.after(l2).after(list([turn(5_000)], at: t(4)), now: t(6)).after(list([turn(15_080)], at: t(2)), now: t(6))
        for _ in 0..<2 { three.finish("a", at: t(3)); check(three.record("a")?.finishedAt == nil && three.record("a")?.item.due == t(15_080), "a time between lists of both turns is for the earlier one") }
        one.finish("a", at: t(6)); check(two.agree(with: one) == ["a"] && two.record("a")?.finishedAt == t(6), "and one tells the other of the next finish")
    }

    // MARK: 4. Old and new files

    /// A record as 1.17.0 wrote it, finished, with no word of the turn.
    @Test func aFileFrom1170OpensAndItsNextTurnToo() throws {
        let text = #"{"format": "priority-intake-v1", "records": [{"item": {"id": "a", "name": "Made up", "project": "", "folders": [], "tags": [], "why": "", "tagged": false, "due": "@date:800000000.0", "repeats": "FREQ=WEEKLY", "laterWord": [1, null]}, "takenAt": 799000000.5, "savedAt": 799000000.5, "finishedAt": 799000060.25, "onlyCopy": false, "came": ["due", "name", "repeats"], "laterField": {"x": 1.5}}], "givenBack": [], "refused": [], "letGo": [], "lastCount": 1, "lastWritten": 799000000, "laterBook": "kept"}"#
        func at(_ s: Double) -> Date { Date(timeIntervalSinceReferenceDate: s) }
        let book = try JSONDecoder().decode(IntakeBook.self, from: Data(text.utf8)), r = book.record("a")
        check(r?.finishedAt == at(799_000_060.25) && r?.finishedTurn?.due == at(800_000_000) && r?.stays == nil, "finished, at the date it was saved with")
        let again = try JSONSerialization.jsonObject(with: JSONEncoder().encode(book)) as? NSDictionary, was = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? NSDictionary
        check(again == was, "saved again with nothing changed, it is the same file")
        var i = turn(0); i.due = at(800_604_800); let next = try saved(book.after(list([i], at: at(799_000_100)), now: at(799_000_130)))
        check(next.record("a")?.finishedAt == nil && next.record("a")?.item.due == at(800_604_800), "the next turn is open")
        check(next.record("a")?.later == ["laterField": .group(["x": .number(1.5)])] && next.later == ["laterBook": .text("kept")] && next.record("a")?.item.extra["laterWord"] == .list([.int(1), .null]), "and no word is lost")
        i.due = at(800_000_000); check(book.after(list([i], at: at(799_000_100)), now: at(799_000_130)).record("a")?.finishedAt != nil, "the same turn stays finished")
    }
    /// What 1.17.0 does with a file from 1.18: it keeps "turns" as it came and changes only `finishedAt`. Then 1.18 goes by `finishedAt`.
    @Test func aFileThatAnOlderVersionChangedIsBroughtInStep() throws {
        func older(_ b: IntakeBook, _ finishedAt: Date?) throws -> IntakeBook {
            var top = try JSONSerialization.jsonObject(with: JSONEncoder().encode(b)) as! [String: Any], records = top["records"] as! [[String: Any]]
            check(records[0]["turns"] != nil, "there is something to keep"); records[0]["finishedAt"] = finishedAt?.timeIntervalSinceReferenceDate; top["records"] = records
            return try JSONDecoder().decode(IntakeBook.self, from: JSONSerialization.data(withJSONObject: top))
        }
        // Opened again there.
        var book = try older(finished(), nil); check(book.record("a")?.finishedAt == nil && book.record("a")?.finishedTurn == nil, "open")
        book = book.after(list([turn(5_000)], at: t(3))); check(book.record("a")?.finishedAt == nil, "and it stays open"); book.finish("a", at: t(4)); check(book.record("a")?.finishedAt == t(4), "and can be finished")
        // The next turn finished there, by a time before or after its list.
        let next = finished().after(list([turn(15_080)], at: t(5)))
        for at in [t(6), t(3)] {
            book = try older(next, at); check(book.record("a")?.finishedAt == at && book.record("a")?.finishedTurn != nil, "finished")
            book = book.after(list([turn(15_080)], at: t(4)), now: t(7)); check(book.record("a")?.finishedAt == at, "and it stays finished on an old list")
            check(book.after(list([turn(25_160)], at: t(8))).record("a")?.finishedAt == nil, "until its next turn")
        }
    }
    /// Plant: OFP_PLANT_INTAKE_UNKNOWNLOST=1.
    @Test func wordsOfALaterVersionInTheTurnsAreKept() throws {
        var top = try JSONSerialization.jsonObject(with: JSONEncoder().encode(finished())) as! [String: Any], records = top["records"] as! [[String: Any]]
        var turns = records[0]["turns"] as! [String: Any]; turns["mood"] = ["calm", 7]; records[0]["turns"] = turns; records[0]["shape"] = "round"; top["records"] = records
        let book = try JSONDecoder().decode(IntakeBook.self, from: JSONSerialization.data(withJSONObject: top)).after(list([turn(15_080)], at: t(3)))
        let back = ((try JSONSerialization.jsonObject(with: JSONEncoder().encode(book)) as? [String: Any])?["records"] as? [[String: Any]])?.first
        check((back?["turns"] as? [String: Any])?["mood"] as? NSArray == ["calm", 7] && back?["shape"] as? String == "round", "each is still there")
        // Written in a way this version can't read at all: kept whole, and the book still opens.
        records[0]["turns"] = ["marks": "in a new way"]; top["records"] = records
        var odd = try JSONDecoder().decode(IntakeBook.self, from: JSONSerialization.data(withJSONObject: top)); check(odd.record("a")?.finishedAt == t(2), "`finishedAt` still says it is finished")
        odd = try saved(odd.after(list([turn(15_080)], at: t(3)))); check(odd.record("a")?.finishedAt == nil && odd.record("a")?.later["turns"] == .group(["marks": .text("in a new way")]), "the next turn opens it, and the word is kept")
    }
    /// The file does not grow with the years.
    @Test func onlyTheNewestTurnsAreKept() throws {
        var book = IntakeBook().after(list([turn(5_000)], at: t(0)), now: t(1))
        for n in 1...400 {
            let w = Double(n) * 3; book.finish("a", at: t(w)); book = book.after(list([turn(5_000 + Double(n) * Self.week)], at: t(w + 1)))
            guard book.record("a")?.finishedAt == nil, book.record("a")?.item.due == t(5_000 + Double(n) * Self.week) else { return check(false, "turn \(n) did not open") }
        }
        let size = try JSONEncoder().encode(book).count; check(size < 4_000, "\(size) bytes after 400 turns")
    }
}

/// What one person would have on paper, hearing of everything in the order it happened. Written apart from the package's code, with whole minutes.
struct Paper {
    enum Event {
        case list(at: Double, due: Double?, repeats: Bool), finish(at: Double, due: Double, dropped: Bool), undo(at: Double)
        var at: Double { switch self { case .list(let a, _, _), .finish(let a, _, _), .undo(let a): a } }
        var words: String {
            func turn(_ d: Double) -> String { "turn \(Int(d / NextTurnTests.week))" }
            switch self {
            case .list(let at, let due, let repeats): return "\(Int(at)) list " + (due.map(turn) ?? "no date") + (repeats ? "" : " no repeat")
            case .finish(let at, let due, let dropped): return "\(Int(at)) \(dropped ? "drop" : "finish") " + turn(due)
            case .undo(let at): return "\(Int(at)) undo"
            }
        }
        func tell(_ b: IntakeBook, _ turn: (Double, (inout Item) -> Void) -> Item) -> IntakeBook {
            var b = b
            switch self {
            case .list(let at, let due, let repeats): b = b.after(TaskIntakeTests.list([turn(due ?? 0) { if due == nil { $0.due = nil }; if !repeats { $0.repeats = nil } }], at: t(at)), now: t(1_000))
            case .finish(let at, let due, let dropped): if dropped { b.drop("a", at: t(at), turn: IntakeTurn(due: t(due))) } else { b.finish("a", at: t(at), turn: IntakeTurn(due: t(due))) }
            case .undo(let at): b.reopen("a", at: t(at))
            }
            return b
        }
    }
    /// The turn that is open, or the one that is finished and since when.
    var isOpen = true, due = NextTurnTests.week, since = 0.0, dropped = false
    private var crossedOff: Double?, latest = NextTurnTests.week

    init(_ all: [Event]) {
        for e in all.sorted(by: { $0.at < $1.at }) {
            switch e {
            case .list(_, let d?, true):
                latest = max(latest, d)
                if isOpen { due = max(due, d) } else if d > due { isOpen = true; due = d }
            case .list: continue  // no date, or no repeat: it says nothing of a turn
            case .finish(let at, let d, let drop):
                // That turn or a later one is crossed off already: nothing new.
                if let c = crossedOff, d <= c { continue }
                isOpen = false; due = d; since = at; dropped = drop; crossedOff = d
            case .undo: isOpen = true; due = latest; crossedOff = nil
            }
        }
    }
    func differs(from b: IntakeBook) -> String? {
        guard let r = b.record("a") else { return "the task is gone" }
        if (r.finishedAt == nil) != isOpen { return "on paper it is \(isOpen ? "open" : "finished")" }
        if isOpen { return r.item.due == t(due) ? nil : "open at another turn" }
        return r.finishedAt == t(since) && r.finishedTurn?.due == t(due) && r.droppedHere == dropped ? nil : "finished, but another turn or time"
    }
    /// One made-up story: the sender's lists as the turns go by, now and then moved back, without a date or a repeat; and what the user does to the turn they see.
    static func events(_ r: inout Seeded) -> [Event] {
        var out: [Event] = [], at = 1.0, turn = 1.0, lists = 0, marks = 0
        while out.count < 16 {
            at += Double(Int.random(in: 1...5, using: &r))
            switch Int.random(in: 0..<10, using: &r) {
            case 0..<5 where lists < 10:
                lists += 1; if r.one(in: 2) { turn += 1 } else if r.one(in: 5) { turn = max(1, turn - 1) }
                out.append(.list(at: at, due: r.one(in: 8) ? nil : turn * NextTurnTests.week, repeats: !r.one(in: 8)))
            // Not always the turn the sender lists by then: this device may not have heard of it.
            case 5..<8 where marks < 10: marks += 1; out.append(.finish(at: at, due: (r.one(in: 4) ? max(1, turn - 1) : turn) * NextTurnTests.week, dropped: r.one(in: 4)))
            case 8..<10 where marks < 10: marks += 1; out.append(.undo(at: at))
            default: if lists >= 10, marks >= 10 { return out }
            }
        }
        return out
    }
    static func count(_ events: [Event], _ b: IntakeBook) { totals.add(finished: b.record("a")?.finishedAt != nil, reopened: b.record("a")?.finishedAt == nil && events.contains { if case .finish = $0 { true } else { false } }) }
    static let totals = PaperTotals()
}
/// So that the test can tell that it tested something.
final class PaperTotals: @unchecked Sendable {
    private var orders = 0, finished = 0, reopened = 0; private let lock = NSLock()
    func add(finished f: Bool, reopened o: Bool) {
        lock.withLock {
            orders += 1; if f { finished += 1 }; if o { reopened += 1 }
            if orders == 500 { print("500 orders, 2 devices: \(finished) end finished, \(reopened) finished once and open at the end"); check(finished > 100 && reopened > 100, "too few of one kind") }
        }
    }
}
