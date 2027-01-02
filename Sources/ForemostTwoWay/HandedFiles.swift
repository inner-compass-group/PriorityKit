import CryptoKit
import Foundation
#if canImport(PriorityKit)
import PriorityKit
#endif

/// SDK 1.19 (H30 to H32): the attached files of a task that is moved. Reading a list copies nothing. Only `copyFiles` copies, for one task, on the
/// person's own press. Nothing here changes, moves or deletes an original, or a file it did not make itself.
public extension PriorityKit {
    /// Why a task's files stopped. `line` is one sentence to show the user.
    struct FileStop: Error, Equatable, Sendable {
        /// `notHere`: only in the cloud so far. `notAFile`: a folder, a package or a shortcut. `notWhole`: the sender named a file it could not send.
        public enum Kind: String, Sendable { case missing, damaged, halfCopied, sameName, notWhole, notHere, notAFile, unclear, noFolder, cloudFolder, couldNotCopy, timedOut }
        public var kind: Kind, file: String?, why: String
        public init(_ kind: Kind, _ file: String?, _ why: String) { self.kind = kind; self.file = file; self.why = why }
        /// Planted fault: OFP_PLANT_FILESSILENT.
        public var line: String {
            let named = ProcessInfo.processInfo.environment["OFP_PLANT_FILESSILENT"] == nil ? file : nil
            return (named.map { "\"\($0)\"" } ?? "This task's files") + " did not come along: \(why). The original was not changed."
        }
    }
    /// One file that was checked: its name in your folder, its size and its SHA-256.
    struct CheckedFile: Codable, Equatable, Hashable, Sendable { public var name: String, bytes: Int, sha256: String }
    /// Proof that every attached file of one task was checked in your app's folder. Only `copyFiles` and `checkFiles` make one.
    struct FilesChecked: Equatable, Sendable {
        public let task: String, movedAt: Date?, files: [CheckedFile]
        internal init(task: String, movedAt: Date?, files: [CheckedFile]) { self.task = task; self.movedAt = movedAt; self.files = files }
        /// The same task, the same press of Move, the same files.
        public func proves(_ item: HandOffItem) -> Bool {
            guard let want = try? item.filesToCopy() else { return false }
            return task == item.id && movedAt == item.movedAt && files.sorted { $0.name < $1.name } == want.sorted { $0.name < $1.name }
        }
    }

    /// Where the sender leaves the files (H30): beside the list, in <shared folder>/Task Manager/Files for <App>. Each is named by its checksum.
    static func handedFilesFolder(app: String, beside list: URL) throws -> URL { try safeName(app); return list.deletingLastPathComponent().appendingPathComponent("Files for \(app)", isDirectory: true) }

    /// For the sender: leaves a copy of one file in `folder`, which must exist, and says how to name it in the item. The copy is written in place under
    /// its checksum: a cloud folder makes conflict copies of a rename, and a reader checks the sum, so half a file is never taken for a whole one.
    /// As `replace` does, a piece of a copy that was not there before goes away again when the write fails; `replace` itself holds the whole file in memory.
    static func leaveFile(_ original: URL, named name: String? = nil, kind: String? = nil, in folder: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal,
                          seconds: Double = 120) -> Result<HandOffItem.FileRef, FileStop> {
        let gate = Gate(), called = name ?? original.lastPathComponent
        return within(seconds, gate) {
            try gate.check(called)
            if let why = badName(called) { throw FileStop(.unclear, called, why) }
            try there(folder: folder); try readable(original, called, isLocal)
            let f = try digest(original, called, gate), left = folder.appendingPathComponent(f.sha256), ref = HandOffItem.FileRef(name: called, kind: kind, bytes: f.bytes, sha256: f.sha256)
            // One at a time for each copy: two tasks can hold the same file.
            return try queue(for: left).sync {
                try gate.check(called)
                let was = isThere(left)
                if was {
                    // Never written through a shortcut, and never without a look at what is there: one that is only online is asked for first (G4).
                    guard isPlain(left) else { throw FileStop(.notAFile, called, "a folder or a shortcut stands where its copy belongs") }
                    guard isLocal(left) else { try? FileManager.default.startDownloadingUbiquitousItem(at: left); throw FileStop(.notHere, called, "the copy left before is still downloading, so try again in a while") }
                    if try digest(left, called, gate) == f { return ref }
                }
                let input = try opened(original, called); defer { try? input.close() }
                var mine: Made?, whole = false; defer { if !whole { mine?.remove() } }
                do {
                    let out: FileHandle
                    if was { out = try FileHandle(forWritingTo: left) } else { let new = try Made.new(left, called, mode: 0o644); mine = new.0; out = new.1 }
                    defer { try? out.close() }
                    try pieces(input, called, gate) { try out.write(contentsOf: $0) }
                    try out.truncate(atOffset: out.offset()); try out.synchronize()
                } catch let s as FileStop { throw s } catch { throw FileStop(.couldNotCopy, called, "its copy could not be written") }
                guard try digest(left, called, gate) == f else { throw FileStop(.damaged, called, "its copy is not the same as the original") }
                whole = true
                return ref
            }
        }
    }

