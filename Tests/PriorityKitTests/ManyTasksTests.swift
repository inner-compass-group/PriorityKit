import Foundation
import ForemostTwoWay
import Testing
@testable import PriorityKit

/// Thousands of made-up tasks, the same every run, through every public path, each field compared before and after.
@Suite(.serialized) struct ManyTasksTests {
    static let seed: UInt64 = 20_261_230, total = 6_000, batch = 300
    static let tasks: [MadeUp] = { var m = TaskMaker(seed: seed); return (0..<total).map { m.task($0) } }()
    static var batches: [ArraySlice<MadeUp>] { stride(from: 0, to: total, by: batch).map { tasks[$0..<$0 + batch] } }
    func same(_ a: String?, _ b: String?) -> Bool { a.map { Array($0.utf8) } == b.map { Array($0.utf8) } }   // byte for byte: Swift's == calls é and e + accent the same

    @Test func theSameSeedMakesTheSameTasks() {
        var a = TaskMaker(seed: Self.seed), b = TaskMaker(seed: Self.seed)
        for n in 0..<500 { #expect(String(describing: a.task(n)) == String(describing: b.task(n))) }
    }
    /// Hand-off list, read, saved by the app, read again (twice, as a refresh does), receipt.
    @Test func everyPartOfAHandOffComesThrough() throws {
        var checked = 0
        for b in Self.batches {
            let s = try Shared(), sent = b.map(\.handOff); try s.put(ListFile.data(sent), "For S.json")
            var got: [PriorityKit.HandOffItem] = []
            for pass in 0..<2 {
                let list = try #require(s.handOff()); #expect(list.count == sent.count && list.items.count == sent.count && list.removed.isEmpty)
                got = list.items
                for (x, y) in zip(sent, got) where !(x == y && same(x.id, y.id) && same(x.name, y.name) && same(x.note, y.note) && zip(x.tags, y.tags).allSatisfy({ same($0, $1) })) {
                    Issue.record("pass \(pass): \(x.id.debugDescription) changed")
                }
                // The app saves its copy and the list is written again from it.
                try s.put(ListFile.data(got), "For S.json")
            }
            try PriorityKit.writeTaken(app: "S", taken: got.map { .init($0, at: Date(timeIntervalSince1970: 1_797_950_000), link: URL(string: "madeupapp://item/\(checked)")) }, sentCount: got.count,
                                       keeps: PriorityKit.HandOffField.allCases, saved: true, to: s.app)
            #expect(PriorityKit.conformance(file: try Data(contentsOf: s.app.appendingPathComponent("omnifocus-taken.json"))).isEmpty)
            let rows = try #require(s.receipt["taken"] as? [[String: Any]]); #expect(rows.count == sent.count)
            for (x, y) in zip(sent, rows) { #expect(same(x.id, y["id"] as? String) && PriorityKit.date(y["movedAt"]) == x.movedAt && y["link"] != nil); checked += 1 }
        }
        #expect(checked == Self.total)
    }
    /// The feed: written, read, written again.
    @Test func everyPartOfAFeedComesThrough() throws {
        for b in Self.batches {
            let s = try Shared(), sent = b.map(\.item)
            for _ in 0..<2 { try PriorityKit.writeFeed(app: "S", items: sent, to: s.app, extras: ["mine": .number(.max)]) }
            let data = try Data(contentsOf: s.app.appendingPathComponent("S priorities.json"))
            #expect(PriorityKit.conformance(file: data).isEmpty && PriorityKit.torn(data) == nil)
            let rows = try PriorityKit.decoder().decode(PriorityKit.FeedFile.self, from: data).items; #expect(rows.count == sent.count)
            for (x, y) in zip(sent, rows) {
                let note = x.note.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
                #expect(same(x.id, y.id) && same(x.title, y.title) && same(note, y.note) && x.priority == y.priority && x.deadline == y.due && x.goal == y.flagDate && x.minutes == y.minutes
                        && x.link?.absoluteString == y.link && y.group == PriorityKit.group(x.group ?? "") && x.rank == y.rank && x.restricted == y.restricted && same(x.rev, y.rev)
                        && x.start == y.start && x.planned == y.planned, "\(x.id.debugDescription)")
            }
        }
    }
    /// Requests that change a task, there and back, and each answered once.
    @Test func everyRequestComesThrough() throws {
        for b in Self.batches {
            let s = try Shared()
            let sent = b.enumerated().map { n, t -> PriorityKit.Change in
                switch n % 5 {
                case 0: .init(op: "op-\(n)", kind: .snooze, id: t.id, at: t.movedAt ?? Date(timeIntervalSince1970: 1_797_000_000), date: t.due ?? Date(timeIntervalSince1970: 1_797_100_000))
                case 1: .init(op: "op-\(n)", kind: .plan, id: t.id, at: Date(timeIntervalSince1970: 1_797_000_000), date: t.planned, baseRev: "r")
                case 2: .init(op: "op-\(n)", kind: .estimate, id: t.id, at: Date(timeIntervalSince1970: 1_797_000_000), minutes: t.minutes ?? 5)
                case 3: .init(op: "op-\(n)", kind: .complete, id: t.id, at: Date(timeIntervalSince1970: 1_797_000_000))
                default: .init(op: "op-\(n)", kind: .reopen, id: t.id, at: Date(timeIntervalSince1970: 1_797_000_000))
                }
            }
            let dir = s.root.appendingPathComponent("D1/Task Manager"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try PriorityKit.writeChanges(app: "S", changes: sent, accepts: Set(PriorityKit.ChangeKind.allCases), to: dir)
            let read = PriorityKit.readChanges(app: "S", macs: s.root, isLocal: { _ in true }); let got = try #require(read)
            #expect(got.changes == sent)
            var applied: [String] = []
            let first = PriorityKit.answer(got.changes, answered: [], current: { _ in .init(rev: "r") }, apply: { applied.append($0.op); return nil })
            let again = PriorityKit.answer(got.changes, answered: first, current: { _ in .init(rev: "r") }, apply: { applied.append($0.op); return nil })
            #expect(applied == sent.map(\.op) && first == again)
        }
    }
    @Test func everyCalendarRequestComesThrough() throws {
        for b in Self.batches {
            let s = try Shared()
            let sent = b.map { t in PriorityKit.CalendarRequest(id: t.id, title: t.title, start: t.start ?? Date(timeIntervalSince1970: 1_797_000_000), end: (t.start ?? Date(timeIntervalSince1970: 1_797_000_000)).addingTimeInterval(3_600), place: t.project, link: URL(string: "https://example.com/1"), note: t.note) }
                .filter { $0.end < PriorityKit.date("9999-12-31T23:59:59Z")! }
            try PriorityKit.writeCalendarRequests(app: "S", items: sent, removed: ["gone"], to: s.app)
            struct File: Decodable { var items: [PriorityKit.CalendarRequest], count: Int }
            let f = try PriorityKit.decoder().decode(File.self, from: Data(contentsOf: s.app.appendingPathComponent("calendar-requests.json")))
            #expect(f.items == sent && f.count == sent.count && zip(f.items, sent).allSatisfy { same($0.note, $1.note) && same($0.title, $1.title) })
        }
    }
}
