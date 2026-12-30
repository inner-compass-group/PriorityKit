import Foundation
import PriorityKit
@testable import TaskIntake
import Testing

/// What may take a task out of the book, or say that it left. Through real files, since the reader works out which device pressed Move.
/// Found while an app moved to this part. Made-up tasks only.
@Suite struct MarksTests {
    /// A device's list, with the words a newer sender adds.
    func put(_ s: Shared, _ device: String, _ items: [Item], at: Date, removed: [String: Date] = [:], tookBack: Date? = nil, kit: String? = nil, partial: Bool = false, moved: [String: Date] = [:]) throws {
        var o = try #require(JSONSerialization.jsonObject(with: listData(items, at: at, removed: removed, moved: moved)) as? [String: Any])
        if let tookBack, let marks = o["removed"] as? [[String: Any]] {
            o["removed"] = marks.map { var m = $0; m["tookBack"] = ISO8601DateFormatter().string(from: tookBack); return m }
        }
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
}
