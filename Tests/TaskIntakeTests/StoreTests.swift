import Foundation
@testable import ForemostTwoWay
import PriorityKit
@testable import TaskIntake
import TaskIntakeChecks
import Testing
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

@Suite(.serialized) struct StoreTests {
    final class Faults: @unchecked Sendable { var next: IntakeFileStore.Fault?; func take() -> IntakeFileStore.Fault? { defer { next = nil }; return next } }
    func store(_ s: Shared, _ faults: Faults = Faults()) -> IntakeFileStore { var f = IntakeFileStore(file: s.root.appendingPathComponent(UUID().uuidString + ".json")); f.fault = { faults.take() }; return f }

    /// The checks any app runs, on the store that comes with the package. Plants: HALFSAVE, UNKNOWNLOST, EMPTYBOOK, SAYSSAVED and others.
    @Test func theReadyFileStorePassesTheChecks() throws {
        let s = try Shared(), faults = Faults()
        let p = TaskIntakeChecks.problems(makeEmpty: { store(s, faults) }, reopen: { var f = IntakeFileStore(file: $0.file); f.fault = { faults.take() }; return f },
                                          spoil: { let d = try Data(contentsOf: $0.file); try d.prefix(d.count - 20).write(to: $0.file) }, failNextSave: { _ in faults.next = .failsHalfWay })
        #expect(p.isEmpty)
    }

    /// The checks find stores that go wrong, one planted fault each.
    @Test func theChecksFindABadStore() throws {
        /// Any store, with one habit.
        struct Bad: IntakeStore {
            enum Habit: CaseIterable { case none, dropsExtras, wholeSeconds, oneSpelling, sorts, nothingWhenUnreadable, emptyIsNothing, keepsOldTasks, halfThenThrows, saysItSaved, dropsLaterWords, onlyInMemory }
            final class Disk { var data: Data?, memory: IntakeBook?, spoiled = false, fails = false }
            var habit: Habit, disk = Disk()
            func load() throws -> IntakeLoaded {
                if habit == .onlyInMemory { return disk.memory.map { .book($0) } ?? .nothingYet }
                if disk.spoiled { if habit == .nothingWhenUnreadable { return .nothingYet }; throw CocoaError(.fileReadCorruptFile) }
                guard let d = disk.data else { return .nothingYet }
                let b = try JSONDecoder().decode(IntakeBook.self, from: d); return habit == .emptyIsNothing && b.records.isEmpty ? .nothingYet : .book(b)
            }
            func save(_ book: IntakeBook) throws {
                var b = book
                for i in b.records.indices {
                    if habit == .dropsExtras { b.records[i].extras = [:] }
                    if habit == .wholeSeconds { b.records[i].takenAt = Date(timeIntervalSince1970: b.records[i].takenAt.timeIntervalSince1970.rounded(.down)) }
                    if habit == .oneSpelling { b.records[i].item.name = b.records[i].item.name.precomposedStringWithCanonicalMapping }
                    if habit == .dropsLaterWords { b.records[i].later = [:]; b.records[i].item.extra = [:] }
                }
                if habit == .sorts { b.records.sort { $0.id > $1.id } }
                if habit == .keepsOldTasks, let d = disk.data, let old = try? JSONDecoder().decode(IntakeBook.self, from: d) { b.records += old.records.filter { b.record($0.id) == nil } }
                if disk.fails {
                    disk.fails = false
                    if habit == .halfThenThrows { b.records.removeLast(b.records.count / 2); disk.data = try JSONEncoder().encode(b) }
                    if habit == .saysItSaved { return }
                    throw CocoaError(.fileWriteOutOfSpace)
                }
                disk.memory = b; disk.data = try JSONEncoder().encode(b); disk.spoiled = false
            }
        }
        for habit in Bad.Habit.allCases {
            let p = TaskIntakeChecks.problems(makeEmpty: { Bad(habit: habit) }, reopen: { if habit == .onlyInMemory { $0.disk.memory = nil }; return $0 }, spoil: { $0.disk.spoiled = true }, failNextSave: { $0.disk.fails = true })
            check(p.isEmpty == (habit == .none), "\(habit): \(p.count) problems")
        }
    }

    @Test func nothingSavedAndUnreadableAreDifferentAnswers() throws {
        let s = try Shared(), f = store(s)
        check(try f.load() == .nothingYet, "no file yet")
        for bad in ["", "{}", "[]", #"{"format": "priority-intake-v1"}"#, #"{"format": "priority-intake-v2", "records": []}"#, #"{"format": "priority-intake-v1", "records": [{"item": {"id": "a", "name": "A", "note": 7}, "takenAt": 1}]}"#] {
            try Data(bad.utf8).write(to: f.file); #expect(throws: IntakeFileError.unreadable) { try f.load() }
        }
        #expect(throws: IntakeFileError.noFolder) { try IntakeFileStore(file: s.root.appendingPathComponent("gone/book.json")).load() }
        try FileManager.default.createDirectory(at: s.root.appendingPathComponent("folder.json"), withIntermediateDirectories: true)
        #expect(throws: IntakeFileError.unreadable) { try IntakeFileStore(file: s.root.appendingPathComponent("folder.json")).load() }
    }

