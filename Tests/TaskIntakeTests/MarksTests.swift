import Foundation
import PriorityKit
@testable import TaskIntake
import Testing

/// What may take a task out of the book, or say that it left. Through real files, since the reader works out which device pressed Move.
/// Found while an app moved to this part. Made-up tasks only.
@Suite struct MarksTests {
    /// A device's list, with the words a newer sender adds.
    func put(_ s: Shared, _ device: String, _ items: [Item], at: Date, removed: [String: Date] = [:], tookBack: Date? = nil, kit: String? = nil, partial: Bool = false, moved: [String: Date] = [:], nowIn: String? = nil) throws {
        var o = try #require(JSONSerialization.jsonObject(with: listData(items, at: at, removed: removed, moved: moved)) as? [String: Any])
        if let tookBack, let marks = o["removed"] as? [[String: Any]] {
            o["removed"] = marks.map { var m = $0; m["tookBack"] = ISO8601DateFormatter().string(from: tookBack); return m }
        }
        if let nowIn, let marks = o["removed"] as? [[String: Any]] { o["removed"] = marks.map { var m = $0; m["nowIn"] = nowIn; return m } }
        if let kit { o["kit"] = kit }; if partial { o["partial"] = true }
        try s.put(JSONSerialization.data(withJSONObject: o), device: device)
    }
    func store(_ s: Shared) throws -> IntakeFileStore { IntakeFileStore(file: try s.appFolder("Device2").appendingPathComponent("book.json")) }
    func round(_ s: Shared, _ at: Double, news: ([IntakeNews]) -> Void = { _ in }) throws -> IntakeResult {
        IntakeRound.run(app: "Sample App", shared: s.root, receipts: try s.appFolder("Device2"), store: try store(s), shows: allFields, now: t(at)) { n, _ in news(n) }
    }
    func held(_ s: Shared) throws -> IntakeRecord? { if case .book(let b) = try store(s).load() { b.record("a") } else { nil } }
    /// "a" was moved on Device1 at minute 1 and is in this device's book.
    func start(kit: String? = nil) throws -> Shared {
        let s = try Shared(); try put(s, "Device1", [whole("a", pressed: t(1)), title("b")], at: t(2), kit: kit)
        check(try round(s, 3).taken == 2 && held(s) != nil, "the start is right"); return s
    }

