import Foundation
@testable import ForemostTwoWay
import PriorityKit
@testable import TaskIntake
import Testing

/// Made-up tasks, the same ones every time for the same seed.
struct MadeUpTasks {
    static let words = ["Finish the bridge", "אסוף את הכרטיסים", "اتصل بالاستوديو", "café", "cafe\u{301}", "🎹", "👩🏽‍🚀", "🇺🇳", "買い物", "\u{200F}rtl\u{202E}mark", "a\u{200B}b", "\"quoted\" \\ back/slash", "tab\tline\nnew\r\n", "\u{2028}", "e\u{0327}\u{0301}", "ﬁ", "\u{0}", "Ünï", "नमस्ते", "\u{FFFD}", "<b>&amp;</b>", "%20 {1}"]
    static let zones = [-12.0, -9.5, -7, -3.5, 0, 1, 5.5, 5.75, 9, 12.75, 14].map { Int($0 * 3600) }
    static let calendars: [Calendar.Identifier] = [.gregorian, .buddhist, .japanese, .hebrew, .islamicUmmAlQura, .persian, .coptic, .chinese]
    var r: Seeded, longNotes = true
    mutating func text(_ n: ClosedRange<Int>) -> String { (0..<Int.random(in: n, using: &r)).map { _ in r.pick(Self.words) }.joined(separator: " ") }
    mutating func maybe<T>(_ make: (inout Self) -> T) -> T? { r.one(in: 3) ? nil : make(&self) }
    /// A day picked in some calendar and time zone, on a whole second as the lists write it.
    mutating func date() -> Date {
        var c = Calendar(identifier: r.pick(Self.calendars)); c.timeZone = TimeZone(secondsFromGMT: r.pick(Self.zones)) ?? .gmt
        let near = Date(timeIntervalSince1970: 1_798_000_000 + Double(Int.random(in: -400...900, using: &r)) * 86_400)
        var p = c.dateComponents([.era, .year, .month, .day], from: near); p.hour = Int.random(in: 0...23, using: &r); p.minute = Int.random(in: 0...59, using: &r); p.second = Int.random(in: 0...59, using: &r)
        return Date(timeIntervalSince1970: (c.date(from: p) ?? near).timeIntervalSince1970.rounded(.down))
    }
    mutating func task(_ n: Int, pressed: Date?) -> Item {
        var i = Item(id: r.one(in: 5) ? "id \(n) é/🎹" : "id-\(n)", name: (n % 10 == 0 ? "\u{FEFF}" : "") + "\(n) " + text(1...5), project: maybe { $0.text(1...2) } ?? "", folders: maybe { m in (0..<3).map { _ in m.text(1...2) } } ?? [],
                     tags: maybe { m in (0..<4).map { _ in m.text(1...1) } } ?? [], why: maybe { $0.text(1...3) } ?? "", tagged: r.one(in: 2), due: maybe { $0.date() }, minutes: maybe { Int.random(in: 1...5_000, using: &$0.r) }, start: maybe { $0.date() })
        i.note = maybe { m in m.longNotes && m.r.one(in: 40) ? m.text(3_000...6_000) : m.text(0...(m.longNotes ? 30 : 6)) }; i.links = maybe { m in (0..<Int.random(in: 1...4, using: &m.r)).map { "https://example.com/\($0)?q=\(m.r.next())" } }
        i.omnifocus = maybe { _ in "omnifocus:///task/\(n)" }; i.flagged = maybe { $0.r.one(in: 2) }; i.priority = maybe { Int.random(in: 1...5, using: &$0.r) }; if i.priority != nil { i.priorityFrom = r.pick(["title", "ranking"]) }
        i.repeats = maybe { $0.r.pick(["FREQ=WEEKLY", "FREQ=MONTHLY;BYDAY=-1FR"]) }; i.attachment = maybe { $0.r.one(in: 2) }; i.planned = maybe { $0.date() }; i.movedAt = pressed
        // What SDK 1.16 added.
        if i.repeats != nil { i.repeatFrom = maybe { $0.r.pick([.done, .dates]) }; i.repeatAnchor = maybe { $0.r.pick([.due, .start, .planned]) }; i.repeatCatchUp = maybe { $0.r.one(in: 2) } }
        i.reminders = maybe { m in m.r.one(in: 2) ? [.init(at: m.date(), repeatSeconds: 60)] : [.init(minutesFromDue: Int.random(in: -500...500, using: &m.r))] }
        i.floating = maybe { $0.r.one(in: 2) }; i.doneWithSteps = maybe { $0.r.one(in: 2) }; i.inOrder = maybe { $0.r.one(in: 2) }; i.added = maybe { $0.date() }; i.changed = maybe { $0.date() }
        i.steps = maybe { m in (0..<Int.random(in: 1...3, using: &m.r)).map { k in var s = Item(id: "\(i.id) step \(k)", name: m.text(1...3)); s.place = k; s.due = m.maybe { $0.date() }; s.note = m.maybe { $0.text(0...5) }; return s } }
        if r.one(in: 2) { var own = Item.Own(); own.due = i.due; own.flagged = i.flagged; i.own = own; i.notGiven = ["availability": "unsupported"] }
        if !i.tags.isEmpty { i.tagRefs = maybe { _ in i.tags.enumerated().map { .init(id: "t\($0)", name: $1, path: ["Top"]) } } }
        i.projectId = i.project.isEmpty ? nil : maybe { _ in "p\(n % 9)" }; i.inbox = maybe { $0.r.one(in: 2) }; i.tentative = maybe { .init(id: "p", name: $0.text(1...2), kind: "project") }; i.linkedFiles = maybe { _ in ["file:///made-up/\(n)"] }
        i.extra = r.one(in: 4) ? ["laterWord": .list([.int(n), .text(text(0...3)), .null])] : [:]
        return i
    }
}

