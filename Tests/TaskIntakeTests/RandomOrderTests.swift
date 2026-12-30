import Foundation
@testable import ForemostTwoWay
import PriorityKit
@testable import TaskIntake
import Testing

/// A made-up task manager on one or more devices, and Sample App on each, sharing one folder of real files. The package has no code that writes a
/// hand-off list or acts on a receipt, so this stands in for the task manager, written from SPEC.md H1 to H14:
///   Each device lists every open task that it did not mark Wrong App itself, whole only where Move was pressed on that device (H4, H8).
///   It clears a task only on a receipt that says `saved`, repeats that very press and keeps every part the task has (H9, H11, H13), and it
///   writes the id in its own `moved` before that (H10). A newer Wrong App mark in any list on disk makes it take the task back first (H4).
struct Simulation {
    struct Task { var item: Item, pressed: (at: Date, device: Int, whole: Item)? = nil, open = true, cleared: Item? = nil }
    struct Device { var marks: [String: Date] = [:], moved: [String: Date] = [:], lists: [Data] = [], hides = Set<String>() }
    /// What one app was told and has promised.
    struct App { var promised: [String: Date] = [:], back: [String: Date] = [:] }

    let shared: Shared, devices: Int
    var r: Seeded, make: MadeUpTasks, now: Date, tasks: [String: Task] = [:], order: [String] = [], device: [Device], app: [App], shows = allFields
    /// How often things happened, so the test can tell that it tested something.
    var counts: [String: Int] = [:]
    var problems: [String] = []

    init(seed: Int, devices: Int) throws {
        shared = try Shared(); self.devices = devices; r = Seeded(seed); make = MadeUpTasks(r: Seeded(seed + 1_000_000), longNotes: false); now = dayAgo.addingTimeInterval(-3 * 86_400)
        device = .init(repeating: Device(), count: devices); app = .init(repeating: App(), count: devices)
        if r.one(in: 6) { shows = Set(PriorityKit.HandOffField.allCases.filter { _ in !r.one(in: 5) }) }
        for d in 0..<devices { writeList(d) }
    }
    func name(_ d: Int) -> String { "Device\(d + 1)" }
    func store(_ d: Int) throws -> IntakeFileStore { IntakeFileStore(file: try shared.appFolder(name(d)).appendingPathComponent("book.json")) }
    /// The saved book, read by a new store as after a restart. Read again only when the file changed.
    mutating func book(_ d: Int) -> IntakeBook? {
        let bytes = (try? store(d)).flatMap { try? Data(contentsOf: $0.file) }
        if let l = last[d], l.bytes == bytes { return l.book }
        let b = read(d); last[d] = (bytes, b); return b
    }
    private var last: [Int: (bytes: Data?, book: IntakeBook?)] = [:]
    private func read(_ d: Int) -> IntakeBook? { switch try? store(d).load() { case .book(let b)?: b; case .nothingYet?: IntakeBook(); case nil: nil } }
    mutating func count(_ s: String) { counts[s, default: 0] += 1 }

    // MARK: the task manager

    mutating func writeList(_ d: Int) {
        let shown = order.filter { tasks[$0]!.open && device[d].marks[$0] == nil && !device[d].hides.contains($0) }
        let items = shown.map { id -> Item in let t = tasks[id]!; if let p = t.pressed, p.device == d { return p.whole }; return Item(id: id, name: t.item.name) }
        let data = try! listData(items, at: now, removed: device[d].marks, moved: device[d].moved)
        try! shared.put(data, device: name(d)); device[d].lists.append(data)
    }
    /// The marks in every list that is on disk now.
    func marksOnDisk() -> [String: Date] {
        struct F: Decodable { struct M: Decodable { var id: String, at: Date }; var removed: [M] }
        return (0..<devices).reduce(into: [:]) { out, d in
            for m in (try? PriorityKit.decoder().decode(F.self, from: Data(contentsOf: shared.listFile(name(d)))))?.removed ?? [] { out[m.id] = max(out[m.id] ?? .distantPast, m.at) }
        }
    }
    /// One device's task manager reads every receipt, takes back or clears what it sent whole, and writes its list.
    mutating func managerLooks(_ d: Int) {
        let receipts = (0..<devices).compactMap { try? shared.receipt(name($0)) }, marks = marksOnDisk()
        for id in order {
            guard let p = tasks[id]!.pressed, p.device == d, tasks[id]!.open else { continue }
            if let m = marks[id].map({ max($0, device[d].marks[id] ?? .distantPast) }) ?? device[d].marks[id], m > p.at { tasks[id]!.pressed = nil; count("taken back"); continue }
            let parts = Set(PriorityKit.HandOffField.allCases.map(\.rawValue).filter(p.whole.parts.contains))
            if receipts.contains(where: { r in r.saved == true && parts.isSubset(of: r.keeps ?? []) && r.taken.contains { $0.id == id && $0.movedAt == p.at && Set($0.steps ?? []) == Set(p.whole.allStepIds) } }) {
                device[d].moved[id] = now; device[d].marks[id] = nil; tasks[id]!.open = false; tasks[id]!.cleared = p.whole; count("cleared")
            }
        }
        for r in receipts { for b in r.sentBack where tasks[b.id]?.open == true && tasks[b.id]?.pressed == nil && r.taken.allSatisfy({ $0.id != b.id }) && self.r.one(in: 2) { device[d].hides.insert(b.id) } }
        writeList(d)
    }

