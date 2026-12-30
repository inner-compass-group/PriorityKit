import Foundation
@testable import ForemostTwoWay
import PriorityKit
@testable import TaskIntake
import Testing

typealias Item = PriorityKit.HandOffItem
typealias List = PriorityKit.HandOffList
let allFields = Set(PriorityKit.HandOffField.allCases)

/// A plain true or false with a reason. `#expect(a == b)` would print both sides, titles and notes included, when it fails.
func check(_ ok: Bool, _ words: Comment, sourceLocation: SourceLocation = #_sourceLocation) { #expect(ok, words, sourceLocation: sourceLocation) }
/// Equal down to the last letter, where plain == lets two spellings of one accented letter pass.
func same(_ a: Item?, _ b: Item?) -> Bool { a == b && exactly(a.map { IntakeRecord(item: $0, takenAt: .distantPast) }, b.map { IntakeRecord(item: $0, takenAt: .distantPast) }) }

/// The same numbers for the same seed, on any machine.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    /// The seed is mixed first: each step adds the same number, so plain seeds one apart gave one order started a step later.
    init(_ seed: Int) { state = UInt64(truncatingIfNeeded: seed) &+ 20_261_230; state = next() }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15; var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31)
    }
    mutating func one(in n: Int) -> Bool { Int.random(in: 0..<n, using: &self) == 0 }
    mutating func pick<T>(_ a: [T]) -> T { a[Int.random(in: 0..<a.count, using: &self)] }
}

/// A time on a whole second, `minutes` after a day ago. `readHandOff` looks at the real clock, so made-up times stay near it.
let dayAgo = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 - 86_400).rounded(.down))
func t(_ minutes: Double) -> Date { dayAgo.addingTimeInterval(minutes * 60) }

/// A task as the first list has it, with only its title.
func title(_ id: String) -> Item { Item(id: id, name: "Made up \(id)") }
/// The same task moved whole.
func whole(_ id: String, pressed: Date?, note: String = "made up note") -> Item {
    var i = Item(id: id, name: "Made up \(id)", project: "Made up project", folders: ["One"], tags: ["tag"], why: "made up", tagged: true, due: t(5_000), minutes: 30, start: t(4_000))
    i.note = note; i.links = ["https://example.com/\(id)"]; i.omnifocus = "omnifocus:///task/\(id)"; i.flagged = true; i.priority = 2; i.priorityFrom = "title"
    i.repeats = "FREQ=WEEKLY"; i.attachment = false; i.planned = t(4_500); i.movedAt = pressed
    i.steps = [Item(id: id + " s1", name: "Step")]; i.repeatFrom = .done; i.floating = true; i.inbox = false; i.added = t(-9_000); i.changed = t(-8_000); i.linkedFiles = ["file:///made-up/\(id)"]; i.projectId = "p"; i.doneWithSteps = false
    i.reminders = [.init(minutesFromDue: -30)]
    return i
}
func list(_ items: [Item], at: Date, removed: [String: Date] = [:], nowIn: [String: String] = [:], moved: [String] = []) -> List {
    List(written: at, count: items.count, items: items, removed: removed.keys.sorted(), nowIn: nowIn, removedAt: removed, moved: moved.map { .init(id: $0, at: at) })
}
extension IntakeBook {
    /// A new list merged in, for the tests that need only the book.
    func after(_ l: List?, now: Date? = nil) -> IntakeBook { IntakeMerge.merge(l, into: self, now: now ?? l.map { $0.written.addingTimeInterval(30) } ?? t(9_999)).book }
}

/// Keeps the book in memory, as bytes, so what is loaded went through saving. Can be told to go wrong.
final class MemoryStore: IntakeStore {
    var data: Data?, unreadable = false, saves = 0
    /// What the next save does.
    var next: Next = .works
    enum Next { case works, fails, forgetsNotes, cannotReadAfter }
    func load() throws -> IntakeLoaded {
        if unreadable { throw CocoaError(.fileReadCorruptFile) }
        guard let data else { return .nothingYet }
        return .book(try JSONDecoder().decode(IntakeBook.self, from: data))
    }
    func save(_ book: IntakeBook) throws {
        saves += 1; let how = next; next = .works; unreadable = false
        if how == .fails { throw CocoaError(.fileWriteOutOfSpace) }
        var b = book
        if how == .forgetsNotes { for i in b.records.indices { b.records[i].item.note = nil } }
        data = try JSONEncoder().encode(b); unreadable = how == .cannotReadAfter
    }
    var book: IntakeBook { if case .book(let b)? = try? load() { b } else { IntakeBook() } }
}

/// One folder both apps share, with real files. Taken away when the test is over.
final class Shared {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("TaskIntakeTests-" + UUID().uuidString)
    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }
    /// The hand-off list of one device, and the app's receipt folder on it.
    func listFile(_ device: String = "Device1") -> URL { root.appendingPathComponent("\(device)/Task Manager/For Sample App.json") }
    func appFolder(_ device: String = "Device1") throws -> URL {
        let u = root.appendingPathComponent("\(device)/Sample App"); try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
    }
    func put(_ data: Data, device: String = "Device1") throws {
        let u = listFile(device); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try data.write(to: u)
    }
    func put(_ text: String, device: String = "Device1") throws { try put(Data(text.utf8), device: device) }
    func read() -> IntakeReading { IntakeReading.read(app: "Sample App", shared: root, isLocal: { _ in true }) }
    func receipt(_ device: String = "Device1") throws -> ReceiptFile? {
        guard let d = try? Data(contentsOf: try appFolder(device).appendingPathComponent("omnifocus-taken.json")) else { return nil }
        return try PriorityKit.decoder().decode(ReceiptFile.self, from: d)
    }
}
/// The receipt as the task manager reads it.
struct ReceiptFile: Decodable {
    struct Taken: Decodable { var id: String, at: Date, done: Bool, link: String?, movedAt: Date?, steps: [String]?, unread: [String]? }
    struct Back: Decodable { var id: String, at: Date, why: String }
    var taken: [Taken], sentBack: [Back], refused: [Back], sentCount: Int?, keeps: [String]?, saved: Bool?
}
/// A hand-off list as a file. `date` writes each date, so a test can use other time zones.
func listData(_ items: [Item], at: Date, count: Int? = nil, removed: [String: Date] = [:], moved: [String: Date] = [:], date: (@Sendable (Date) -> String)? = nil) throws -> Data {
    struct Mark: Encodable { var id: String, at: Date }
    struct File: Encodable { var format = PriorityKit.handOffFormat, app = "Sample App", written: Date, count: Int, items: [Item], removed: [Mark], moved: [Mark] }
    let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
    if let date { e.dateEncodingStrategy = .custom { d, enc in var c = enc.singleValueContainer(); try c.encode(date(d)) } }
    return try e.encode(File(written: at, count: count ?? items.count, items: items, removed: removed.sorted { $0.key < $1.key }.map { Mark(id: $0, at: $1) }, moved: moved.sorted { $0.key < $1.key }.map { Mark(id: $0, at: $1) }))
}
