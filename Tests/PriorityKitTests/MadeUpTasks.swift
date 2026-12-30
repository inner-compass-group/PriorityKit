import Foundation
import ForemostTwoWay
@testable import PriorityKit

/// Numbers from a fixed seed (SplitMix64), so every run makes the same tasks on every machine.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func pick<T>(_ a: [T]) -> T { a[Int(next() % UInt64(a.count))] }
    mutating func chance(_ percent: UInt64) -> Bool { next() % 100 < percent }
    mutating func int(_ r: ClosedRange<Int>) -> Int { r.lowerBound + Int(next() % UInt64(r.upperBound - r.lowerBound + 1)) }
}

/// One made-up task with every part this package can carry. Nothing here is real.
struct MadeUp {
    var id: String, title: String, note: String?, tags: [String], folders: [String], project: String, links: [String]?
    var due: Date?, start: Date?, planned: Date?, minutes: Int?, priority: Int?, flagged: Bool?, repeats: String?, why: String, movedAt: Date?
}

struct TaskMaker {
    var r: Seeded
    init(seed: UInt64) { r = Seeded(seed) }

    static let words = ["mix", "Verse 2", "🎚️🎛️", "👩🏽‍🎤", "🇺🇸", "e\u{301}tude", "étude", "مرحبا بالعالم", "שלום עולם", "\u{202E}txet desrever\u{202C}", "日本語のタスク", "ไทย", "line\nbreak",
                        "win\r\nbreak", "old\rbreak", "tab\there", "\u{2028}sep\u{2029}", "zero\u{200B}width", "nul\u{0}byte", "\u{1B}esc", "\"quoted\"", "back\\slash", "<b>&amp;</b>", "100%", "a/b", "{1}",
                        "\u{FEFF}bom", "z\u{0335}\u{0321}a\u{0322}lgo", "𝔘𝔫𝔦", "--", "null", "true", "  spaced  ", "'; DROP TABLE"]
    static let links = ["https://example.com/a?b=c&d=e#f", "https://example.com/%F0%9F%8E%B5", "https://example.com/a%20b", "madeupapp://item/3", "madeupapp:///item/3", "file:///tmp/made%20up.txt",
                        "mailto:nobody@localhost?subject=Hi%20there", "https://xn--bcher-kva.example/", "https://user@localhost:8443/", "HTTPS://EXAMPLE.COM/Case", "data:text/plain,hi", "https://example.com/+plus+"]
    /// Clock changes, ends of days and years, a leap day, and the edges of what four digits of year can hold.
    static let dates = ["2026-03-08T01:59:59-07:00", "2026-03-08T03:00:00-06:00", "2026-11-01T01:30:00-06:00", "2026-11-01T01:30:00-07:00", "2026-03-29T00:59:59+00:00", "2026-10-25T01:00:00+00:00",
                        "2026-12-31T23:59:59-12:00", "2027-01-01T00:00:00+14:00", "2028-02-29T12:00:00+05:45", "2026-04-05T02:30:00+10:30", "1970-01-01T00:00:00Z", "1969-12-31T23:59:59Z", "2038-01-19T03:14:08Z",
                        "1900-02-28T00:00:00Z", "9999-12-31T23:59:59Z", "2026-06-15T00:00:00+05:30"]

    mutating func text(_ most: Int) -> String { (0..<r.int(1...most)).map { _ in r.pick(Self.words) }.joined(separator: r.pick([" ", "", "\n", ", "])) }
    mutating func date() -> Date {
        if r.chance(60) { return PriorityKit.date(r.pick(Self.dates))! }
        return Date(timeIntervalSince1970: Double(r.int(1_700_000_000...1_900_000_000)))
    }
    mutating func number() -> Int { r.pick([1, 2, 45, 59, 60, 61, 1_440, 100_000, Int(Int32.max), Int(Int32.max) + 1, 9_007_199_254_740_993, Int.max]) }
    mutating func maybe<T>(_ percent: UInt64, _ make: (inout TaskMaker) -> T) -> T? { r.chance(percent) ? make(&self) : nil }