    /// Plant: OFP_PLANT_INTAKE_ANYMARK=1.
    @Test func aMarkFromAnotherDeviceNeverTakesAMovedTask() throws {
        // Device1 cleared the task, and its new list has not arrived: this copy may be the only one, and nothing here says so yet.
        let s = try start(); try put(s, "Device2", [title("b")], at: t(5), removed: ["a": t(5)])
        check(try round(s, 6).dropped == 0 && held(s) != nil, "Device1's list still holds the press")
        try FileManager.default.removeItem(at: s.listFile("Device1"))
        check(try round(s, 7).dropped == 0 && same(held(s)?.item, whole("a", pressed: t(1))), "nor when Device1's list is gone, after a restart")
        let n = try start(kit: "1.16.0"); try put(n, "Device1", [title("b")], at: t(6), kit: "1.16.0"); try put(n, "Device2", [title("b")], at: t(7), removed: ["a": t(7)])
        check(try round(n, 8).dropped == 0 && held(n) != nil, "nor when Device1 no longer lists it and does not say it took it back")
        try put(n, "Device1", [title("b")], at: t(9), removed: ["a": t(9)], tookBack: t(0.5), kit: "1.16.0")
        check(try round(n, 10).dropped == 0 && held(n) != nil, "nor when it took back another press")
    }
    @Test func theDeviceThatPressedCanTakeItBack() throws {
        let n = try start(kit: "1.16.0"); try put(n, "Device1", [title("b")], at: t(6), removed: ["a": t(6)], tookBack: t(1), kit: "1.16.0")
        check(try round(n, 7).dropped == 1 && held(n) == nil, "it names this very press")
        let old = try start(); try put(old, "Device1", [title("b")], at: t(6), removed: ["a": t(6)])
        check(try round(old, 7).dropped == 1 && held(old) == nil, "an older sender's own list, written after the press")
        // Moved again on another device: that one speaks for it from then on.
        let two = try start(kit: "1.16.0"); try put(two, "Device1", [title("a"), title("b")], at: t(5), kit: "1.16.0"); try put(two, "Device3", [whole("a", pressed: t(6)), title("b")], at: t(7), kit: "1.16.0")
        check(try round(two, 8).newer == 1 && held(two)?.pressedOn == "Device3", "the newer press, and where it was made")
    }
    /// Plant: OFP_PLANT_INTAKE_PARTIALLEAVES=1.
    @Test func aPartialListNeverSaysThatATaskLeft() throws {
        let s = try start(); try put(s, "Device1", [title("c")], at: t(5), partial: true)
        var left: [String] = []; func hear(_ n: [IntakeNews]) { left += n.compactMap { if case .left(let r) = $0 { r.id } else { nil } } }
        let r = try round(s, 6, news: hear)
        check(try r.taken == 1 && r.left == 0 && left.isEmpty && held(s)?.leftListAt == nil, "what it holds is taken; what it lacks means nothing")
        try put(s, "Device1", [title("c")], at: t(7))
        check(try round(s, 8, news: hear).left == 2 && left.sorted() == ["a", "b"], "the next whole list says so")
    }
    @Test func neighboringSeedsGiveOtherNumbers() {
        var a = Seeded(7), b = Seeded(8); let x = Set((0..<200).map { _ in a.next() }), y = Set((0..<200).map { _ in b.next() })
        check(x.isDisjoint(with: y), "seed 8 is not seed 7 one step later")
    }
    /// SDK 1.19: Move, cleared, then Undo. The task is open in the task manager again, so the only copy here goes,
    /// once, when the device that pressed names the press it took back, and never on anything less. Plants: OFP_PLANT_OLDRELEASE,
    /// OFP_PLANT_ANYRELEASE, OFP_PLANT_ANYDEVICE (ForemostTwoWay).
    @Test func theOnlyCopyGoesWhenTheDeviceThatPressedTakesThatPressBack() throws {
        func cleared() throws -> Shared {
            let s = try start(kit: "1.16.0"); try put(s, "Device1", [title("b")], at: t(4), kit: "1.16.0", moved: ["a": t(4)])
            check(try round(s, 5).onlyCopies == 1 && held(s)?.onlyCopy == true, "cleared there: the only copy is here"); return s
        }
        // Undo on Device1: its list stops naming the move, and says which press it took back.
        let s = try cleared(); try put(s, "Device1", [title("b")], at: t(7), removed: ["a": t(6)], tookBack: t(1), kit: "1.16.0")
        var told: [String] = []; func hear(_ n: [IntakeNews]) { told += n.compactMap { if case .dropped(let r, let to) = $0 { r.id + ":" + (to ?? "") } else { nil } } }
        let undone = try round(s, 8, news: hear)
        check(undone.dropped == 1, "the copy goes")
        check(try told == ["a:"] && held(s) == nil, "the app is told once, and the book no longer holds it")
        check(try round(s, 9).dropped == 0 && held(s) == nil, "and it is not taken again while the mark stands")
        // Another device's older list still names the move: it is older than the mark.
        let two = try cleared(); try put(two, "Device3", [title("b")], at: t(5), kit: "1.16.0", moved: ["a": t(4)])
        try put(two, "Device1", [title("b")], at: t(7), removed: ["a": t(6)], tookBack: t(1), kit: "1.16.0")
        check(try round(two, 8).dropped == 1 && held(two) == nil, "an older list that names the move does not hold it")
        // A list written after the mark still names the move: it may have been cleared again. The copy stays.
        let again = try cleared(); try put(again, "Device1", [title("b")], at: t(7), removed: ["a": t(6)], tookBack: t(1), kit: "1.16.0")
        try put(again, "Device3", [title("b")], at: t(7.5), kit: "1.16.0", moved: ["a": t(4)])
        check(try round(again, 8).dropped == 0 && same(held(again)?.item, whole("a", pressed: t(1))), "a list newer than the mark names the move: the only copy stays, whole")
        // It took back another press; another device names this one; a mark with no press named.
        let other = try cleared(); try put(other, "Device1", [title("b")], at: t(7), removed: ["a": t(6)], tookBack: t(0.5), kit: "1.16.0")
        check(try round(other, 8).dropped == 0 && held(other)?.onlyCopy == true, "another press was taken back, not this one")
        let far = try cleared(); try put(far, "Device1", [title("b")], at: t(7), kit: "1.16.0"); try put(far, "Device3", [title("b")], at: t(6), removed: ["a": t(6)], tookBack: t(1), kit: "1.16.0")
        check(try round(far, 8).dropped == 0 && held(far)?.onlyCopy == true, "only the device that pressed can release its press")
        let bare = try cleared(); try put(bare, "Device1", [title("b")], at: t(7), removed: ["a": t(6)], kit: "1.16.0")
        check(try round(bare, 8).dropped == 0 && held(bare)?.onlyCopy == true, "a mark that names no press never takes the only copy")
        // Move seeds 61 and 299: cleared on Device1, filed for another app on another device before it heard. Device1 sees the task open
        // again and names the press on the mark that says where the task is now. Plant: OFP_PLANT_REFILEUNSAID.
        let filed = try cleared(); try put(filed, "Device1", [title("b")], at: t(7), removed: ["a": t(6)], tookBack: t(1), kit: "1.16.0", nowIn: "Other App")
        told = []; let moved = try round(filed, 8, news: hear)
        check(try moved.dropped == 1 && told == ["a:Other App"] && held(filed) == nil,
              "filed for another app and the press taken back: the copy goes, and the app hears where the task is")
        let worked = try cleared(); try put(worked, "Device1", [title("b")], at: t(7), removed: ["a": t(6)], kit: "1.16.0", nowIn: "Other App")
        check(try round(worked, 8).dropped == 0 && held(worked)?.onlyCopy == true, "filed for another app with no press named: the only copy stays (H14)")
    }