    /// Copies one task's attached files from `source` (`handedFilesFolder`) into `folder`, because the user pressed for it: never call it when a list arrives.
    /// Each is copied to a temporary name in `folder` and read back; only when every one has its size and checksum do they get their names. Any
    /// problem stops this task alone, and this call's own copies go away again. A file that is here already, whole, from an earlier try counts as arrived, so
    /// after a stop the next press finishes what is missing.
    /// `folder`: your app's own folder on this device, one for each task. It must exist (G5) and not be in a cloud drive. Call it from a background task (G4).
    /// If your app was closed in the middle, a ".handoff-â¦.part" may be left in it: clear those when your app starts, before any copy runs.
    static func copyFiles(_ item: HandOffItem, from source: URL, into folder: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal,
                          seconds: Double = 120) -> Result<FilesChecked, FileStop> { copyFiles(item, from: source, into: folder, isLocal: isLocal, seconds: seconds, copied: { _, _ in }) }
    /// `copied` runs after each copy and before its check, so a test can spoil a copy.
    internal static func copyFiles(_ item: HandOffItem, from source: URL, into folder: URL, isLocal: @escaping @Sendable (URL) -> Bool, seconds: Double,
                                   copied: @escaping @Sendable (_ name: String, _ temporary: URL) throws -> Void) -> Result<FilesChecked, FileStop> {
        let gate = Gate(), env = ProcessInfo.processInfo.environment
        return within(seconds, gate) {
            let files = try item.filesToCopy()
            try there(folder: folder)
            // ~/Library/Mobile Documents is iCloud Drive; ~/Library/CloudStorage is a cloud drive, Google Drive and the like.
            let path = folder.resolvingSymlinksInPath().path.lowercased() + "/"
            if path.contains("/library/mobile documents/") || path.contains("/library/cloudstorage/") {
                throw FileStop(.cloudFolder, nil, "the app's folder for them is in a cloud drive, where a temporary copy can turn into a conflict copy")
            }
            // Planted faults: OFP_PLANT_WRITESOVER (what is there is never looked at), OFP_PLANT_KEEPSHALF (copied straight to the real name, and left there after a stop).
            let over = env["OFP_PLANT_WRITESOVER"] != nil, half = env["OFP_PLANT_KEEPSHALF"] != nil
            var made: [Int: Made] = [:]
            func undo() { if !half { made.values.forEach { $0.remove() } } }
            var whole = false; defer { if !whole { undo() } }
            // Every name is looked at before anything is copied.
            let missing = try files.indices.filter { n in try over || !isHere(files[n], in: folder, gate) }
            for n in missing {
                let f = files[n], from = source.appendingPathComponent(f.sha256)
                try gate.check(f.name); try readable(from, f.name, isLocal); try sizeIsRight(from, f)
                let input = try opened(from, f.name); defer { try? input.close() }
                let (one, out) = try Made.new(folder.appendingPathComponent(half ? f.name : ".handoff-\(UUID().uuidString).part"), f.name, mode: 0o600)
                made[n] = one
                do {
                    defer { try? out.close() }
                    try pieces(input, f.name, gate) { try out.write(contentsOf: $0) }
                    try out.synchronize()
                } catch let s as FileStop { throw s } catch { throw FileStop(.couldNotCopy, f.name, "the copy could not be finished") }
                do { try copied(f.name, one.at) } catch { throw FileStop(.couldNotCopy, f.name, "the copy failed") }
                // H31: the copy is read back. Planted fault: OFP_PLANT_NOREADBACK.
                if env["OFP_PLANT_NOREADBACK"] == nil { try matches(one.at, f, gate) }
            }
            // Two presses at once: one gives its names (or takes them back) at a time, so neither counts on a file the other is about to remove.
            return try queue(for: folder.appendingPathComponent(".handoff")).sync {
                for (n, f) in files.enumerated() where made[n] == nil {
                    guard try isHere(f, in: folder, gate) else { throw FileStop(.missing, f.name, "it was taken out of the app's folder while the others were copied, so try again") }
                }
                // From here a time limit can't call it off: every file gets its name, or none of this try's keeps it.
                guard gate.begin() else { throw gate.late }
                do {
                    for n in missing where !half {
                        let f = files[n], to = folder.appendingPathComponent(f.name)
                        if let one = made[n], renameNew(one.at, to, over: over) { made[n]?.at = to; continue }
                        // Something turned up meanwhile. The same file, whole, from another press is as good as this one; any other stops the task.
                        guard try isHere(f, in: folder, gate) else { throw FileStop(.couldNotCopy, f.name, "the finished copy could not be given its name") }
                        made[n]?.remove(); made[n] = nil
                    }
                    settle(folder)
                } catch { undo(); throw error }
                whole = true
                return FilesChecked(task: item.id, movedAt: item.movedAt, files: files)
            }
        }
    }