@Suite struct ManyTasksTests {
    /// 2,400 made-up tasks, seed 20261230: taken with only their titles, then moved whole, answered, cleared, and read again after the app was
    /// closed. Real files, the package's own reader and receipt. Every field is compared to the last letter.
    @Test func everyFieldOfEveryTaskComesThroughWhole() throws {
        let s = try Shared(), app = try s.appFolder(), file = s.root.appendingPathComponent("book.json"), count = 2_400
        var make = MadeUpTasks(r: Seeded(20_261_230)); let tasks = (0..<count).map { make.task($0, pressed: t(10 + Double($0 % 7))) }
        // Each date in the list is written in its own time zone.
        let zoned: @Sendable (Date) -> String = { d in
            let zone = MadeUpTasks.zones[abs(Int(d.timeIntervalSince1970)) % MadeUpTasks.zones.count]
            return zone == 0 ? d.formatted(.iso8601) : d.formatted(Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: TimeZone(secondsFromGMT: zone) ?? .gmt))
        }
        func round(_ at: Double) -> IntakeResult {
            // More time than an app gives the disk (10 seconds), so a busy machine never reads as no list.
            IntakeRound.run(store: IntakeFileStore(file: file), shows: allFields, now: t(at).addingTimeInterval(0.123456), read: { IntakeReading.read(app: "Sample App", shared: s.root, isLocal: { _ in true }, seconds: 90) },
                            write: { try $0.write(app: "Sample App", to: app, seconds: 90) }) { news, book in
                for case .new(let r) in news { book.made(r.id, ownID: "own " + r.id, ownLink: URL(string: "sampleapp://item/\(book.records.count)"), extras: ["mark": r.item.name]) }
            }
        }
        func book() -> IntakeBook { if case .book(let b)? = try? IntakeFileStore(file: file).load() { b } else { IntakeBook() } }
        func wrong(_ b: IntakeBook) -> Int { zip(b.records, tasks).filter { !same($0.item, $1) || $0.extras != ["mark": $1.name] || $0.ownID != "own " + $1.id }.count + abs(b.records.count - count) }

        try s.put(listData(tasks.map { Item(id: $0.id, name: $0.name) }, at: t(1), date: zoned)); let first = round(2)
        check(first.stopped == nil && first.taken == count, "all taken, titles only: \(first.stopped?.why ?? "ran")")
        try s.put(listData(tasks, at: t(20), date: zoned)); let second = round(21)
        check(second.stopped == nil && second.newer == count && second.saved && second.unreadable == 0 && second.keeps == allFields, "all moved whole: \(second.stopped?.why ?? "ran")")
        check(wrong(book()) == 0, "\(wrong(book())) of \(count) tasks differ")
        let receipt = try s.receipt(), press = Dictionary(tasks.map { ($0.id, $0.movedAt) }, uniquingKeysWith: { a, _ in a })
        check(receipt?.taken.count == count && receipt?.taken.allSatisfy { press[$0.id] == $0.movedAt } == true && receipt?.saved == true && receipt?.sentCount == count, "each press is answered, once")
        try s.put(listData([], at: t(30), moved: Dictionary(tasks.map { ($0.id, t(29)) }, uniquingKeysWith: { a, _ in a }))); let third = round(31)
        check(third.stopped == nil && third.onlyCopies == count && wrong(book()) == 0 && book().forYourFeed.count == count, "all cleared there, and all here, whole")
        // The details list writes every one of them, in many places and calendars.
        var short = 0, missing = Set<String>(); let places = ["en_US", "ar_EG", "th_TH", "he_IL", "ja_JP@calendar=japanese", "fa_IR", "de_DE"].map { Locale(identifier: $0) }
        for (n, r) in book().records.enumerated() where n % 4 == 0 {
            let d = IntakeDetails(r, locale: places[n % places.count], timeZone: TimeZone(secondsFromGMT: MadeUpTasks.zones[n % 11]) ?? .gmt)
            let shown = Set(d.rows.map { IntakeParts.part(of: $0.field) }).union(["own", "folders", IntakeParts.repeatHow] + r.item.extra.keys)
            if !r.item.parts.subtracting(shown).isEmpty || d.rows.contains(where: \.isUnreadable) { short += 1 ; missing.formUnion(r.item.parts.subtracting(shown)) }
        }
        check(short == 0, "\(short) tasks had a row too few or too many: \(missing.sorted())")
    }
}
