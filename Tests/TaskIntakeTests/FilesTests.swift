import Foundation
@testable import ForemostTwoWay
import PriorityKit
@testable import TaskIntake
import Testing

typealias Proof = PriorityKit.FilesChecked
typealias Stop = PriorityKit.FileStop

/// A made-up sender and app with real files in a temporary folder: the originals, the copies left beside the list, and the app's own folder for each task.
final class FileDesk {
    let shared: Shared, store: IntakeFileStore
    var clock = 10.0, news: [IntakeNews] = []
    init() throws {
        shared = try Shared(); store = IntakeFileStore(file: try shared.appFolder().appendingPathComponent("book.json"))
        for d in [mine, left] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    }
    var mine: URL { shared.root.appendingPathComponent("Originals") }
    var left: URL { shared.listFile().deletingLastPathComponent().appendingPathComponent("Files for Sample App") }
    func home(_ id: String) -> URL { let u = shared.root.appendingPathComponent("App files/\(id)"); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
    /// Makes a file, leaves its copy, and names it as the sender does.
    func leave(_ name: String, _ data: Data, at: [Int]? = nil) throws -> Item.FileRef {
        let u = mine.appendingPathComponent(name); try data.write(to: u)
        var f = try PriorityKit.leaveFile(u, in: left, isLocal: { _ in true }).get(); f.noteAt = at; return f
    }
    func task(_ id: String, files: [Item.FileRef], pressed: Date? = t(5), note: String = "made up note") -> Item { var i = whole(id, pressed: pressed, note: note); i.attachment = true; i.files = files; return i }
    func copy(_ i: Item, isLocal: @escaping @Sendable (URL) -> Bool = { _ in true }) -> Result<Proof, Stop> { PriorityKit.copyFiles(i, from: left, into: home(i.id), isLocal: isLocal) }
    func check(_ i: Item) -> Result<Proof, Stop> { PriorityKit.checkFiles(i, in: home(i.id), isLocal: { _ in true }) }
    /// One round with a real list and a real receipt. `files` nil: the app passes none.
    @discardableResult func round(_ items: [Item], stopsAfter: IntakeRound.Step? = nil, within: Double = 10, files: ((IntakeRecord) throws -> Proof?)?) throws -> IntakeResult? {
        clock += 1; try shared.put(listData(items, at: t(clock))); let folder = try shared.appFolder()
        return IntakeRound.walk(store: store, shows: allFields, now: t(clock + 0.5), read: { self.shared.read() }, write: { try $0.write(app: "Sample App", to: folder) }, refuse: { _ in nil }, holdsWithin: within,
                                files: files, make: { n, _ in self.news = n }, stopsAfter: stopsAfter)
    }
    var receipt: Data { get throws { try Data(contentsOf: shared.appFolder().appendingPathComponent("omnifocus-taken.json")) } }
    func entry(_ id: String) throws -> ReceiptFile.Taken? { try shared.receipt()?.taken.first { $0.id == id } }
    /// The sender may clear the task: this very press is answered, and every file in it is proved.
    func mayClear(_ i: Item) throws -> Bool { PriorityKit.filesNotProven(i, receipt: try receipt) == nil }
}

@Suite struct FilesTests {
    // The fault in 1.17 and 1.18: these lines wrote over what `Taken(item)` says. Plant: FILESPROMISED.
    @Test func H32_aTaskWhoseFilesAreNotProvedIsNotAnswered() throws {
        let d = try FileDesk(), i = d.task("a", files: [try d.leave("map.png", Data("made up map".utf8))]), plain = whole("b", pressed: t(5))
        for files in [nil, { _ in nil }, { _ in throw CocoaError(.fileNoSuchFile) }] as [((IntakeRecord) throws -> Proof?)?] {
            try d.round([i, plain], files: files); let e = try d.entry("a")
            #expect(e != nil && e?.movedAt == nil && e?.unread == ["files"], "it said the task arrived whole"); #expect(try !d.mayClear(i))
            #expect(try d.entry("b")?.movedAt == t(5) && d.entry("b")?.unread == nil, "a task with no files is answered as before")
        }
        var step = Item(id: "c1", name: "Step"); step.files = i.files; var deep = whole("c", pressed: t(5)); deep.steps = [step]
        try d.round([deep], files: { _ in nil }); #expect(try d.entry("c")?.movedAt == nil && d.entry("c")?.unread == ["files"], "a file on a step")
    }
    @Test func H32_withProofThePressIsAnsweredAndOnlyTasksWithFilesAreAsked() throws {
        let d = try FileDesk(), i = d.task("a", files: [try d.leave("map.png", Data("made up map".utf8)), try d.leave("list.pdf", Data(repeating: 4, count: 90_000))]), plain = whole("b", pressed: t(5))
        let titled = d.task("c", files: i.files ?? [], pressed: nil); var named = d.task("e", files: [.init(name: "only named.pdf")]); named.note = nil
        let proof = try d.copy(i).get(); var asked: [String] = []
        try d.round([i, plain, titled, named], files: { asked.append($0.id); return $0.id == "a" ? proof : nil })
        #expect(asked == ["a"], "a task with no files, no press, or files nobody can prove has nothing to ask for")
        #expect(try d.entry("a")?.movedAt == t(5) && d.entry("a")?.unread == nil && d.mayClear(i)); #expect(try d.entry("e")?.movedAt == nil && d.entry("e")?.unread == ["files"])
        // Proof of the files never answers for another part that can't be read.
        let r = IntakeRecord(item: i, takenAt: t(6), unreadable: ["due"]), held = IntakeReceipt(IntakeBook(records: [r]), list: list([i], at: t(7)), shows: allFields, files: { _ in proof }).taken.first
        #expect(held?.movedAt == nil && held?.unread == ["due"] && held?.files.count == 2)
    }
    @Test func H32_aLateAnswerIsNoProofAndTheTimeIsSharedWithHolds() throws {
        let d = try FileDesk(), f = try d.leave("map.png", Data("made up map".utf8)), i = d.task("a", files: [f]), j = d.task("b", files: [f]); let proofs = [i.id: try d.copy(i).get(), j.id: try d.copy(j).get()]
        var asked = 0; let start = Date()
        try d.round([i, j], within: 0.3, files: { asked += 1; Thread.sleep(forTimeInterval: 0.5); return proofs[$0.id] })
        #expect(asked == 1 && Date().timeIntervalSince(start) < 5, "the rest are not asked"); #expect(try d.entry("a")?.movedAt == nil && d.entry("b")?.movedAt == nil)
        try d.round([i, j], files: { proofs[$0.id] }); #expect(try d.mayClear(i) && d.mayClear(j), "the next round asks again")
        let late = IntakeReceipt(try #require(IntakeRound.read(d.store)), list: list([i], at: t(50)), shows: allFields, holds: { _ in Thread.sleep(forTimeInterval: 0.2); return true }, holdsWithin: 0.25,
                                 files: { Thread.sleep(forTimeInterval: 0.2); return proofs[$0.id] })
        #expect(late.taken.first { $0.id == "a" }?.movedAt == nil, "one time for both")
    }
    // Plant: TAKESFILESALWAYS.
    @Test func H34_theReceiptSaysThatFilesAreTakenOnlyWhenTheAppPassedThem() throws {
        let d = try FileDesk(), i = whole("a", pressed: t(5))
        try d.round([i], files: nil); #expect(try !PriorityKit.takesFiles(receipt: d.receipt)); #expect(try !String(decoding: d.receipt, as: UTF8.self).contains("takesFiles"), "no new word for an app that does nothing")
        try d.round([i], files: { _ in nil }); #expect(try PriorityKit.takesFiles(receipt: d.receipt), "said before any task with files comes"); #expect(try PriorityKit.conformance(file: d.receipt).isEmpty)
        var j = try #require(try JSONSerialization.jsonObject(with: d.receipt) as? [String: Any])
        for odd in ["yes", 1, ["a"], NSNull()] as [Any] { j["takesFiles"] = odd; #expect(!PriorityKit.takesFiles(receipt: try JSONSerialization.data(withJSONObject: j)), "\(odd)") }
        j["takesFiles"] = "yes"; #expect(PriorityKit.conformance(file: try JSONSerialization.data(withJSONObject: j)).contains { $0.hasPrefix("H34") }); #expect(!PriorityKit.takesFiles(receipt: Data("half".utf8)))
        // An app that names every field still does not say it.
        try d.round([i], files: nil); let keeps = Set(try d.shared.receipt()?.keeps ?? []); #expect(keeps.contains("note") && !keeps.contains("files") && !keeps.contains("takesFiles"))
    }
    /// SDK 1.18 as it is on the web answers the press of a task with files, and names no file. (The sample was written by that very version.) What keeps the
    /// task is the sender's own check, and the word that is not there.
    @Test func H34_anAppOn118AndOneThatPassesNoFilesNeverGetTheTaskCleared() throws {
        let d = try FileDesk(); var i = d.task("made-up-1", files: [try d.leave("map.png", Data("made up map".utf8), at: [3])])
        try d.round([i], files: nil); #expect(try d.entry(i.id)?.movedAt == nil && !d.mayClear(i) && !PriorityKit.takesFiles(receipt: d.receipt), "1.19, no files passed")
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent(), old = try Data(contentsOf: root.appendingPathComponent("Samples/receipt-1.18-files.json"))
        i.movedAt = ISO8601DateFormatter().date(from: "2026-12-30T16:59:00Z")
        #expect(PriorityKit.filesNotProven(i, receipt: old) == "the receipt does not say the files were checked"); #expect(!PriorityKit.takesFiles(receipt: old))
    }
    // Plant: OLDPROOF.
    @Test func H32_proofOfAnOlderPressCountsForNothingAndNothingIsCopiedTwice() throws {
        let d = try FileDesk(); var i = d.task("a", files: [try d.leave("map.png", Data("made up map".utf8))]); i.due = t(5_000); i.repeats = "FREQ=WEEKLY"
        let old = try d.copy(i).get(); try d.round([i], files: { _ in old }); #expect(try d.mayClear(i))
        let file = d.home("a").appendingPathComponent("map.png"); func number() throws -> NSNumber? { try FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? NSNumber }
        let was = try number(); try d.store.change { $0.finish("a", at: t(d.clock + 0.7)) }
        // The next turn, listed with no new press: the press held is still answered, and the files are the same.
        var next = i; next.due = t(5_000 + 10_080); try d.round([next], files: { _ in old }); #expect(try d.entry("a")?.done == false && d.mayClear(next))
        // Move is pressed for the next turn: the old proof is not for it.
        next.movedAt = t(d.clock); try d.round([next], files: { _ in old }); #expect(try d.entry("a")?.movedAt == nil && !d.mayClear(next), "proof of the last turn was taken for this press")
        try FileManager.default.removeItem(at: d.left.appendingPathComponent(try #require(i.files?.first?.sha256)))
        let new = try d.copy(next).get(); #expect(try number() == was, "it was copied again, though it was here"); try d.round([next], files: { _ in new }); #expect(try d.mayClear(next))
    }
    // Plant: PLACELOST.
    @Test func H35_placesAndChecksumsComeThroughTheListAndTheSavedBook() throws {
        let d = try FileDesk(), f = try d.leave("map.png", Data("made up map".utf8), at: [3, 9, 3]), i = d.task("a", files: [f]); try d.round([i], files: { _ in nil })
        let back = try #require(IntakeRound.read(d.store)?.record("a")); #expect(back.item.files == [f] && back.item.files?.first?.noteAt == [3, 9, 3], "the place of a picture was lost"); #expect(back.item.files?.first?.extra.isEmpty == true)
        #expect(IntakeDetails(back, locale: Locale(identifier: "en_US"), timeZone: .gmt).rows.first { $0.field == "files" }?.text == "map.png (in the note)")
        // An odd place is kept as it came, and is no reason to stop.
        let text = #"[{"id":"b","name":"B","movedAt":"2027-01-08T16:59:00Z","note":"made up","files":[{"name":"x.png","noteAt":[2,"odd",-1,2.5]},{"name":"y.png","noteAt":"here"}]}]"#
        let odd = try PriorityKit.decoder().decode([Item].self, from: Data(text.utf8))[0], r = IntakeRecord(item: odd, takenAt: t(1)), again = try JSONDecoder().decode(IntakeRecord.self, from: JSONEncoder().encode(r))
        #expect(again == r && again.item.files?[0].noteAt == [2, -1] && again.item.files?[1].noteAt == nil && again.item.unread.isEmpty); #expect(again.item.files?[0].extra["noteAt"] != nil && again.item.files?[1].extra["noteAt"] == .text("here"))
    }
    /// The app is stopped after each step, then opened again: nothing is promised that is not here, and the next round finishes.
    @Test(arguments: IntakeRound.Step.allCases) func anAppStoppedAtAnyStepOfTheRoundWithFiles(step: IntakeRound.Step) throws {
        for copied in [false, true] {
            let d = try FileDesk(), i = d.task("a", files: [try d.leave("map.png", Data("made up map".utf8), at: [1])]); if copied { _ = try d.copy(i).get() }
            let ask: (IntakeRecord) throws -> Proof? = { try? d.check($0.item).get() }
            #expect(try d.round([i], stopsAfter: step, files: ask) == nil); let said = (try? d.receipt).map { PriorityKit.filesNotProven(i, receipt: $0) == nil } ?? false; #expect(said == (copied && step == .receipt))
            #expect(try d.round([i], files: ask)?.saved == true); #expect(try d.mayClear(i) == copied); if !copied { _ = try d.copy(i).get(); try d.round([i], files: ask); #expect(try d.mayClear(i)) }
        }
    }
    /// INTAKE.md, "Attached files": the example there, word for word but for the folders.
    @Test func theExampleInTheGuideTakesFiles() throws {
        let d = try FileDesk(), task = d.task("a", files: [try d.leave("map.png", Data("made up map".utf8))]), left = d.left, clock = t(11), folder = d.home, store = d.store, shared = d.shared.root, receipts = try d.shared.appFolder()
        try d.shared.put(listData([task], at: t(10))); let shows = allFields
        // example
        func round() -> IntakeResult {
            IntakeRound.run(app: "Sample App", shared: shared, receipts: receipts, store: store, shows: shows, files: { try PriorityKit.checkFiles($0.item, in: folder($0.id)).get() }) { _, _ in }
        }
        func bring(_ task: PriorityKit.HandOffItem) -> String? {                      // only when the user pressed for it
            if case .failure(let stop) = PriorityKit.copyFiles(task, from: left, into: folder(task.id)) { return stop.line }
            _ = round(); return nil
        }
        // end of example
        _ = clock; #expect(round().saved); #expect(try !d.mayClear(task)); #expect(bring(task) == nil); #expect(try d.mayClear(task)); #expect(d.store.gate != "")
    }
}

/// A made-up pasted email: 2,000 words, three pictures in the text, one of them there twice, and a paper.
@Suite struct EmailTests {
    static let object = "\u{FFFC}"
    /// The text with a mark for each picture, or with none, and where each picture stands in it.
    static func email(marks: Bool) -> (text: String, places: [Int], words: [String]) {
        let odd = ["caf\u{E9}", "cafe\u{301}", "\u{1F469}\u{1F3FD}\u{200D}\u{1F3A4}", "\u{5E9}\u{5DC}\u{5D5}\u{5DD}", "line\r\nbreak"], words = (0..<2_000).map { (n: Int) -> String in n % 97 == 0 ? odd[n / 97 % odd.count] : "word\(n)" }
        var text = "", places: [Int] = []
        for (n, w) in words.enumerated() {
            if n == 0 || n == 700 || n == 1_300 || n == 1_999 { places.append(text.unicodeScalars.count); if marks { text += object } }
            text += w; text += n % 20 == 19 ? "\n" : " "
        }
        return (text, places, words)
    }
    static func desk(marks: Bool) throws -> (desk: FileDesk, item: Item, data: [String: Data]) {
        let d = try FileDesk(), mail = email(marks: marks), p = mail.places
        let data = ["one.png": Data(repeating: 1, count: 40_000), "two.jpg": Data(repeating: 2, count: 1_200_000), "three.gif": Data("made up".utf8), "paper.pdf": Data(repeating: 9, count: 70_001)]
        let files = try [d.leave("one.png", data["one.png"]!, at: [p[0], p[2]]), d.leave("two.jpg", data["two.jpg"]!, at: [p[1]]), d.leave("three.gif", data["three.gif"]!, at: [p[3]]), d.leave("paper.pdf", data["paper.pdf"]!)]
        return (d, d.task("mail", files: files, note: mail.text), data)
    }
    @Test(arguments: [true, false]) func aPastedEmailArrivesWithEveryWordAndEveryPictureInPlace(marks: Bool) throws {
        let (d, i, data) = try Self.desk(marks: marks), mail = Self.email(marks: marks); try d.round([i], files: { try? d.check($0.item).get() }); #expect(try !d.mayClear(i))
        _ = try d.copy(i).get(); try d.round([i], files: { try? d.check($0.item).get() }); #expect(try d.mayClear(i))
        let saved = try #require(IntakeRound.read(d.store)?.record("mail")?.item); #expect(saved.note.map { Array($0.utf8) } == Array(mail.text.utf8), "every letter")
        let shown = saved.noteWithFiles; #expect(shown.under.map(\.name) == ["paper.pdf"])
        // What a person sees, with each picture's name where it stands.
        var seen = ""; for p in shown.pieces { switch p { case .text(let s): seen += s; case .file(let f): seen += "<\(f.name ?? "")>" } }
        var want = ""; let pictures: [Int: String] = [0: "<one.png>", 700: "<two.jpg>", 1_300: "<one.png>", 1_999: "<three.gif>"]
        for (n, w) in mail.words.enumerated() { want += pictures[n] ?? ""; want += w; want += n % 20 == 19 ? "\n" : " " }
        #expect(Array(seen.unicodeScalars) == Array(want.unicodeScalars)); #expect(!seen.contains(Self.object))
        for (name, bytes) in data { #expect(try Data(contentsOf: d.home("mail").appendingPathComponent(name)) == bytes, "\(name)") }
    }
    @Test(arguments: ["missing", "half there", "damaged", "still downloading"]) func onePictureInTroubleKeepsTheWholeEmailAndIsNamed(how: String) throws {
        let (d, i, data) = try Self.desk(marks: true), sum = try #require(i.files?[1].sha256), two = d.left.appendingPathComponent(sum), good = try #require(data["two.jpg"])
        switch how {
        case "missing": try FileManager.default.removeItem(at: two)
        case "half there": try good.prefix(600_000).write(to: two)
        case "damaged": try Data(repeating: 3, count: good.count).write(to: two)
        default: break
        }
        let far = how == "still downloading"; let r = d.copy(i, isLocal: { !far || $0.lastPathComponent != sum })
        guard case .failure(let stop) = r else { Issue.record("it was taken without \(how)"); return }
        #expect(stop.file == "two.jpg" && stop.line.contains("\"two.jpg\"")); #expect(try FileManager.default.contentsOfDirectory(atPath: d.home("mail").path).isEmpty)
        try d.round([i], files: { try? d.check($0.item).get() }); #expect(try d.entry("mail")?.movedAt == nil && !d.mayClear(i)); #expect(try IntakeRound.read(d.store)?.record("mail")?.item.note == i.note, "the words are here all the same")
        try good.write(to: two); _ = try d.copy(i).get(); try d.round([i], files: { try? d.check($0.item).get() }); #expect(try d.mayClear(i), "once it is there, the next press finishes")
    }
}

/// Files left, copied, spoiled, the app stopped and opened again, second presses, next turns and receipts, in 500 made-up orders.
@Suite struct FileOrderTests {
    @Test(arguments: 0..<10) func noReceiptPromisesAFileThatIsNotWholeHere(part: Int) throws {
        var counts: [String: Int] = [:]
        for seed in part * 50..<(part + 1) * 50 {
            var r = Seeded(seed); let d = try FileDesk(); var said: [String] = [], turn = 0
            let bytes = (0..<4).map { n in Data("made up \(seed) \(n)".utf8) + Data(repeating: UInt8(n), count: Int.random(in: 0..<3_000, using: &r)) }
            func ref(_ n: Int) throws -> Item.FileRef { let f = try d.leave("file \(n).png", bytes[n], at: r.one(in: 2) ? [n] : nil); return f }
            var item = d.task("a", files: try [ref(0), ref(1)]); item.repeats = "FREQ=WEEKLY"; item.due = t(5_000)
            for n in 0..<2 where r.one(in: 2) { try FileManager.default.removeItem(at: d.left.appendingPathComponent(item.files![n].sha256!)) }
            var proof: Proof?; func count(_ w: String) { counts[w, default: 0] += 1; said.append(w) }
            struct Stopped: Error {}
            for _ in 0..<14 {
                switch Int.random(in: 0..<9, using: &r) {
                case 0: let n = Int.random(in: 0..<item.files!.count, using: &r), k = Int(item.files![n].name!.dropFirst(5).prefix(1))!; try bytes[k].write(to: d.left.appendingPathComponent(item.files![n].sha256!)); count("left")
                case 1: let f = r.pick(item.files!); try Data("half".utf8).write(to: d.left.appendingPathComponent(f.sha256!)); count("spoiled at the sender")
                case 2, 3: if case .success(let p) = d.copy(item) { proof = p; count("copied") } else { count("did not copy") }
                case 4:  // The app is closed after some copies got their names, or in the middle of one.
                    let at = Int.random(in: 0..<2, using: &r); nonisolated(unsafe) var seen = 0
                    _ = PriorityKit.copyFiles(item, from: d.left, into: d.home("a"), isLocal: { _ in true }, seconds: 20) { _, _ in seen += 1; if seen > at { throw Stopped() } }
                    let f = item.files![0], k = Int(f.name!.dropFirst(5).prefix(1))!, u = d.home("a").appendingPathComponent(f.name!); if r.one(in: 2), !FileManager.default.fileExists(atPath: u.path) { try bytes[k].write(to: u) }
                    try Data("half".utf8).write(to: d.home("a").appendingPathComponent(".handoff-x.part")); proof = nil; count("stopped")
                case 5: proof = nil; count("opened again")
                case 6: item.movedAt = t(d.clock + 0.2); count("second press")
                case 7: turn += 1; item.due = t(5_000 + Double(turn) * 10_080); if r.one(in: 2) { item.movedAt = t(d.clock + 0.2) }; if r.one(in: 3) { item.files = try [ref(0), ref(2)] + (r.one(in: 2) ? [ref(3)] : []) }
                    try d.store.change { $0.finish("a", at: t(d.clock + 0.6)) }; count("next turn")
                default: if let f = item.files?.last, r.one(in: 2) { try? Data("changed".utf8).write(to: d.home("a").appendingPathComponent(f.name!)); count("spoiled here"); if case .success(let p) = d.check(item) { proof = p } else { proof = nil } }
                }
                // A receipt after every step, now and then stopped, with proof kept from before or looked for now.
                let kept = proof, looks = r.one(in: 2), before = try? d.receipt
                let out = try d.round([item], stopsAfter: r.one(in: 5) ? r.pick(IntakeRound.Step.allCases) : nil, files: { looks ? try d.check($0.item).get() : kept })
                // Only a receipt written now: one from before may name a file that was spoiled since.
                let now = try? d.receipt; guard out?.saved == true || now != before, now != nil, let e = try d.entry("a"), let press = e.movedAt else { continue }
                counts["promised", default: 0] += 1; let held = try #require(IntakeRound.read(d.store)?.record("a")?.item)
                if press != held.movedAt { Issue.record("order \(seed): it answers another press after \(said.joined(separator: ", "))") }
                for f in held.files ?? [] {
                    let k = Int(f.name!.dropFirst(5).prefix(1))!, here = try? Data(contentsOf: d.home("a").appendingPathComponent(f.name!))
                    if here != bytes[k] { Issue.record("order \(seed): a file that is not whole was promised after \(said.joined(separator: ", "))") }
                }
            }
        }
        for w in ["left", "spoiled at the sender", "copied", "did not copy", "stopped", "opened again", "second press", "next turn", "spoiled here", "promised"] { #expect(counts[w, default: 0] > 20, "\(w): \(counts[w, default: 0])") }
    }
}