    /// Checks files already in your folder, for example after your app was closed before it could write the receipt. Copies nothing.
    static func checkFiles(_ item: HandOffItem, in folder: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal, seconds: Double = 120) -> Result<FilesChecked, FileStop> {
        let gate = Gate()
        return within(seconds, gate) {
            let files = try item.filesToCopy()
            for f in files { let u = folder.appendingPathComponent(f.name); try gate.check(f.name); try readable(u, f.name, isLocal); try matches(u, f, gate) }
            return FilesChecked(task: item.id, movedAt: item.movedAt, files: files)
        }
    }

    /// For the sender (H32): nil when this receipt proves that every attached file of `item` arrived for this very press, else why not. A receipt that says nothing
    /// about files, as every SDK up to 1.15 writes, proves nothing.
    static func filesNotProven(_ item: HandOffItem, receipt: Data) -> String? {
        // Read loosely: one entry, or one word, that can't be read holds up no other task.
        struct Entry: Decodable {
            var id: String?, movedAt: Date?, files: [CheckedFile]?
            enum CodingKeys: String, CodingKey { case id, movedAt, files }
            init(from decoder: Decoder) throws {
                guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
                id = try? c.decode(String.self, forKey: .id); movedAt = try? c.decode(Date.self, forKey: .movedAt); files = try? c.decode([CheckedFile].self, forKey: .files)
            }
        }
        struct File: Decodable { var format: String, taken: [Entry] }
        let want: [CheckedFile]
        do { want = try item.filesToCopy() } catch { return (error as? FileStop)?.why ?? "its files can't be read" }
        guard let r = try? PriorityKit.decoder().decode(File.self, from: receipt), r.format == takenFormat else { return "the receipt can't be read" }
        guard let e = r.taken.first(where: { $0.id == item.id }) else { return "the receipt does not name this task" }
        guard let press = item.movedAt else { return "nobody pressed Move for this task" }
        guard let answered = e.movedAt, abs(answered.timeIntervalSince(press)) < 1 else { return "the receipt does not answer this press of Move" }
        if want.isEmpty { return nil }
        guard let got = e.files else { return "the receipt does not say the files were checked" }
        return got.sorted { $0.name < $1.name } == want.sorted { $0.name < $1.name } ? nil : "the receipt names different files"
    }
}

public extension PriorityKit {
    /// For the sender (H34), asked before Move is offered for a task with files: does this receipt say that the app takes them? Only a plain true counts.
    static func takesFiles(receipt: Data) -> Bool {
        struct File: Decodable { var format: String, takesFiles: Bool? }
        guard let r = try? JSONDecoder().decode(File.self, from: receipt) else { return false }
        return r.format == takenFormat && r.takesFiles == true
    }

