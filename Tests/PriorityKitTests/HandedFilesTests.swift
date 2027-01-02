import Foundation
@testable import ForemostTwoWay
import Testing
@testable import PriorityKit

/// H30 to H32: attached files come along whole, or the task stays. Every file here is made up, in a temporary folder.
@Suite(.serialized) struct HandedFilesTests {
    typealias Item = PriorityKit.HandOffItem
    /// The folder of originals, the folder beside the list, and the receiving app's own folder.
    final class Desk {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("files-\(UUID().uuidString)")
        var mine: URL { root.appendingPathComponent("Originals") }
        var left: URL { root.appendingPathComponent("Files for App") }
        var into: URL { root.appendingPathComponent("Receiver") }
        var item = Item(id: "t1", name: "Made up task")
        let one = Data("made-up notes".utf8), two = Data(repeating: 7, count: 1_100_000)
        init() throws {
            for d in [mine, left, into] { try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
            try one.write(to: mine.appendingPathComponent("notes.txt")); try two.write(to: mine.appendingPathComponent("take 1.wav"))
            item.movedAt = Date(timeIntervalSince1970: 1_797_900_000); item.attachment = true
            item.files = try ["notes.txt", "take 1.wav"].map { try PriorityKit.leaveFile(mine.appendingPathComponent($0), in: left, isLocal: { _ in true }).get() }
        }
        deinit { try? FileManager.default.removeItem(at: root) }
        func leftCopy(_ n: Int) -> URL { left.appendingPathComponent(item.files?[n].sha256 ?? "none") }
        func copy(_ copied: @escaping @Sendable (String, URL) throws -> Void = { _, _ in }, local: @escaping @Sendable (URL) -> Bool = { _ in true }, seconds: Double = 30) -> Result<PriorityKit.FilesChecked, PriorityKit.FileStop> {
            PriorityKit.copyFiles(item, from: left, into: into, isLocal: local, seconds: seconds, copied: copied)
        }
        func names(_ u: URL) -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: u.path)) ?? []).sorted() }
        var originalsAreWhole: Bool { (try? Data(contentsOf: mine.appendingPathComponent("notes.txt"))) == one && (try? Data(contentsOf: mine.appendingPathComponent("take 1.wav"))) == two }
        func receipt(_ t: PriorityKit.Taken) throws -> Data {
            let app = root.appendingPathComponent("App"); try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
            try PriorityKit.writeTaken(app: "App", taken: [t], sentCount: 1, to: app)
            return try Data(contentsOf: app.appendingPathComponent("omnifocus-taken.json"))
        }
    }
    func stop<T>(_ r: Result<T, PriorityKit.FileStop>) -> PriorityKit.FileStop.Kind? { if case .failure(let s) = r { s.kind } else { nil } }
    func stops(_ i: Item) -> PriorityKit.FileStop.Kind? { do { _ = try i.filesToCopy(); return nil } catch { return (error as? PriorityKit.FileStop)?.kind } }

    @Test func H30_everyFileIsLeftByItsChecksumAndTheListKeepsItsWords() throws {
        let d = try Desk(), files = d.item.files ?? []
        #expect(files.map(\.bytes) == [d.one.count, d.two.count] && d.names(d.left) == files.compactMap(\.sha256).sorted())
        let data = try JSONEncoder().encode(d.item); #expect(try JSONDecoder().decode(Item.self, from: data).files == files)
        #expect(try PriorityKit.leaveFile(d.mine.appendingPathComponent("notes.txt"), in: d.left, isLocal: { _ in true }).get() == files[0], "again is the same copy")
        try Data("half".utf8).write(to: d.leftCopy(0)); _ = PriorityKit.leaveFile(d.mine.appendingPathComponent("notes.txt"), in: d.left, isLocal: { _ in true })
        #expect(try Data(contentsOf: d.leftCopy(0)) == d.one, "a damaged copy is written again"); #expect(d.originalsAreWhole)
        #expect(try PriorityKit.handedFilesFolder(app: "App", beside: d.root.appendingPathComponent("For App.json")).path == d.left.path)
    }
    // Plants: LEFTOUTGOES, ANYFILENAME.
    @Test func H30_aFileLeftOutNotReadOrOnlyNamedKeepsTheTaskInOmniFocus() throws {
        let d = try Desk()
        for why in [Item.leftOut, Item.failed, Item.unsupported] { var i = d.item; i.notGiven = ["files": why]; #expect(stops(i) == .notWhole, "\(why)") }
        var named = d.item; named.files?[1].sha256 = nil; #expect(stops(named) == .notWhole)
        var bare = Item(id: "a", name: "A"); #expect(try bare.filesToCopy().isEmpty); bare.attachment = true; #expect(stops(bare) == .notWhole)
        var odd = d.item; odd.files?[0].sha256 = "00"; #expect(stops(odd) == .unclear)
    }
    @Test func H30_aNameThatCouldLeaveTheFolderStopsIt() throws {
        let d = try Desk()
        for n in ["../x", "a/b", "..", "", " ", "a:b", "a\\b", "a\nb", String(repeating: "x", count: 300)] { var i = d.item; i.files?[0].name = n; #expect(stops(i) == .unclear, "the name \(n)") }
        var two = d.item; two.files?[0].name = "TAKE 1.wav"; #expect(stops(two) == .sameName)
    }
    @Test func H30_theSameContentsUnderTwoNamesIsTwoFiles() throws {
        let d = try Desk(); var again = try #require(d.item.files?.first); again.name = "copy of notes.txt"; d.item.files?.append(again)
        #expect(try d.copy().get().files.count == 3); #expect(d.names(d.into) == ["copy of notes.txt", "notes.txt", "take 1.wav"])
    }
    @Test func H31_everyFileArrivesWholeAndTheOriginalsStay() throws {
        let d = try Desk(), into = d.into
        let r = d.copy { _, part in #expect(part.lastPathComponent.hasPrefix(".handoff-")); #expect(!FileManager.default.fileExists(atPath: into.appendingPathComponent("notes.txt").path)) }
        #expect(try r.get().proves(d.item)); #expect(d.names(d.into) == ["notes.txt", "take 1.wav"])
        #expect(try Data(contentsOf: d.into.appendingPathComponent("take 1.wav")) == d.two); #expect(d.originalsAreWhole && d.names(d.left).count == 2)
    }
    // Plant: NOREADBACK.
    @Test func H31_aCopySpoiledOnTheWayIsNeverKept() throws {
        let d = try Desk(); let r = d.copy { name, part in if name == "take 1.wav" { try Data(repeating: 8, count: 1_100_000).write(to: part) } }
        #expect(stop(r) == .damaged && d.names(d.into).isEmpty && d.originalsAreWhole)
    }
    @Test func H31_aFileMissingHalfHereDamagedOrStillInTheCloudStopsTheTask() throws {
        let missing = try Desk(); try FileManager.default.removeItem(at: missing.leftCopy(1)); #expect(stop(missing.copy()) == .missing && missing.names(missing.into).isEmpty)
        let half = try Desk(); try half.two.prefix(500).write(to: half.leftCopy(1)); #expect(stop(half.copy()) == .halfCopied && half.names(half.into).isEmpty)
        let bad = try Desk(); try Data(repeating: 9, count: 1_100_000).write(to: bad.leftCopy(1)); #expect(stop(bad.copy()) == .damaged && bad.names(bad.into).isEmpty)
        let cloud = try Desk(), far = cloud.leftCopy(1).lastPathComponent; #expect(stop(cloud.copy(local: { $0.lastPathComponent != far })) == .notHere && cloud.names(cloud.into).isEmpty)
        let link = try Desk(); try FileManager.default.removeItem(at: link.leftCopy(0)); try FileManager.default.createSymbolicLink(at: link.leftCopy(0), withDestinationURL: link.mine.appendingPathComponent("notes.txt")); #expect(stop(link.copy()) == .notAFile)
    }
    @Test func H31_aFileAlreadyThereIsNeverWrittenOver() throws {
        let d = try Desk(), his = d.into.appendingPathComponent("take 1.wav"); try Data("his".utf8).write(to: his)
        #expect(stop(d.copy()) == .sameName); #expect(try Data(contentsOf: his) == Data("his".utf8)); #expect(d.names(d.into) == ["take 1.wav"])
        // One that turns up while the copy runs: the first file had its name already, and loses it again.
        let e = try Desk(), late = e.into.appendingPathComponent("take 1.wav")
        #expect(stop(e.copy { name, _ in if name == "take 1.wav" { try Data("his".utf8).write(to: late) } }) == .sameName)
        #expect(e.names(e.into) == ["take 1.wav"]); #expect(try Data(contentsOf: late) == Data("his".utf8))
    }
    /// The gap in the first draft: a slow first try cleaned up by name, and could take the good copy of a second try. Plant: REMOVESBYNAME.
    @Test func H31_aStoppedTryRemovesOnlyTheFilesItMade() throws {
        let d = try Desk(), good = Data("a good copy from another try".utf8)
        final class Seen: @unchecked Sendable { var part: URL? }
        let seen = Seen()
        // The other file is made before the first goes away: some disks (not a Mac's) give a new file the number of one just removed.
        let other = d.root.appendingPathComponent("other"); try good.write(to: other)
        let r = d.copy { name, part in
            if name == "notes.txt" { seen.part = part; try FileManager.default.removeItem(at: part); try FileManager.default.moveItem(at: other, to: part) }
        }
        #expect(stop(r) != nil); let part = try #require(seen.part); #expect((try? Data(contentsOf: part)) == good)
    }
    @Test func H31_neverIntoACloudDriveOrAFolderThatIsNotThere() throws {
        let d = try Desk(), cloud = d.root.appendingPathComponent("Library/CloudStorage/Made up")
        #expect(stop(PriorityKit.copyFiles(d.item, from: d.left, into: cloud, isLocal: { _ in true })) == .noFolder)
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
        #expect(stop(PriorityKit.copyFiles(d.item, from: d.left, into: cloud, isLocal: { _ in true })) == .cloudFolder)
    }
    @Test func H31_aSlowDiskIsCalledOffAndLeavesNothing() async throws {
        let d = try Desk(); #expect(stop(d.copy({ _, _ in Thread.sleep(forTimeInterval: 1) }, seconds: 0.2)) == .timedOut)
        for _ in 0..<100 where !d.names(d.into).isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        #expect(d.names(d.into).isEmpty)
    }
    // Plants: FILESUNPROVEN, ANYPROOF.
    @Test func H32_thePressIsAnsweredOnlyOnceEveryFileIsChecked() throws {
        let d = try Desk(), bare = PriorityKit.Taken(d.item); #expect(bare.movedAt == nil && bare.unread == ["files"])
        #expect(PriorityKit.filesNotProven(d.item, receipt: try d.receipt(bare)) != nil)
        let proof = try d.copy().get(), whole = PriorityKit.Taken(d.item, files: proof)
        #expect(whole.movedAt == d.item.movedAt && whole.unread.isEmpty); #expect(PriorityKit.filesNotProven(d.item, receipt: try d.receipt(whole)) == nil)
        #expect(try PriorityKit.checkFiles(d.item, in: d.into, isLocal: { _ in true }).get() == proof, "after a restart")
        var press = d.item; press.movedAt = press.movedAt?.addingTimeInterval(60); #expect(PriorityKit.Taken(press, files: proof).movedAt == nil)
        var other = d.item; other.files?.removeLast(); #expect(PriorityKit.Taken(other, files: proof).movedAt == nil); #expect(PriorityKit.filesNotProven(other, receipt: try d.receipt(whole)) != nil)
        try Data("changed".utf8).write(to: d.into.appendingPathComponent("notes.txt")); #expect(stop(PriorityKit.checkFiles(d.item, in: d.into, isLocal: { _ in true })) != nil)
    }
    @Test func H32_aReceiptFromAnOlderAppProvesNothingAboutFiles() throws {
        let d = try Desk(), old = PriorityKit.Taken(id: "t1", at: .now, link: nil, movedAt: d.item.movedAt); #expect(PriorityKit.filesNotProven(d.item, receipt: try d.receipt(old)) == "the receipt does not say the files were checked")
        var named = d.item; named.files = [.init(name: "made-up.pdf")]; let t = PriorityKit.Taken(named)
        #expect(t.movedAt == nil && t.unread == ["files"], "only named, so not proved")
        var part = d.item; part.unread = ["note"]; #expect(PriorityKit.Taken(part).unread == ["files", "note"], "in order, each once")
    }

    // MARK: found by trying to break it. Each of these failed on the first version.

    /// The app was closed after some files had their names. The next press found "a file already there" and stopped, every time from then on.
    @Test func H31_afterAStopHalfwayThroughTheNamesTheNextPressFinishes() throws {
        let d = try Desk(); _ = try d.copy().get(); try FileManager.default.removeItem(at: d.into.appendingPathComponent("take 1.wav"))
        let kept = d.into.appendingPathComponent("notes.txt"), was = try FileManager.default.attributesOfItem(atPath: kept.path)[.systemFileNumber] as? NSNumber
        #expect(try d.copy().get().proves(d.item) && d.names(d.into) == ["notes.txt", "take 1.wav"]); #expect(try Data(contentsOf: d.into.appendingPathComponent("take 1.wav")) == d.two)
        #expect(try FileManager.default.attributesOfItem(atPath: kept.path)[.systemFileNumber] as? NSNumber == was, "the one that was there is the one that was there")
        var press = d.item; press.movedAt = press.movedAt?.addingTimeInterval(60); d.item = press; #expect(try d.copy().get().proves(press), "a second press with everything here")
        // A stop now takes away only what this try made, never the good one from before.
        try FileManager.default.removeItem(at: d.into.appendingPathComponent("take 1.wav")); struct Stopped: Error {}
        #expect(stop(d.copy { _, _ in throw Stopped() }) == .couldNotCopy && d.names(d.into) == ["notes.txt"])
    }
    @Test func H31_twoPressesAtOnceNeverSpoilEachOther() async throws {
        for _ in 0..<20 {
            let d = try Desk(), item = d.item, left = d.left, into = d.into
            let all = await withTaskGroup(of: Bool.self) { g in
                for _ in 0..<4 { g.addTask { (try? PriorityKit.copyFiles(item, from: left, into: into, isLocal: { _ in true }).get().proves(item)) == true } }
                return await g.reduce(into: [Bool]()) { $0.append($1) }
            }
            #expect(all == [true, true, true, true]); #expect(d.names(d.into) == ["notes.txt", "take 1.wav"])
            #expect((try? PriorityKit.checkFiles(item, in: into, isLocal: { _ in true }).get().proves(item)) == true)
        }
    }
    /// A shortcut under the name of the copy was written through, so the file it led to was changed.
    @Test func H30_whatStandsWhereTheCopyBelongsIsNeverWrittenThrough() throws {
        let d = try Desk(), his = d.root.appendingPathComponent("his.txt"), notes = d.mine.appendingPathComponent("notes.txt"); try Data("his".utf8).write(to: his)
        try FileManager.default.removeItem(at: d.leftCopy(0)); try FileManager.default.createSymbolicLink(at: d.leftCopy(0), withDestinationURL: his)
        #expect(stop(PriorityKit.leaveFile(notes, in: d.left, isLocal: { _ in true })) == .notAFile); #expect(try Data(contentsOf: his) == Data("his".utf8))
        try FileManager.default.removeItem(at: d.leftCopy(0)); try FileManager.default.createDirectory(at: d.leftCopy(0), withIntermediateDirectories: false)
        #expect(stop(PriorityKit.leaveFile(notes, in: d.left, isLocal: { _ in true })) == .notAFile)
    }
    /// A copy left earlier that is only online now was written over without a look, which waits for the cloud (G4).
    @Test func H30_aCopyThatIsOnlyOnlineIsWaitedForNotWrittenOver() throws {
        let d = try Desk(), far = d.leftCopy(0).lastPathComponent
        #expect(stop(PriorityKit.leaveFile(d.mine.appendingPathComponent("notes.txt"), in: d.left, isLocal: { $0.lastPathComponent != far })) == .notHere)
    }
    /// A step can have files too. The task was answered as whole without them.
    @Test func H32_aStepWithAFileKeepsTheWholeTask() throws {
        let d = try Desk(); var deep = Item(id: "s2", name: "Step in a step"); deep.files = d.item.files; deep.attachment = true
        var step = Item(id: "s1", name: "Step"); step.steps = [deep]; var i = Item(id: "t2", name: "Made up"); i.movedAt = d.item.movedAt; i.steps = [step]
        let t = PriorityKit.Taken(i); #expect(t.movedAt == nil && t.unread == ["files"]); #expect(stops(i) == .notWhole)
        let old = PriorityKit.Taken(id: "t2", at: .now, link: nil, movedAt: i.movedAt); #expect(PriorityKit.filesNotProven(i, receipt: try d.receipt(old)) != nil)
        i.steps = [Item(id: "s1", name: "Step")]; #expect(PriorityKit.Taken(i).movedAt == i.movedAt && stops(i) == nil)
    }
    @Test func H32_oneBrokenEntryInAReceiptHoldsUpNoOtherTask() throws {
        let d = try Desk(), good = try d.receipt(.init(d.item, files: try d.copy().get())); var file = try #require(try JSONSerialization.jsonObject(with: good) as? [String: Any])
        let taken = try #require(file["taken"] as? [Any]); file["taken"] = [["id": "t8", "at": "2027-01-08T17:00:10Z", "done": false, "files": ["00"]], ["at": 7]] + taken
        #expect(PriorityKit.filesNotProven(d.item, receipt: try JSONSerialization.data(withJSONObject: file)) == nil)
        file["taken"] = [["id": "t1", "movedAt": "2026-12-22T03:20:00Z", "files": ["00"]]]
        #expect(PriorityKit.filesNotProven(d.item, receipt: try JSONSerialization.data(withJSONObject: file)) != nil)
    }
    @Test func H32_aTaskNobodyMovedHasNoPressToAnswer() throws {
        let d = try Desk(); d.item.movedAt = nil; #expect(PriorityKit.filesNotProven(d.item, receipt: try d.receipt(.init(d.item, files: try d.copy().get()))) != nil)
    }
    /// H23: a word that can't be read is kept as it came, and it proves nothing.
    @Test func H30_aChecksumThatIsNotOneIsKeptAsItCameAndTheTaskStays() throws {
        for odd in [#""00""#, "7", #""\#(String(repeating: "A", count: 64))""#] {
            let text = #"{"id":"a","name":"A","movedAt":"2027-01-08T16:59:00Z","files":[{"name":"made-up.pdf","bytes":12,"sha256":\#(odd)}]}"#
            let i = try PriorityKit.decoder().decode(Item.self, from: Data(text.utf8)), f = try #require(i.files?.first)
            #expect(f.sha256 == nil && f.extra["sha256"] != nil && f.name == "made-up.pdf" && i.unread.isEmpty, "\(odd)"); #expect(stops(i) == .unclear); #expect(PriorityKit.Taken(i).movedAt == nil)
            #expect(try JSONDecoder().decode(Item.FileRef.self, from: JSONEncoder().encode(f)) == f)
        }
        #expect(try JSONDecoder().decode(Item.FileRef.self, from: Data(#"{"name":"a","sha256":null}"#.utf8)) == .init(name: "a"))
    }
    @Test func H31_aCloudDriveInOtherCapitalsOrBehindAShortcutIsStillOne() throws {
        let d = try Desk(), cloud = d.root.appendingPathComponent("library/cloudstorage/Made up"), link = d.root.appendingPathComponent("shortcut")
        try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true); try FileManager.default.createSymbolicLink(at: link, withDestinationURL: cloud)
        for u in [cloud, link] { #expect(stop(PriorityKit.copyFiles(d.item, from: d.left, into: u, isLocal: { _ in true })) == .cloudFolder) }
    }
    // Plant: FILESSILENT.
    @Test func H31_everyStopSaysWhichFileAndWhy() throws {
        func line<T>(_ r: Result<T, PriorityKit.FileStop>) -> String { if case .failure(let s) = r { s.line } else { "" } }
        let name = "\"take 1.wav\""
        let gone = try Desk(); try FileManager.default.removeItem(at: gone.leftCopy(1)); #expect(line(gone.copy()).contains(name) && line(gone.copy()).contains("not there yet"))
        let half = try Desk(); try half.two.prefix(500).write(to: half.leftCopy(1)); #expect(line(half.copy()).contains(name) && line(half.copy()).contains("500 of its 1100000"))
        let bad = try Desk(); try Data(repeating: 9, count: 1_100_000).write(to: bad.leftCopy(1)); #expect(line(bad.copy()).contains(name) && line(bad.copy()).contains("checksum"))
        let his = try Desk(); try Data("his".utf8).write(to: his.into.appendingPathComponent("take 1.wav")); #expect(line(his.copy()).contains(name) && line(his.copy()).contains("already"))
        let slow = try Desk(); #expect(line(slow.copy({ n, _ in if n == "take 1.wav" { Thread.sleep(forTimeInterval: 4) } }, seconds: 2)).contains(name), "the one it was at when the time was up")
        var named = his.item; named.files?[1].sha256 = nil; do { _ = try named.filesToCopy(); Issue.record("not stopped") } catch { #expect((error as? PriorityKit.FileStop)?.line.contains(name) == true) }
    }

    // MARK: names, sizes and what can stand in the way

    @Test func H30_namesOfEveryKindComeAlongAsTheyAre() throws {
        let long = String(repeating: "x", count: 251) + ".txt", wide = String(repeating: "\u{8A9E}", count: 85); #expect(long.utf8.count == 255 && wide.utf8.count == 255)
        for n in ["\u{1F3A4} take \u{1F469}\u{1F3FD}\u{200D}\u{1F3A4}.wav", "\u{5E9}\u{5DC}\u{5D5}\u{5DD}.txt", "\u{645}\u{631}\u{62D}\u{628}\u{627} 7.pdf", "caf\u{E9}.txt", "cafe\u{301}.txt", long, wide, ".hidden", "...", " a b ", "-rf", "%2F..%2F"] {
            let d = try Desk(); try d.one.write(to: d.mine.appendingPathComponent(n)); d.item.files = [try PriorityKit.leaveFile(d.mine.appendingPathComponent(n), in: d.left, isLocal: { _ in true }).get()]
            d.item = try PriorityKit.decoder().decode(Item.self, from: { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return try e.encode(d.item) }())
            let proof = try d.copy().get(); #expect(proof.files.map(\.name) == [n] && d.names(d.into) == [n], "\(n)"); #expect(try Data(contentsOf: d.into.appendingPathComponent(n)) == d.one)
            #expect(PriorityKit.filesNotProven(d.item, receipt: try d.receipt(.init(d.item, files: proof))) == nil, "\(n)")
        }
    }
    /// One accent written two ways, or other capitals, is one name on most Mac disks: the task stays, and nothing is written.
    @Test func H30_namesThatAreOneOnAMacStopTheTask() throws {
        for (a, b) in [("caf\u{E9}.txt", "cafe\u{301}.txt"), ("A.pdf", "a.pdf"), ("\u{C9}t\u{E9}.wav", "e\u{301}te\u{301}.wav"), ("stra\u{DF}e.txt", "STRASSE.txt"), ("\u{39F}\u{3A3}", "\u{3BF}\u{3C3}")] {
            let d = try Desk(); d.item.files?[0].name = a; d.item.files?[1].name = b; #expect(stops(d.item) == .sameName, "\(a) \(b)"); #expect(stop(d.copy()) == .sameName && d.names(d.into).isEmpty)
        }
    }
    @Test func H31_anEmptyFileAndThreeHundredSmallOnes() throws {
        let d = try Desk(); d.item.files = try (0..<300).map { n in
            let u = d.mine.appendingPathComponent("made-up \(n).txt"); try Data(repeating: UInt8(n % 251), count: n * 3).write(to: u)
            return try PriorityKit.leaveFile(u, in: d.left, isLocal: { _ in true }).get()
        }
        #expect(d.item.files?.first?.bytes == 0); #expect(try d.copy().get().files.count == 300 && d.names(d.into).count == 300)
        #expect(try (0..<300).allSatisfy { try Data(contentsOf: d.into.appendingPathComponent("made-up \($0).txt")) == Data(repeating: UInt8($0 % 251), count: $0 * 3) })
    }
    /// ProblemTests keeps every file in the program under 16 MB for a moment, so the big files here wait for that to be over.
    @Test func H31_aFileOfTwoHundredMegabytes() throws {
        ProblemTests.oneAtATime.lock(); defer { ProblemTests.oneAtATime.unlock() }
        let d = try Desk(), big = d.mine.appendingPathComponent("long take.wav"); try Data().write(to: big); let out = try FileHandle(forWritingTo: big)
        var piece = Data(repeating: 3, count: 1_000_000); for n in 0..<200 { piece[n] = UInt8(n); try out.write(contentsOf: piece) }; try out.close()
        d.item.files = [try PriorityKit.leaveFile(big, in: d.left, isLocal: { _ in true }).get()]
        let proof = try d.copy().get(); #expect(proof.files.first?.bytes == 200_000_000 && proof.proves(d.item) && d.names(d.into) == ["long take.wav"])
    }
    // Plant: KEEPSHALF.
    @Test func H31_aFullDiskLeavesNothingBehind() throws {
        let d = try Desk(), big = d.mine.appendingPathComponent("long take.wav"), empty = d.root.appendingPathComponent("Left again")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        try ProblemTests.oneAtATime.withLock { try Data(repeating: 5, count: 17_000_000).write(to: big); d.item.files?.append(try PriorityKit.leaveFile(big, in: d.left, isLocal: { _ in true }).get()) }
        let before = d.names(d.left)
        try ProblemTests().filled {
            #expect(stop(d.copy()) == .couldNotCopy && d.names(d.into).isEmpty, "\(d.names(d.into))")
            #expect(stop(PriorityKit.leaveFile(big, in: empty, isLocal: { _ in true })) == .couldNotCopy && d.names(empty).isEmpty, "the sender's half copy goes away too")
        }
        #expect(d.names(d.left) == before && d.originalsAreWhole); #expect(try ProblemTests.oneAtATime.withLock { try d.copy().get().files.count } == 3, "with room again it comes along")
    }
    @Test func H31_aLinkOrAFolderWhereAFileShouldBeStopsItAndIsLeftAlone() throws {
        let folder = try Desk(); try FileManager.default.removeItem(at: folder.leftCopy(1)); try FileManager.default.createDirectory(at: folder.leftCopy(1), withIntermediateDirectories: false); #expect(stop(folder.copy()) == .notAFile && folder.names(folder.into).isEmpty)
        let inside = try Desk(), dir = inside.into.appendingPathComponent("take 1.wav"); try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false); #expect(stop(inside.copy()) == .sameName && inside.names(inside.into) == ["take 1.wav"])
        // Even a shortcut to the very same words is not the file.
        for to in ["notes.txt", "nothing"] {
            let d = try Desk(), at = d.into.appendingPathComponent("notes.txt"); try FileManager.default.createSymbolicLink(at: at, withDestinationURL: d.mine.appendingPathComponent(to))
            #expect(stop(d.copy()) == .sameName && d.names(d.into) == ["notes.txt"] && d.originalsAreWhole); #expect(try FileManager.default.destinationOfSymbolicLink(atPath: at.path).hasSuffix(to)); #expect(stop(PriorityKit.checkFiles(d.item, in: d.into, isLocal: { _ in true })) == .notAFile)
        }
        let original = try Desk(), shortcut = original.mine.appendingPathComponent("shortcut"); try FileManager.default.createSymbolicLink(at: shortcut, withDestinationURL: original.mine.appendingPathComponent("notes.txt"))
        #expect(stop(PriorityKit.leaveFile(shortcut, in: original.left, isLocal: { _ in true })) == .notAFile); #expect(stop(PriorityKit.leaveFile(original.mine, in: original.left, isLocal: { _ in true })) == .notAFile)
    }
    /// Reading a list copies nothing, and a task that stops holds up no other.
    @Test func H31_readingAListCopiesNothingAndOneStoppedTaskHoldsUpNoOther() throws {
        let d = try Desk(), macs = d.root.appendingPathComponent("Macs"), home = macs.appendingPathComponent("D1/Task Manager"); try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let list = home.appendingPathComponent("For App.json"), left = try PriorityKit.handedFilesFolder(app: "App", beside: list); try FileManager.default.copyItem(at: d.left, to: left)
        var bad = d.item; bad.id = "t2"; bad.files?[0].sha256 = String(repeating: "0", count: 64); d.item.movedAt = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded()); bad.movedAt = d.item.movedAt
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; let items = String(decoding: try e.encode([bad, d.item]), as: UTF8.self)
        try Data(#"{"format":"omnifocus-handoff-v1","app":"App","written":"\#(ISO8601DateFormatter().string(from: .now))","count":2,"items":\#(items)}"#.utf8).write(to: list)
        func all() -> [String] { (FileManager.default.enumerator(atPath: d.root.path)?.allObjects as? [String] ?? []).sorted() }
        let before = all(), read = PriorityKit.readHandOff(app: "App", macs: macs, isLocal: { _ in true }), got = try #require(read)
        #expect(all() == before && PriorityKit.handOffState(app: "App", macs: macs, isLocal: { _ in true }).state == .ok(count: 2)); #expect(got.items.map(\.id) == ["t2", "t1"] && got.items[1] == d.item)
        #expect(got.items.map { stop(PriorityKit.copyFiles($0, from: left, into: d.into, isLocal: { _ in true })) } == [.missing, nil]); #expect(d.names(d.into) == ["notes.txt", "take 1.wav"])
    }
    @Test func H32_aListAndAReceiptFrom1150ReadAsBefore() throws {
        let text = #"{"id":"a","name":"A","project":"","folders":[],"tags":[],"why":"","tagged":false,"attachment":true,"movedAt":"2027-01-08T16:59:00Z"}"#
        let i = try PriorityKit.decoder().decode(Item.self, from: Data(text.utf8)), t = PriorityKit.Taken(i); #expect(i.attachment == true && i.files == nil && i.unread.isEmpty && i.extra.isEmpty)
        #expect(t.movedAt == i.movedAt && t.unread.isEmpty && t.files.isEmpty, "as 1.15.0 answers it: the sender never moves a task with only this word"); #expect(stops(i) == .notWhole)
        let d = try Desk(), old = try d.receipt(PriorityKit.Taken(id: "a", at: .now, link: nil, movedAt: i.movedAt)); #expect(!String(decoding: old, as: UTF8.self).contains("files"))
        #expect(PriorityKit.filesNotProven(i, receipt: old) != nil); var plain = i; plain.attachment = nil; #expect(PriorityKit.filesNotProven(plain, receipt: old) == nil, "a task with no files needs no word about them")
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; #expect(try JSONSerialization.jsonObject(with: e.encode(i)) as? NSDictionary == JSONSerialization.jsonObject(with: Data(text.utf8)) as? NSDictionary)
        let bare = String(decoding: try e.encode(Item.FileRef(name: "a", bytes: 1)), as: UTF8.self); #expect(!bare.contains("sha256"))
        let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Samples")
        for s in ["1.13", "1.14", "1.15", "1.16-planned"] {
            let r = try Data(contentsOf: samples.appendingPathComponent("receipt-\(s).json")); var one = d.item; one.id = "made-up-1"; one.movedAt = ISO8601DateFormatter().date(from: "2027-01-08T16:59:00Z")
            #expect(PriorityKit.filesNotProven(one, receipt: r) != nil && PriorityKit.filesNotProven(one, receipt: r) != "the receipt can't be read", "\(s)")
        }
    }
}

/// H32 the hard way: made-up orders of everything that can happen to one task's files. The receipt must never promise a file that is not whole
/// in the app's folder. Ten runs of 50 orders, one after the other so the timed tests beside it keep
/// their time; the same orders every time.
@Suite(.serialized) struct HandedFilesAnyOrderTests {
    struct Dice: RandomNumberGenerator { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) } }
    struct Stopped: Error {}
    static let local: @Sendable (URL) -> Bool = { _ in true }

    @Test(arguments: 0..<10) func H32_noOrderMakesAReceiptPromiseAFileThatIsNotWhole(_ run: Int) throws {
        var promised = 0, stopped = 0, restarts = 0
        for n in 0..<50 {
            var dice = Dice(s: UInt64(run * 50 + n) &* 7_919 &+ 20_261_230), log: [String] = []
            let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent("order-\(UUID().uuidString)"); defer { try? fm.removeItem(at: root) }
            let mine = root.appendingPathComponent("Originals"), left = root.appendingPathComponent("Files for App"), into = root.appendingPathComponent("Receiver"), app = root.appendingPathComponent("App")
            for d in [mine, left, into, app] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
            let names = Array(["one.txt", "two \u{1F3A4}.wav", "caf\u{E9}.pdf"].prefix(Int.random(in: 1...3, using: &dice)))
            func fresh() -> Data { Data((0..<Int.random(in: 0...4_000, using: &dice)).map { _ in UInt8.random(in: 0...255, using: &dice) }) }
            var originals: [String: Data] = [:], sums: [String: Data] = [:]      // what each original holds; what each checksum stands for
            for f in names { originals[f] = fresh(); try originals[f]?.write(to: mine.appendingPathComponent(f)) }
            var item = PriorityKit.HandOffItem(id: "t1", name: "Made up"), his: [String: Data] = [:], proof: PriorityKit.FilesChecked?, minute = 0.0
            item.attachment = true; item.files = names.map { .init(name: $0) }; item.movedAt = Date(timeIntervalSince1970: 1_797_900_000)
            func leave(_ f: String) throws {
                let ref = try PriorityKit.leaveFile(mine.appendingPathComponent(f), in: left, isLocal: Self.local).get(); sums[ref.sha256 ?? ""] = originals[f]
                if let at = item.files?.firstIndex(where: { $0.name == f }) { item.files?[at] = ref }
            }
            func whole(_ name: String, _ sum: String?) -> Bool { sum.flatMap { sums[$0] }.map { (try? Data(contentsOf: into.appendingPathComponent(name))) == $0 } ?? false }
            func receipt() throws {
                let t = proof.map { PriorityKit.Taken(item, files: $0) } ?? PriorityKit.Taken(item); try PriorityKit.writeTaken(app: "App", taken: [t], sentCount: 1, saved: true, to: app)
                let data = try Data(contentsOf: app.appendingPathComponent("omnifocus-taken.json")), entry = ((try JSONSerialization.jsonObject(with: data) as? [String: Any])?["taken"] as? [[String: Any]])?.first
                let said = entry?["files"] as? [[String: Any]] ?? [], all = (item.files ?? []).allSatisfy { whole($0.name ?? "", $0.sha256) }
                #expect(said.allSatisfy { whole($0["name"] as? String ?? "", $0["sha256"] as? String) }, "run \(run), order \(n): \(log)")
                if entry?["movedAt"] != nil || PriorityKit.filesNotProven(item, receipt: data) == nil { promised += 1; #expect(all && said.count == names.count, "run \(run), order \(n): \(log)") }
                else { #expect(entry?["unread"] as? [String] == ["files"], "run \(run), order \(n): \(log)") }
            }
            for _ in 0..<14 {
                let f = names.randomElement(using: &dice) ?? "", k = Int.random(in: 0..<14, using: &dice)
                switch k {
                case 0...2: log.append("left"); for f in names { try leave(f) }
                case 3: log.append("one left"); try leave(f)
                case 4: log.append("original changed"); originals[f] = fresh(); try originals[f]?.write(to: mine.appendingPathComponent(f))
                case 5: log.append("copy left spoiled"); if let s = item.files?.randomElement(using: &dice)?.sha256 { let u = left.appendingPathComponent(s), was = try? Data(contentsOf: u); try (Bool.random(using: &dice) ? was?.dropLast() ?? Data() : fresh()).write(to: u) }
                case 6: log.append("copy stopped half way"); stopped += 1; let cut = Int.random(in: 0...3_000, using: &dice)
                    if case .success(let p) = PriorityKit.copyFiles(item, from: left, into: into, isLocal: Self.local, seconds: 60, copied: { name, part in if name == f { try FileHandle(forWritingTo: part).truncate(atOffset: UInt64(cut)); throw Stopped() } }) { proof = p }
                case 7: log.append("app closed among the names"); proof = nil; restarts += 1        // Some files have their names, and a piece of another is left over.
                    if let r = item.files?.randomElement(using: &dice), let s = r.sha256, let d = sums[s], let name = r.name, his[name] == nil, !fm.fileExists(atPath: into.appendingPathComponent(name).path) { try d.write(to: into.appendingPathComponent(name)) }
                    try fresh().write(to: into.appendingPathComponent(".handoff-\(UUID().uuidString).part"))
                case 8: log.append("restarted"); restarts += 1; proof = try? PriorityKit.checkFiles(item, in: into, isLocal: Self.local).get()
                case 9: log.append("second press"); minute += 1; item.movedAt = Date(timeIntervalSince1970: 1_797_900_000 + minute * 60)
                case 10: log.append("his own file there"); if his[f] == nil, !fm.fileExists(atPath: into.appendingPathComponent(f).path) { his[f] = Data("his \(f)".utf8); try his[f]?.write(to: into.appendingPathComponent(f)) }
                default: log.append("Move"); if case .success(let p) = PriorityKit.copyFiles(item, from: left, into: into, isLocal: Self.local) { proof = p }
                }
                if k == 11 || k == 13 { log.append("receipt"); try receipt() }
                for (f, d) in his { #expect(try Data(contentsOf: into.appendingPathComponent(f)) == d, "his file was changed: \(log)") }
                for (f, d) in originals { #expect(try Data(contentsOf: mine.appendingPathComponent(f)) == d, "an original was changed: \(log)") }
            }
            // And with nothing in the way it always comes along in the end.
            let clean = root.appendingPathComponent("Clean"); try fm.createDirectory(at: clean, withIntermediateDirectories: true); for f in names { try leave(f) }
            #expect(try PriorityKit.copyFiles(item, from: left, into: clean, isLocal: Self.local).get().proves(item), "run \(run), order \(n): \(log)")
        }
        #expect(promised > 20 && stopped > 20 && restarts > 20, "\(promised) receipts promised every file, \(stopped) copies stopped, \(restarts) restarts")
        print("ANY ORDER run \(run): \(promised) receipts promised every file, \(stopped) copies stopped half way, \(restarts) restarts")
    }
}