    /// SDK 1.19, from the outside review of the release rule: the only copy goes on the taken-back press alone. One whose press this device never
    /// knew has none to take back, and one the user changed here would take what they wrote with it. Both stay, as every only copy did up to 1.18.
    /// Plants: OFP_PLANT_INTAKE_ONLYGOES, OFP_PLANT_INTAKE_EDITEDGOES.
    @Test func theOnlyCopyStaysWhenItsPressIsNotKnownOrItWasChangedHere() throws {
        func rec(_ s: Shared, _ id: String) throws -> IntakeRecord? { if case .book(let b) = try store(s).load() { b.record(id) } else { nil } }
        // "b" came as a title. Another device moved and cleared it. Later no list names the move, and a plain mark comes.
        let s = try start(kit: "1.16.0"); try put(s, "Device1", [whole("a", pressed: t(1))], at: t(4), kit: "1.16.0", moved: ["b": t(4)])
        check(try round(s, 5).onlyCopies == 1 && rec(s, "b")?.onlyCopy == true && rec(s, "b")?.item.movedAt == nil, "cleared there, and this device never saw the press")
        try put(s, "Device1", [whole("a", pressed: t(1))], at: t(7), removed: ["b": t(6)], kit: "1.16.0")
        check(try round(s, 8).dropped == 0 && rec(s, "b")?.onlyCopy == true, "a plain mark never takes the only copy, whatever is known of its press")
        try put(s, "Device1", [whole("a", pressed: t(1))], at: t(9), removed: ["b": t(8.5)], tookBack: t(1), kit: "1.16.0")
        check(try round(s, 10).dropped == 0 && rec(s, "b") != nil, "nor does a mark that names a press this copy never had")
        // "a" is the only copy, and the user changed its note here. Then the device that pressed takes that very press back.
        let e = try start(kit: "1.16.0"); try put(e, "Device1", [title("b")], at: t(4), kit: "1.16.0", moved: ["a": t(4)])
        check(try round(e, 5).onlyCopies == 1 && held(e)?.onlyCopy == true, "cleared there: the only copy is here")
        let changed = try store(e).change { book in book.edit("a") { item in item.note = "Changed here, made up" } }
        check(changed, "the change was saved")
        try put(e, "Device1", [title("b")], at: t(7), removed: ["a": t(6)], tookBack: t(1), kit: "1.16.0")
        let after = try round(e, 8)
        check(try after.dropped == 0 && held(e)?.item.note == "Changed here, made up" && held(e)?.onlyCopy == true, "what the user wrote here is not taken away with the copy")
        check(try round(e, 9).dropped == 0 && held(e)?.item.note == "Changed here, made up", "nor on the next round")
    }
}