    // MARK: the app

    enum Trouble { case none, saveFails, stopsInSave, stopsBeforeSwap, stops(IntakeRound.Step) }
    /// After it was stopped, nothing more of this run happens.
    final class Dying: IntakeStore {
        var store: IntakeFileStore, dead = false, first = true, dies: Bool
        var gate: String { store.gate }
        init(_ s: IntakeFileStore, dies: Bool) { store = s; self.dies = dies }
        func load() throws -> IntakeLoaded { if dead { throw CocoaError(.userCancelled) }; return try store.load() }
        func save(_ b: IntakeBook) throws {
            if dead { throw CocoaError(.userCancelled) }
            let bad = first; first = false; defer { if bad, dies { dead = true } }
            try (bad ? store : IntakeFileStore(file: store.file)).save(b); if bad, dies { throw CocoaError(.userCancelled) }
        }
    }
    mutating func round(_ d: Int, _ trouble: Trouble = .none) throws {
        var s = try store(d), dies = false, after: IntakeRound.Step?
        switch trouble {
        case .none: break
        case .saveFails: s.fault = { .failsHalfWay }
        case .stopsInSave: s.fault = { .stopsHalfWay }; dies = true
        case .stopsBeforeSwap: s.fault = { .stopsBeforeSwap }; dies = true
        case .stops(let step): after = step
        }
        let isFaulty = switch trouble { case .none, .stops: false; default: true }
        let wrapped = Dying(s, dies: dies); if !isFaulty { wrapped.first = false }
        let folder = try shared.appFolder(name(d)), shared = shared, before = (try? Data(contentsOf: folder.appendingPathComponent("omnifocus-taken.json")))
        let out = IntakeRound.walk(store: wrapped, shows: shows, now: now.addingTimeInterval(0.25), read: { shared.read() }, write: { try $0.write(app: "Sample App", to: folder) }, refuse: { _ in nil },
                                   make: { news, book in for case .new(let r) in news { book.made(r.id, ownID: "own " + r.id, extras: ["mark": r.id]) } }, stopsAfter: after)
        // What the receipt on disk promises now.
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("omnifocus-taken.json")), data != before, let receipt = try self.shared.receipt(name(d)) else { return }
        count("receipts"); if out == nil { count("stopped after the receipt") }
        let b = book(d)
        for t in receipt.taken {
            if b?.record(t.id) == nil { problems.append("a receipt names a task that is not in the book") }
            if receipt.saved == true, let at = t.movedAt { app[d].promised[t.id] = at }
        }
        if !Set(receipt.keeps ?? []).isSubset(of: shows.map(\.rawValue)) { problems.append("keeps names a field the app does not show") }
    }

    // MARK: one random thing happens

    mutating func step() throws {
        now = now.addingTimeInterval(r.pick([1, 5, 60, 900, 3_600]))
        let d = Int.random(in: 0..<devices, using: &r), open = order.filter { tasks[$0]!.open }
        switch Int.random(in: 0..<100, using: &r) {
        case 0..<12:
            let i = make.task(order.count, pressed: nil); order.append(i.id); tasks[i.id] = Task(item: i); writeList(d)
        case 12..<24:  // Move, or Move again with other words
            guard !open.isEmpty else { return }
            let id = r.pick(open); guard device.allSatisfy({ $0.marks[id] == nil }) else { return }
            if tasks[id]!.pressed != nil { count("second press") }
            if let p = tasks[id]!.pressed, p.device != d { return }  // the other device speaks for it
            var i = make.task(order.count, pressed: now); i.id = id; tasks[id]!.item = i; tasks[id]!.pressed = (now, d, i)
            for e in device.indices { device[e].hides.remove(id) }; writeList(d)
        case 24..<30:  // Wrong App, or taken back
            guard !open.isEmpty else { return }
            let id = r.pick(open); if device[d].marks[id] != nil { device[d].marks[id] = nil } else { device[d].marks[id] = now; count("Wrong App") }
            writeList(d)
        case 30..<34: guard !open.isEmpty else { return }; let id = r.pick(open); tasks[id]!.open = false; tasks[id]!.pressed = nil; count("finished there"); writeList(d)
        case 34..<40:
            let old = r.pick(device[d].lists), half = r.one(in: 4)
            try shared.put(half ? old.prefix(old.count / 2) : old, device: name(d)); count(half ? "half a list" : "older list")
        case 40..<56: managerLooks(d)
        case 56..<74: try round(d)
        case 74..<80: try round(d, .saveFails); count("failed save")
        case 80..<88:
            count("stopped"); let n = Int.random(in: 0..<IntakeRound.Step.allCases.count + 2, using: &r)
            try round(d, n < IntakeRound.Step.allCases.count ? .stops(IntakeRound.Step.allCases[n]) : n % 2 == 0 ? .stopsInSave : .stopsBeforeSwap)
        case 88..<94:  // give back, or undo
            if r.one(in: 3), let g = book(d)?.givenBack.randomElement(using: &r) { try store(d).change { try $0.undoGiveBack(g.id, at: now) }; app[d].back[g.id] = nil; count("undone"); return }
            guard let rec = book(d)?.records.randomElement(using: &r) else { return }
            do {
                try store(d).change { try $0.giveBack(rec.id, why: "made up", at: now) }; app[d].back[rec.id] = now; count("given back")
                if rec.onlyCopy || rec.item.movedAt != nil { problems.append("a moved task was given back") }
            } catch is IntakeRefusal { count("give back refused") }
        case 94..<98: if let g = book(d)?.givenBack.randomElement(using: &r) { try store(d).change { try $0.undoGiveBack(g.id, at: now) }; app[d].back[g.id] = nil; count("undone") }
        default: if let rec = book(d)?.records.randomElement(using: &r) { try store(d).change { _ = rec.finishedAt == nil ? $0.finish(rec.id, at: now) : $0.reopen(rec.id) }; count("finished here") }
        }
    }

    /// True after every step.
    mutating func look() {
        let books = (0..<devices).map { book($0) }
        for d in 0..<devices {
            guard let b = books[d] else { problems.append("a book can't be read"); continue }
            let held = Dictionary(b.records.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            if held.count != b.records.count { problems.append("a task is in the book twice") }
            for (id, at) in app[d].promised where held[id] == nil {
                // Only a Wrong App mark newer than the press, on a task the task manager still has, may take it.
                let marked = device.contains { ($0.marks[id] ?? .distantPast) > at } || device.flatMap(\.lists).contains { hasMark($0, id, after: at) }
                if !marked || tasks[id]?.cleared != nil { problems.append("a task whose Move was answered as saved is missing") }
                // Taken back while the task manager still had it: that promise is over. It may be moved and cleared on another device later, and
                // then the check below, that a cleared task is whole in some book, is the one that counts.
                else { app[d].promised[id] = nil }
            }
            for (id, at) in app[d].back {
                guard let rec = held[id] else { continue }
                // Moved here again since: that newer wish ends the give back, whatever comes later (seed 143).
                if let press = rec.item.movedAt, press > at { app[d].back[id] = nil } else { problems.append("a task given back was taken again") }
            }
            if b.records.contains(where: { $0.extras["mark"] != $0.id || $0.ownID != "own " + $0.id }) { problems.append("an app's extra field or own id was lost") }
        }
        for t in tasks.values { if let whole = t.cleared, !books.contains(where: { $0.map { b in b.records.contains { $0.id == whole.id && Self.holds($0.item, whole) } } ?? false }) { problems.append("a cleared task is in no book, or a part of it is missing") } }
    }
    /// Every part the cleared task had is there as it was. A part from an earlier press that the last one lacked may be there too: it is never wiped.
    static func holds(_ mine: Item, _ whole: Item) -> Bool {
        guard let m = try? IntakeParts.flat(mine), let w = try? IntakeParts.flat(whole) else { return false }
        return whole.parts.subtracting([IntakeParts.repeatHow]).allSatisfy { exactly(IntakeParts.group($0, in: m), IntakeParts.group($0, in: w)) }
    }
    func hasMark(_ list: Data, _ id: String, after at: Date) -> Bool {
        struct F: Decodable { struct M: Decodable { var id: String, at: Date }; var removed: [M] }
        return (try? PriorityKit.decoder().decode(F.self, from: list))?.removed.contains { $0.id == id && $0.at > at } ?? false
    }

    /// Plays `steps` random things, then lets it all settle.
    mutating func play(_ steps: Int) throws {
        for n in 0..<steps { try step(); look(); if !problems.isEmpty { problems = ["step \(n): " + problems[0]]; return } }
        for _ in 0..<3 { for d in 0..<devices { now += 60; managerLooks(d) }; for d in 0..<devices { now += 60; try round(d); look() } }
    }
}