    /// A note cut where its pictures stand (H35), to draw from top to bottom, and the files that go in a list under it. No file is ever left out: one
    /// with no place, or only places the note does not have, is in `under`.
    struct NoteWithFiles: Equatable, Sendable {
        public enum Piece: Equatable, Sendable { case text(String), file(HandOffItem.FileRef) }
        public var pieces: [Piece] = [], under: [HandOffItem.FileRef] = []
        /// The mark some apps put in the text where a picture stands (U+FFFC).
        public static let standIn: Unicode.Scalar = "\u{FFFC}"

        /// `note`: the very text the places were counted in. When the user has changed the note since, pass the files with `noteAt` nil.
        public init(note: String?, files: [HandOffItem.FileRef]) {
            let text = Array((note ?? "").unicodeScalars); var here: [Int: [HandOffItem.FileRef]] = [:]
            for f in files {
                let at = text.isEmpty ? [] : Set((f.noteAt ?? []).filter { (0...text.count).contains($0) })
                if at.isEmpty { under.append(f) }
                for p in at { here[p, default: []].append(f) }
            }
            var from = 0
            func add(to end: Int, _ pieces: inout [Piece]) { if from < end { var s = String.UnicodeScalarView(); s.append(contentsOf: text[from..<end]); pieces.append(.text(String(s))) } }
            for p in here.keys.sorted() {
                add(to: p, &pieces); pieces += here[p]!.map { .file($0) }
                // The picture stands in place of its mark. Where there is no mark it stands before the character at that place.
                from = p < text.count && text[p] == Self.standIn ? p + 1 : p
            }
            add(to: text.count, &pieces)
        }
    }
}

public extension PriorityKit.HandOffItem {
    /// The note and its files as they came, for a screen (H35).
    var noteWithFiles: PriorityKit.NoteWithFiles { .init(note: note, files: files ?? []) }
    /// H30: the attached files your app must copy before it may answer the press, or why this task can't be whole. An empty list: the task has none.
    func filesToCopy() throws -> [PriorityKit.CheckedFile] {
        typealias Stop = PriorityKit.FileStop
        let env = ProcessInfo.processInfo.environment
        // Left out on purpose stops it too: a file must never be lost with a yes. Planted fault: OFP_PLANT_LEFTOUTGOES.
        if let why = notGiven["files"] ?? notGiven["attachment"], why != Self.leftOut || env["OFP_PLANT_LEFTOUTGOES"] == nil { throw Stop(.notWhole, nil, "the sender could not send all of them (\(why))") }
        if unread.contains("files") || unread.contains("attachment") { throw Stop(.unclear, nil, "the list of them can't be read") }
        if let step = stepWithFiles { throw Stop(.notWhole, step.files?.first?.name, "it belongs to a task inside this one, and those files can't come along yet") }
        guard let files, !files.isEmpty else {
            if attachment == true { throw Stop(.notWhole, nil, "they are still in OmniFocus") }
            return []
        }
        var names = Set<String>()
        return try files.map { f in
            guard let name = f.name else { throw Stop(.unclear, nil, "one has no name") }
            if let why = PriorityKit.badName(name) { throw Stop(.unclear, name, why) }
            guard let sum = f.sha256 else { throw f.extra["sha256"] == nil ? Stop(.notWhole, name, "it is still in OmniFocus") : Stop(.unclear, name, "its checksum is not a real one") }
            guard let bytes = f.bytes, bytes >= 0, PriorityKit.isChecksum(sum) else { throw Stop(.unclear, name, "its size or checksum is not a real one") }
            // Most Mac disks take "A.pdf" and "a.pdf" for one file, and one accent written two ways. Capitals first, then small: "Ã" and "SS" are one name
            // there too. The same contents under two names is fine.
            guard names.insert(name.precomposedStringWithCanonicalMapping.uppercased().lowercased()).inserted else { throw Stop(.sameName, name, "two files have that name") }
            return .init(name: name, bytes: bytes, sha256: sum)
        }
    }
    /// The first task inside this one, at any depth, that has a file. The receipt has no place for its files, so the whole task stays (H20, H32).
    internal var stepWithFiles: Self? {
        for s in steps ?? [] { if s.attachment == true || s.files?.isEmpty == false { return s }; if let deep = s.stepWithFiles { return deep } }
        return nil
    }
}

// MARK: the work itself