    mutating func task(_ n: Int) -> MadeUp {
        let id = "t\(n)" + (r.chance(15) ? "-" + r.pick(["é", "e\u{301}", "🎵", "שלום", "a b", "x|y", "line\nid", "\""]) : "")
        var title = text(6); if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { title = "x" }
        let note: String? = r.chance(3) ? String(repeating: r.pick(Self.words) + " ", count: 20_000) : r.chance(10) ? "" : r.chance(70) ? text(40) : nil
        let tagCount = r.chance(5) ? 500 : r.int(0...6)
        return MadeUp(id: id, title: title, note: note, tags: (0..<tagCount).map { _ in text(2) }, folders: r.chance(30) ? [text(2), text(1)] : [], project: r.chance(60) ? text(2) : "",
                      links: maybe(50) { m in (0..<m.r.int(0...4)).map { _ in m.r.pick(Self.links) } },
                      due: maybe(50) { $0.date() }, start: maybe(40) { $0.date() }, planned: maybe(40) { $0.date() }, minutes: maybe(50) { $0.number() },
                      priority: maybe(50) { $0.r.int(1...5) }, flagged: maybe(50) { $0.r.chance(50) },
                      repeats: maybe(20) { $0.r.pick(["FREQ=WEEKLY", "FREQ=MONTHLY;BYDAY=-1FR", "FREQ=DAILY;UNTIL=20270101T000000Z", "FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=29"]) },
                      why: r.chance(50) ? text(3) : "", movedAt: maybe(50) { Date(timeIntervalSince1970: Double($0.r.int(1_797_000_000...1_797_900_000))) })
    }
}

extension MadeUp {
    var handOff: PriorityKit.HandOffItem {
        var i = PriorityKit.HandOffItem(id: id, name: title, project: project, folders: folders, tags: tags, why: why, tagged: true, due: due, minutes: minutes, start: start)
        i.note = note; i.links = links; i.omnifocus = "omnifocus:///task/made-up"; i.flagged = flagged; i.priority = priority; i.priorityFrom = priority == nil ? nil : "title"
        i.repeats = repeats; i.planned = planned; i.movedAt = movedAt; i.attachment = false
        return i
    }
    /// As a source app would list it. The goal is never after the deadline (F4).
    var item: PriorityKit.Item {
        let goal: Date? = [planned, due].compactMap { $0 }.min(), address: URL? = links?.first.flatMap { URL(string: $0) }, group: String = ["A", "2", "CC"][(minutes ?? 0) % 3], rev: String = "rev-" + String(title.prefix(20))
        var i = PriorityKit.Item(id: id, title: title, priority: priority ?? 3, deadline: due, goal: goal, minutes: minutes)
        i.note = note; i.link = address; i.group = group; i.rank = minutes; i.restricted = flagged; i.rev = rev; i.start = start; i.planned = planned
        return i
    }
}

/// A made-up shared folder, thrown away after the test.
final class Shared {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("break-\(UUID().uuidString)")
    init() throws { try FileManager.default.createDirectory(at: root.appendingPathComponent("S"), withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }
    var app: URL { root.appendingPathComponent("S") }
    func put(_ data: Data, _ name: String, device: String = "D1") throws {
        let dir = root.appendingPathComponent(device).appendingPathComponent("Task Manager")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true); try data.write(to: dir.appendingPathComponent(name))
    }
    func put(_ text: String, _ name: String, device: String = "D1") throws { try put(Data(text.utf8), name, device: device) }
    func json(_ url: URL) throws -> [String: Any] { try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] ?? [:] }
    var receipt: [String: Any] { get throws { try json(app.appendingPathComponent("omnifocus-taken.json")) } }
    func handOff() -> PriorityKit.HandOffList? { PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true }) }
}
/// The hand-off list, as SPEC part 6 lays it out. The package has no call that writes one.
struct ListFile: Encodable {
    var format = "omnifocus-handoff-v1"
    var app = "S"
    var written: Date
    var count: Int
    var items: [PriorityKit.HandOffItem]
    static func data(_ items: [PriorityKit.HandOffItem], written: Date = Date()) throws -> Data {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = .sortedKeys  // the same bytes every run
        return try e.encode(ListFile(written: written, count: items.count, items: items))
    }
}
