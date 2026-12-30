import Foundation
@testable import ForemostTwoWay
import Testing
@testable import PriorityKit

/// Bad moments that 1.15.0 handles well. These pass before and after the fixes.
@Suite(.serialized) struct BadMomentTests {
    static func some(_ n: Int, seed: UInt64) -> [MadeUp] { var m = TaskMaker(seed: seed); return (0..<n).map { var t = m.task($0); t.note = t.note.map { String($0.prefix(40)) }; t.tags = Array(t.tags.prefix(3)); return t } }

    /// Cut short at every byte: never read as a shorter list.
    @Test func aFileCutShortAnywhereIsNeverReadAsAShorterOne() throws {
        let s = try Shared(), tasks = Self.some(3, seed: 7), hand = try ListFile.data(tasks.map(\.handOff))
        for n in 0..<hand.count { try s.put(hand.prefix(n), "For S.json"); if s.handOff() != nil { Issue.record("a hand-off cut at \(n) was read") } }
        let feed = try PriorityKit.feed(app: "S", items: tasks.map(\.item), seq: 1)
        for n in 0..<feed.count where PriorityKit.torn(feed.prefix(n)) == nil { Issue.record("a feed cut at \(n) passed") }
        let asks = try PriorityKit.changesFile(app: "S", changes: tasks.map { .init(op: $0.id, kind: .complete, id: $0.id) }, accepts: [.complete])
        for n in 0..<asks.count { try s.put(asks.prefix(n), "Actions for S.json"); if PriorityKit.readChanges(app: "S", macs: s.root, isLocal: { _ in true }) != nil { Issue.record("requests cut at \(n) were read") } }
    }
    /// 2,000 lists with one damaged byte. It never crashes, and prints how many read as something else with no word from the checker: these files carry
    /// no checksum of their contents, by design.
    @Test func oneDamagedByte() throws {
        var r = Seeded(99), refused = 0, unchanged = 0, told = 0, silent = 0
        let s = try Shared(), sent = Self.some(3, seed: 8).map(\.handOff), good = try ListFile.data(sent, written: Date(timeIntervalSince1970: 1_798_600_000))
        for _ in 0..<2_000 {
            var d = good; let at = r.int(0...d.count - 1); d[at] = d[at] ^ UInt8(1 << r.int(0...7)); try s.put(d, "For S.json")
            guard let list = s.handOff() else { refused += 1; continue }
            if list.items == sent { unchanged += 1 } else if !PriorityKit.conformance(file: d).isEmpty { told += 1 } else { silent += 1 }
        }
        print("DAMAGED BYTE: refused \(refused), no effect \(unchanged), changed and the checker says so \(told), changed and nothing says so \(silent)")
        #expect(refused + unchanged + told + silent == 2_000)
    }
    /// 40 writes of one feed from many threads: whole, right, and numbered upward.
    @Test func manyWritesAtOnceLeaveOneWholeFile() throws {
        let s = try Shared(), app = s.app, tasks = Self.some(20, seed: 9).map(\.item), group = DispatchGroup()
        for n in 0..<40 { group.enter(); Thread.detachNewThread { try? PriorityKit.writeFeed(app: "S", items: Array(tasks.prefix(n % 20 + 1)), to: app, seconds: 60); group.leave() } }
        group.wait()
        let d = try Data(contentsOf: app.appendingPathComponent("S priorities.json"))
        #expect(PriorityKit.conformance(file: d).isEmpty && PriorityKit.torn(d) == nil)
    }
    /// The same task taken twice is refused, and nothing is written over.
    @Test func theSameTaskTakenTwiceIsRefused() throws {
        let s = try Shared(), i = Self.some(1, seed: 10)[0].handOff
        #expect(throws: PriorityKit.KitError.self) { try PriorityKit.writeTaken(app: "S", taken: [.init(i), .init(i)], sentCount: 1, to: s.app) }
        #expect(!FileManager.default.fileExists(atPath: s.app.appendingPathComponent("omnifocus-taken.json").path))
    }
    /// An old copy answers the old press of Move, never the new one (H13).
    @Test func anOldReceiptAnswersOnlyTheOldPress() throws {
        let s = try Shared(); var i = PriorityKit.HandOffItem(id: "a", name: "Made up"); i.movedAt = Date(timeIntervalSince1970: 1_797_000_000); let saved = i
        i.movedAt = Date(timeIntervalSince1970: 1_797_000_060); i.note = "added later"; try s.put(ListFile.data([i]), "For S.json")
        try PriorityKit.writeTaken(app: "S", taken: [.init(id: "a", at: .now, link: nil, movedAt: saved.movedAt)], sentCount: 1, keeps: [.note], saved: true, to: s.app)
        let row = try s.receipt["taken"] as? [[String: Any]]
        #expect(PriorityKit.date(row?.first?["movedAt"]) == saved.movedAt && s.handOff()?.items.first?.movedAt == i.movedAt)
    }
    /// 500 made-up sets of lists on three devices, each task pressed at its own time: the names of the folders never change what is read.
    @Test func theOrderOfTheFoldersNeverMatters() throws {
        var r = Seeded(11); let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
        for round in 0..<500 {
            var press = 0, files: [Data] = []
            for _ in 0..<3 {
                let items = ["a", "b", "c", "d"].filter { _ in r.chance(60) }.map { id -> PriorityKit.HandOffItem in
                    press += 1; var i = PriorityKit.HandOffItem(id: id, name: "Made up \(press)"); if r.chance(50) { i.movedAt = now.addingTimeInterval(-Double(press * 60 + r.int(0...40) * 86_400)) }; return i }
                files.append(try ListFile.data(items, written: now.addingTimeInterval(-Double(press * 7 + r.int(0...9_000) * 10))))
            }
            func read(_ names: [String]) throws -> [String] {
                let s = try Shared(); for (n, f) in zip(names, files) { try s.put(f, "For S.json", device: n) }
                return try #require(s.handOff()).items.map { "\($0.id) \($0.name)" }.sorted()
            }
            let one = try read(["A", "B", "C"]), two = try read(["C", "A", "B"]); if one != two { Issue.record("round \(round): \(one) or \(two)"); return }
        }
    }
    /// Two programs writing the same file. Set PK_TWO to an empty folder and start the built tests twice at once. It prints what it saw.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PK_TWO"] != nil)) func twoProgramsAtOnce() throws {
        let app = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PK_TWO"]!), tasks = Self.some(60, seed: 12).map(\.item), f = app.appendingPathComponent("S priorities.json")
        var bad = 0, threw = 0; let began = Date()
        for n in 0..<400 { do { try PriorityKit.writeFeed(app: "S", items: n % 2 == 0 ? tasks : Array(tasks.prefix(5)), to: app) } catch { threw += 1 }; if PriorityKit.torn((try? Data(contentsOf: f)) ?? Data()) != nil { bad += 1 } }
        print("TWO PROGRAMS: 400 writes, \(threw) threw, \(bad) reads found a broken file (the feed check says so), \(began.timeIntervalSince1970) to \(Date().timeIntervalSince1970)")
        #expect(threw == 0)
    }
}