extension PriorityKit {
    /// A name that could leave the folder, or can't be a file's name. Planted fault: OFP_PLANT_ANYFILENAME.
    static func badName(_ n: String) -> String? {
        if ProcessInfo.processInfo.environment["OFP_PLANT_ANYFILENAME"] != nil { return nil }
        if n.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || n == "." || n == ".." { return "it has no usable name" }
        if n.utf8.count > 255 { return "its name is too long" }
        return n.unicodeScalars.contains { "/:\\".unicodeScalars.contains($0) || $0.value < 32 || $0.value == 127 } ? "its name holds a character that is not allowed" : nil
    }
    /// 64 lowercase hex digits.
    static func isChecksum(_ s: String) -> Bool { s.utf8.count == 64 && s.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } }
    /// Something is there, a broken shortcut included.
    fileprivate static func isThere(_ u: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: u.path)) != nil }
    /// One plain file, not a folder, a package or a shortcut.
    fileprivate static func isPlain(_ u: URL) -> Bool { (try? FileManager.default.attributesOfItem(atPath: u.path))?[.type] as? FileAttributeType == .typeRegular }
    /// False: nothing has this file's name in the app's folder. True: this very file is there, whole. Anything else with its name stops the task.
    fileprivate static func isHere(_ f: CheckedFile, in folder: URL, _ gate: Gate) throws -> Bool {
        let u = folder.appendingPathComponent(f.name)
        guard isThere(u) else { return false }
        try gate.check(f.name)
        do { if isPlain(u) { try matches(u, f, gate); return true } } catch let s as FileStop where s.kind == .timedOut { throw s } catch {}
        throw FileStop(.sameName, f.name, "a file with that name is already in the app's folder, and it was not written over")
    }
    fileprivate static func there(folder: URL) throws {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else { throw FileStop(.noFolder, nil, "the folder for them is not there") }
    }
    /// A plain file that is on this device. Never follows a shortcut, never opens a file that is only in the cloud (G4).
    fileprivate static func readable(_ u: URL, _ name: String, _ isLocal: (URL) -> Bool) throws {
        guard isThere(u) else { throw FileStop(.missing, name, "it is not there yet, or can't be reached") }
        guard isPlain(u) else { throw FileStop(.notAFile, name, "it is a folder, a package or a shortcut, not one file") }
        guard isLocal(u) else { try? FileManager.default.startDownloadingUbiquitousItem(at: u); throw FileStop(.notHere, name, "it is still downloading, so try again in a while") }
    }
    fileprivate static func sizeIsRight(_ u: URL, _ f: CheckedFile) throws {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: u.path))?[.size] as? NSNumber else { throw FileStop(.missing, f.name, "it is not there") }
        if size.intValue < f.bytes { throw FileStop(.halfCopied, f.name, "only \(size.intValue) of its \(f.bytes) bytes are there") }
        if size.intValue > f.bytes { throw FileStop(.damaged, f.name, "it has \(size.intValue) bytes, and \(f.bytes) were listed") }
    }
    fileprivate static func matches(_ u: URL, _ f: CheckedFile, _ gate: Gate) throws {
        try sizeIsRight(u, f)
        guard try digest(u, f.name, gate) == f else { throw FileStop(.damaged, f.name, "its checksum is wrong") }
    }
    fileprivate static func opened(_ u: URL, _ name: String) throws -> FileHandle {
        guard let h = try? FileHandle(forReadingFrom: u) else { throw FileStop(.couldNotCopy, name, "it can't be opened") }
        return h
    }
    /// Size and SHA-256, a piece at a time, so a long recording never fills the memory.
    fileprivate static func digest(_ u: URL, _ name: String, _ gate: Gate) throws -> CheckedFile {
        let input = try opened(u, name); defer { try? input.close() }
        var hash = SHA256(), bytes = 0
        do { try pieces(input, name, gate) { hash.update(data: $0); bytes += $0.count } }
        catch let s as FileStop { throw s } catch { throw FileStop(.couldNotCopy, name, "it can't be read") }
        return .init(name: name, bytes: bytes, sha256: hash.finalize().map { String(format: "%02x", $0) }.joined())
    }
    /// Hands over a file a piece at a time, each let go before the next, and stops between two when the time is up.
    fileprivate static func pieces(_ input: FileHandle, _ name: String, _ gate: Gate, _ use: (Data) throws -> Void) throws {
        func next() throws -> Bool {
            guard let piece = try input.read(upToCount: 1 << 20), !piece.isEmpty else { return false }
            try gate.check(name); try use(piece)
            return true
        }
        #if canImport(Darwin)
        while try autoreleasepool(invoking: next) {}
        #else
        while try next() {}
        #endif
    }
    /// A rename that never replaces a file. A disk that can't promise that gets a second name for the file and then loses the first, which never replaces
    /// one either; a disk that can do neither keeps the task where it was.
    fileprivate static func renameNew(_ from: URL, _ to: URL, over: Bool) -> Bool {
        if over { return rename(from.path, to.path) == 0 }
        #if canImport(Darwin)
        if renamex_np(from.path, to.path, UInt32(RENAME_EXCL)) == 0 { return true }
        guard errno == ENOTSUP else { return false }
        #endif
        guard link(from.path, to.path) == 0 else { return false }
        unlink(from.path)
        return true
    }
    /// The new names are on the disk itself before a receipt may count on them: the original can be cleared on the strength of it.
    fileprivate static func settle(_ folder: URL) {
        let fd = open(folder.path, O_RDONLY)
        guard fd >= 0 else { return }
        defer { close(fd) }
        #if canImport(Darwin)
        if fcntl(fd, F_FULLFSYNC) != -1 { return }
        #endif
        fsync(fd)
    }
    /// A file this call made, known by its number on the disk and not by its name: a slow first try must never take away the good copy a second try put there.
    fileprivate struct Made {
        var at: URL
        let number: UInt64, disk: Int64
        static func new(_ u: URL, _ name: String, mode: mode_t) throws -> (Made, FileHandle) {
            let fd = open(u.path, O_WRONLY | O_CREAT | O_EXCL, mode)
            guard fd >= 0 else { throw FileStop(.couldNotCopy, name, "the folder for its copy can't be written to") }
            var s = stat(); fstat(fd, &s)
            return (Made(at: u, number: UInt64(s.st_ino), disk: Int64(s.st_dev)), FileHandle(fileDescriptor: fd, closeOnDealloc: true))
        }
        /// Planted fault: OFP_PLANT_REMOVESBYNAME.
        func remove() {
            var s = stat()
            guard lstat(at.path, &s) == 0, (UInt64(s.st_ino) == number && Int64(s.st_dev) == disk) || ProcessInfo.processInfo.environment["OFP_PLANT_REMOVESBYNAME"] != nil else { return }
            unlink(at.path)
        }
    }
    /// Runs `work` for at most `seconds`. Stopped before any file got its name, none will; once the renames began, waits a little for how they end.
    fileprivate static func within<T: Sendable>(_ seconds: Double, _ gate: Gate, _ work: @escaping @Sendable () throws -> T) -> Result<T, FileStop> {
        let box = Answer<T>()
        _ = limited(seconds) { () -> Bool in
            do { box.put(.success(try work())) } catch { box.put(.failure(error as? FileStop ?? FileStop(.couldNotCopy, nil, "the copy failed"))) }
            return true
        }
        if let r = box.wait(0) { return r }
        return gate.callOff() ? .failure(gate.late) : box.wait(10) ?? .failure(gate.late)
    }
    fileprivate final class Answer<T: Sendable>: @unchecked Sendable {
        private let lock = NSCondition()
        private var value: Result<T, FileStop>?
        func put(_ r: Result<T, FileStop>) { lock.lock(); value = r; lock.broadcast(); lock.unlock() }
        func wait(_ seconds: Double) -> Result<T, FileStop>? {
            let end = Date().addingTimeInterval(seconds); lock.lock(); defer { lock.unlock() }
            while value == nil, seconds > 0, lock.wait(until: end) {}
            return value
        }
    }
    /// Lets a time limit call the copy off, but never halfway through the renames.
    fileprivate final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var begun = false, off = false, at: String?
        /// The file the work was at when the time was up (H31: a stop says which file).
        var late: FileStop { FileStop(.timedOut, lock.withLock { at }, "the disk did not answer in time") }
        func check(_ name: String) throws { if lock.withLock({ if !off { at = name }; return off }) { throw late } }
        func begin() -> Bool { lock.withLock { if !off { begun = true }; return begun } }
        func callOff() -> Bool { lock.withLock { if !begun { off = true }; return off } }
    }
}