final class Totals: @unchecked Sendable {
    private var all: [String: Int] = [:]; private let lock = NSLock()
    func add(_ c: [String: Int]) -> [String: Int] { lock.withLock { all.merge(c, uniquingKeysWith: +); all["orders", default: 0] += 1; return all } }
}

@Suite struct RandomOrderTests {
    static let one = Totals(), two = Totals()
    static func play(_ seeds: Range<Int>, devices: Int, steps: Int, _ totals: Totals, of all: Int) throws {
        for seed in seeds {
            var s = try Simulation(seed: seed, devices: devices); try s.play(steps)
            for p in s.problems { check(false, "seed \(seed): \(p)") }
            let c = totals.add(s.counts)
            // The last one to finish looks at whether enough happened.
            if c["orders"] == all { print("\(all) orders, \(devices) device(s): " + c.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")); for k in ["cleared", "second press", "Wrong App", "finished there", "older list", "half a list", "failed save", "stopped", "given back", "give back refused", "undone", "finished here"] { check(c[k, default: 0] >= all / 20, "\(k) happened \(c[k, default: 0]) times") } }
        }
    }
    /// 500 random orders of 45 things: a new list, an older one arriving late, half a list, a second press, Wrong App, moved, finished, give back, undo, a failed
    /// save, and the app stopped after any step or in the middle of a save. The books are looked at after every one.
    @Test(arguments: 0..<20) func noMovedTaskIsEverLost(part: Int) throws { try Self.play(part * 25..<(part + 1) * 25, devices: 1, steps: 45, Self.one, of: 500) }

    /// The same with two devices, each with its own book, reading each other's lists: 200 orders of 60 things.
    @Test(arguments: 0..<10) func twoDevicesWithSeparateBooksLoseNothing(part: Int) throws { try Self.play(10_000 + part * 20..<10_000 + (part + 1) * 20, devices: 2, steps: 60, Self.two, of: 200) }

    /// Two devices, step by step: moved on one, and the other's newer list knows only the title.
    @Test func aTaskMovedOnOneDeviceIsKeptWhateverTheOtherSays() throws {
        let s = try Shared()
        func round(_ d: String, _ at: Double) throws -> IntakeResult {
            IntakeRound.run(app: "Sample App", shared: s.root, receipts: try s.appFolder(d), store: IntakeFileStore(file: try s.appFolder(d).appendingPathComponent("book.json")), shows: allFields, now: t(at), make: { _, _ in })
        }
        func book(_ d: String) throws -> IntakeBook { if case .book(let b) = try IntakeFileStore(file: try s.appFolder(d).appendingPathComponent("book.json")).load() { b } else { IntakeBook() } }
        try s.put(listData([whole("a", pressed: t(1)), title("b")], at: t(1)), device: "Device1"); try s.put(listData([title("a"), title("b")], at: t(2)), device: "Device2")
        check(try round("Device1", 3).taken == 2 && round("Device2", 3).taken == 2, "each device takes both, in its own book")
        check(try same(book("Device2").record("a")?.item, whole("a", pressed: t(1))), "the second device gets it whole from the first one's list")
        // Device 1 clears it on its own receipt. Device 2's list, written later, still offers the title, then marks it Wrong App.
        try s.put(listData([title("b")], at: t(4), moved: ["a": t(4)]), device: "Device1"); try s.put(listData([title("a"), title("b")], at: t(5)), device: "Device2")
        for d in ["Device1", "Device2"] { _ = try round(d, 6); check(try book(d).record("a")?.onlyCopy == true, "the only copy, on both") }
        try s.put(listData([title("b")], at: t(7), removed: ["a": t(7)]), device: "Device2")
        for d in ["Device1", "Device2"] { check(try round(d, 8).dropped == 0 && same(book(d).record("a")?.item, whole("a", pressed: t(1))), "no mark takes it") }
        // Device 1 is gone for good. Nothing knows of the move any more, and both copies stay.
        try FileManager.default.removeItem(at: s.listFile("Device1"))
        for d in ["Device1", "Device2"] { check(try round(d, 9).dropped == 0 && book(d).record("a")?.onlyCopy == true, "nor when no list knows of it") }
        // Given back on one device: the other device's book and receipt are its own.
        try IntakeFileStore(file: try s.appFolder("Device1").appendingPathComponent("book.json")).change { try $0.giveBack("b", why: "not mine", at: t(10)) }
        _ = try round("Device1", 11); _ = try round("Device2", 11)
        check(try s.receipt("Device1")?.sentBack.map(\.id) == ["b"] && s.receipt("Device2")?.taken.contains { $0.id == "b" } == true, "each receipt speaks for its own book")
    }
}
