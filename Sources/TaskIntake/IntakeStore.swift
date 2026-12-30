import Foundation

/// What a store answers when asked for the book.
public enum IntakeLoaded: Equatable, Sendable {
    /// Nothing was ever saved here. Only say this when you know it: a book that is there and can't be read is an error to throw.
    case nothingYet
    case book(IntakeBook)
}

/// Where your app saves its book. Two calls, and three promises:
///   `load` throws when something is saved but can't be read. It never answers `.nothingYet` then, or every task would be taken again.
///   `save` throws when the book is not on disk, and then the book saved before it is still there, whole.
///   What `load` returns is what `save` was given, down to the last letter. `TaskIntakeChecks.problems` tests all three.
public protocol IntakeStore {
    func load() throws -> IntakeLoaded
    func save(_ book: IntakeBook) throws
    /// Rounds and changes with the same gate wait for each other. You need not write it: without it, all your books share one gate.
    var gate: String { get }
}
public extension IntakeStore { var gate: String { "" } }

extension IntakeStore {
    /// Changes the saved book outside a round: finish, give back, undo, edit. Waits for a round that is running. Throws, with the last good
    /// book kept, when the book can't be read, `body` throws, or what was read back differs.
    @discardableResult public func change<T>(_ body: (inout IntakeBook) throws -> T) throws -> T {
        try IntakeGate.alone(gate) {
            guard let old = IntakeRound.read(self) else { throw IntakeStop.bookUnreadable }
            var book = old; let out = try body(&book)
            if let stop = IntakeRound.save(book, over: old, in: self) { throw stop }
            return out
        }
    }
}

/// One round or change of a book at a time, so two never write over each other.
enum IntakeGate {
    nonisolated(unsafe) private static var locks: [String: NSLock] = [:]
    private static let all = NSLock()
    private static let here = "TaskIntake.gate"
    static func alone<T>(_ gate: String, _ work: () throws -> T) throws -> T {
        // Called from inside a round's own callback: waiting would never end.
        guard Thread.current.threadDictionary[here] == nil else { throw IntakeStop.insideARound }
        let lock = all.withLock { let l = locks[gate] ?? NSLock(); locks[gate] = l; return l }
        lock.lock(); Thread.current.threadDictionary[here] = true
        defer { Thread.current.threadDictionary[here] = nil; lock.unlock() }
        return try work()
    }
}

/// Why a file store did not read or save. Holds no path and no text from the book.
public enum IntakeFileError: Error, Equatable, Sendable { case unreadable, noFolder, notSaved }

/// A ready store: the whole book in one file. Each save is written beside it, flushed to the disk, read back, and only then swapped in, so the
/// file is always the old book or the new one, never half of either.
/// Keep it in your app's own folder on this device, never in the shared folder or a cloud drive: a swap makes conflict copies there (G5), and
/// each device keeps its own book. The folder must exist; a missing one is an error, not an empty book.
public struct IntakeFileStore: IntakeStore, Sendable {
    public let file: URL
    public var gate: String { file.standardizedFileURL.path }
    /// For the tests only: what goes wrong in the next save.
    enum Fault { case failsHalfWay, stopsHalfWay, stopsBeforeSwap }
    var fault: @Sendable () -> Fault? = { nil }
    private static let lock = NSLock()

    public init(file: URL) { self.file = file }

    public func load() throws -> IntakeLoaded {
        let data: Data
        do { data = try Data(contentsOf: file) } catch let e as CocoaError where e.code == .fileReadNoSuchFile || e.code == .fileNoSuchFile {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: file.deletingLastPathComponent().path, isDirectory: &isDir), isDir.boolValue else { throw IntakeFileError.noFolder }
            return .nothingYet
        } catch { throw IntakeFileError.unreadable }
        guard let book = try? JSONDecoder().decode(IntakeBook.self, from: data) else { throw IntakeFileError.unreadable }
        return .book(book)
    }

    public func save(_ book: IntakeBook) throws {
        let e = JSONEncoder(); e.outputFormatting = .sortedKeys
        guard let data = try? e.encode(book) else { throw IntakeFileError.notSaved }
        Self.lock.lock(); defer { Self.lock.unlock() }  // for a save outside a round
        let fault = fault()
        if Plant.halfSave.isOn { return try write(data, to: file, fault) }
        let new = file.deletingLastPathComponent().appendingPathComponent("." + file.lastPathComponent + ".new")
        do {
            try write(data, to: new, fault)
            guard (try? Data(contentsOf: new)) == data else { throw IntakeFileError.notSaved }
            if fault == .stopsBeforeSwap { return }
            guard rename(new.path, file.path) == 0 else { throw IntakeFileError.notSaved }
        } catch {
            if fault != .stopsHalfWay { try? FileManager.default.removeItem(at: new) }
            throw IntakeFileError.notSaved
        }
    }

    private func write(_ data: Data, to url: URL, _ fault: Fault?) throws {
        do {
            try Data().write(to: url)
            let h = try FileHandle(forWritingTo: url); defer { try? h.close() }
            if fault == .failsHalfWay || fault == .stopsHalfWay { try h.write(contentsOf: data.prefix(data.count / 2)); throw IntakeFileError.notSaved }
            try h.write(contentsOf: data); try h.synchronize()
        } catch { throw IntakeFileError.notSaved }
    }
}