    /// Cut at every byte, a saved book is an error and never a smaller book.
    @Test func aBookCutShortAnywhereIsUnreadable() throws {
        let s = try Shared(), f = store(s); try f.save(IntakeBook().after(list([whole("a", pressed: t(1)), title("b")], at: t(2))))
        let d = try Data(contentsOf: f.file); var read = 0
        for n in 0..<d.count { try d.prefix(n).write(to: f.file); if (try? f.load()) != nil { read += 1 } }
        check(d.count > 500 && read == 0, "\(read) of \(d.count) cut books were read")
    }

    /// Plant: OFP_PLANT_INTAKE_HALFSAVE=1.
    @Test func aSaveThatFailsOrIsStoppedNeverLeavesHalfAFile() throws {
        for fault in [IntakeFileStore.Fault.failsHalfWay, .stopsHalfWay, .stopsBeforeSwap] {
            let s = try Shared(), faults = Faults(), f = store(s, faults), old = IntakeBook().after(list([whole("a", pressed: t(1))], at: t(2)))
            faults.next = fault; try? f.save(old); check(try f.load() == .nothingYet, "the very first save: nothing, not half")
            try f.save(old); faults.next = fault; try? f.save(old.after(list([title("b"), title("c")], at: t(3))))
            check((try? f.load()) == .book(old), "the old book is there, whole")
            let new = old.after(list([title("b")], at: t(4))); try f.save(new); check(try f.load() == .book(new), "and the next save works")
            check(try FileManager.default.contentsOfDirectory(atPath: s.root.path).count == 1, "with nothing left beside it")
        }
    }

    /// A real full disk, as far as a test can have one: this process may write no file past 16 MB while the save runs. No stand-in.
    @Test func aRealFullDiskNeverCostsTheSavedBook() throws {
        let s = try Shared(), f = store(s), old = IntakeBook().after(list([whole("a", pressed: t(1))], at: t(2)))
        try f.save(old)
        let big = old.after(list([whole("a", pressed: t(3), note: String(repeating: "x", count: 17_000_000))], at: t(4)))
        signal(SIGXFSZ, SIG_IGN)
        #if canImport(Glibc)
        let kind = __rlimit_resource_t(RLIMIT_FSIZE.rawValue)
        #else
        let kind = RLIMIT_FSIZE
        #endif
        var was = rlimit(); getrlimit(kind, &was); var small = was; small.rlim_cur = 16_000_000
        try #require(setrlimit(kind, &small) == 0)
        var threw = false; do { try f.save(big) } catch { threw = true }
        setrlimit(kind, &was)
        check(threw && (try? f.load()) == .book(old), "it says so, and the old book is there")
        try f.save(big); check((try? f.load()) == .book(big), "with room again it saves")
    }

    /// Plant: OFP_PLANT_INTAKE_UNKNOWNLOST=1.
    @Test func wordsFromALaterVersionAreKept() throws {
        let s = try Shared(), f = store(s)
        try Data(#"{"format":"priority-intake-v1","mood":"calm","records":[{"came":[],"color":{"r":0.1,"deep":[1,null,true,18446744073709551615,-7,1e300,12345678901234567.891]},"item":{"id":"a","name":"Made up","energy":"low"},"onlyCopy":false,"savedAt":5.5,"takenAt":5.5}],"givenBack":[{"at":1.25,"id":"b","why":"x","who":"me"}]}"#.utf8).write(to: f.file)
        let r = IntakeRound.run(store: f, shows: allFields, now: t(3), read: { IntakeReading(list([whole("a", pressed: t(1))], at: t(2))) }, write: { _ in }, make: { _, b in b.made("a", ownID: "own") })
        check(r.stopped == nil && r.newer == 1, "the round runs")
        let j = try JSONSerialization.jsonObject(with: Data(contentsOf: f.file)) as? [String: Any], one = (j?["records"] as? [[String: Any]])?.first, deep = (one?["color"] as? [String: Any])?["deep"] as? [Any]
        check(j?["mood"] as? String == "calm" && (one?["item"] as? [String: Any])?["energy"] as? String == "low" && ((j?["givenBack"] as? [[String: Any]])?.first)?["who"] as? String == "me", "in the book, the task and a given back entry")
        check(deep?.count == 7 && deep?[1] is NSNull && (deep?[3] as? NSNumber)?.uint64Value == .max && (one?["color"] as? [String: Any])?["r"] as? Double == 0.1, "with their values")
        check(try String(decoding: Data(contentsOf: f.file), as: UTF8.self).contains("12345678901234567.891"), "to the last digit")
    }
}
