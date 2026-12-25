import Foundation
// A flat copy has no PriorityKit module to import.
#if canImport(PriorityKit)
import PriorityKit
#endif

/// Optional part of the PriorityKit SDK (product ForemostTwoWay). Two-way by design. SPEC.md part 6.
/// Files stay the truth; a ping only says "read it now", so a missed ping costs a few minutes, never data.
public extension PriorityKit {
    static let handOffFormat = "omnifocus-handoff-v1", takenFormat = "omnifocus-taken-v2", pingVersion = "foremost-ping-v1"

    /// A task the task manager hands to your app to keep (SPEC H1): you take it, or give it back with a reason.
    struct HandOffItem: Codable, Equatable, Sendable {
        public var id: String, name: String, project: String, folders: [String], tags: [String], why: String, tagged: Bool
        /// H7 (SDK 1.14): the task's due date, estimate in minutes and start date, when OmniFocus has them. Use them instead of guessing.
        public var due: Date?, minutes: Int?, start: Date?
        public init(id: String, name: String, project: String = "", folders: [String] = [], tags: [String] = [], why: String = "", tagged: Bool = false) {
            self.id = id; self.name = name; self.project = project; self.folders = folders; self.tags = tags; self.why = why; self.tagged = tagged
        }
        /// H7: with the task's due date, minutes and start (each nil when OmniFocus has none).
        public init(id: String, name: String, project: String = "", folders: [String] = [], tags: [String] = [], why: String = "", tagged: Bool = false,
                    due: Date?, minutes: Int?, start: Date?) {
            self.init(id: id, name: name, project: project, folders: folders, tags: tags, why: why, tagged: tagged)
            self.due = due; self.minutes = minutes; self.start = start
        }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name)
            project = (try? c.decodeIfPresent(String.self, forKey: .project)) ?? ""; folders = (try? c.decodeIfPresent([String].self, forKey: .folders)) ?? []
            tags = (try? c.decodeIfPresent([String].self, forKey: .tags)) ?? []; why = (try? c.decodeIfPresent(String.self, forKey: .why)) ?? ""
            tagged = (try? c.decodeIfPresent(Bool.self, forKey: .tagged)) ?? false
            // Planted fault for H7_aHandOffCarriesItsDatesAndLength: a reader that drops them.
            if ProcessInfo.processInfo.environment["OFP_PLANT_NOHANDOFFDATES"] == nil {
                due = try? c.decodeIfPresent(Date.self, forKey: .due); minutes = try? c.decodeIfPresent(Int.self, forKey: .minutes)
                start = try? c.decodeIfPresent(Date.self, forKey: .start)
            }
        }
    }
    struct HandOffList: Equatable, Sendable {
        /// When the task manager wrote it, and how many it says it holds (echo it back as `sentCount`, H3).
        public var written: Date, count: Int, items: [HandOffItem]
        /// Ids the user said are in the wrong app: drop your copy (H4).
        public var removed: [String]
    }
    struct Taken: Equatable, Sendable {
        public var id: String, at: Date
        /// SDK 1.13.0: true once your app has finished the task, so the task manager can show it done (HandOff status). Defaults to false,
        /// the only value 1.12.2 and earlier could write.
        public var done: Bool
        public init(id: String, at: Date, done: Bool = false) { self.id = id; self.at = at; self.done = done }
    }
    struct GivenBack: Equatable, Sendable {
        public var id: String, at: Date, why: String
        public init(id: String, at: Date, why: String) { self.id = id; self.at = at; self.why = why }
    }

    /// The newest "For <App>.json" under <shared folder>/Task Manager/ (or straight in a picked folder), with the same limits as readDone (G4).
    static func readHandOff(app: String, macs: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal, seconds: Double = 10) -> HandOffList? {
        limited(seconds) { () -> HandOffList? in
            struct Removed: Decodable { var id: String }
            struct File: Decodable { var format: String; var app: String; var written: Date; var count: Int?; var items: [HandOffItem]?; var removed: [Removed]? }
            let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
            let fm = FileManager.default
            let files = (((try? fm.contentsOfDirectory(atPath: macs.path)) ?? []).compactMap { (device: String) -> URL? in
                PriorityKit.deviceSubfolder.map { macs.appendingPathComponent(device).appendingPathComponent($0).appendingPathComponent("For \(app).json") }
            } + [macs.appendingPathComponent("For \(app).json")]).filter { fm.fileExists(atPath: $0.path) }
            var best: (File, URL)?, waiting: Date?
            for f in files {
                guard isLocal(f) else {
                    // Not here yet: ask for it, and if it changed after the newest list that is here, wait for it.
                    try? fm.startDownloadingUbiquitousItem(at: f)
                    let changed = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantFuture
                    waiting = max(waiting ?? .distantPast, changed); continue
                }
                guard let data = try? Data(contentsOf: f), let file = try? d.decode(File.self, from: data), file.format == handOffFormat, file.app == app else { continue }
                if best.map({ (file.written, f.path) > ($0.0.written, $0.1.path) }) ?? true { best = (file, f) }
            }
            if let w = waiting, let b = best, w > b.0.written { return nil }
            return best.map { HandOffList(written: $0.0.written, count: $0.0.count ?? ($0.0.items ?? []).count, items: $0.0.items ?? [], removed: ($0.0.removed ?? []).map(\.id)) }
        }.flatMap { $0 }
    }

    /// Your receipt, "omnifocus-taken.json" in your app's folder (H2, H3): what you took, what you give back and what you refused, and the
    /// count you read, so both sides can match. Written whole, in place, never over a missing folder.
    static func writeTaken(app: String, taken: [Taken], givenBack: [GivenBack] = [], refused: [GivenBack] = [], sentCount: Int?, to folder: URL, seconds: Double = 10) throws {
        struct Entry: Encodable { var id: String; var at: Date; var done: Bool }
        struct Back: Encodable { var id: String; var at: Date; var why: String }
        struct File: Encodable { var format: String; var app: String; var taken: [Entry]; var sentCount: Int?; var sentBack: [Back]; var refused: [Back] }
        try safeName(app)
        // H6: ten apps wrote this beside their feed, in <shared folder>/, where the task manager never reads it and
        // every app's receipt overwrote the others'. the task manager reads it only in <shared folder>/<App>/, so any other folder is refused.
        if folder.standardizedFileURL.lastPathComponent != app, ProcessInfo.processInfo.environment["OFP_PLANT_ANYFOLDER"] == nil {
            throw KitError.invalid(["H6: write the receipt in your app's own folder, <shared folder>/\(app)/, not \(folder.path); nothing reads it there"])
        }
        var ids = Set<String>(), bad: [String] = []
        for t in taken where !ids.insert(t.id).inserted { bad.append("H2: \(t.id) taken twice") }
        if (taken.map(\.id) + givenBack.map(\.id) + refused.map(\.id)).contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) { bad.append("H2: an entry has no id") }
        for g in givenBack + refused where g.why.trimmingCharacters(in: .whitespaces).isEmpty { bad.append("H5: \(g.id) needs a reason") }
        if let n = sentCount, n < 0 { bad.append("H3: sentCount must not be below 0") }
        guard bad.isEmpty else { throw KitError.invalid(bad) }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try e.encode(File(format: takenFormat, app: app, taken: taken.map { Entry(id: $0.id, at: $0.at, done: $0.done) }, sentCount: sentCount,
                                     sentBack: givenBack.map { Back(id: $0.id, at: $0.at, why: $0.why) }, refused: refused.map { Back(id: $0.id, at: $0.at, why: $0.why) }))
        let file = folder.appendingPathComponent("omnifocus-taken.json")
        let result: Result<Void, Error>? = limited(seconds, on: queue(for: file)) {
            Result {
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else { throw KitError.noFolder(folder.path) }
                try data.write(to: file)
            }
        }
        guard let result else { throw KitError.timedOut(folder.path) }
        try result.get()
    }

    // MARK: pings (P1 to P3): "read it now", with no data, across apps and the sandbox (Darwin notifications, no permission needed).

    enum Ping: Equatable, Sendable {
        /// Your app → the task manager: your feed, receipt or calendar requests changed.
        case appChanged(String)
        /// the task manager → your app: your Done file or hand-off list changed.
        case foremostChanged(String)
        public var name: String {
            switch self {
            case .appChanged(let app): return "com.icgforemost.app-changed." + PriorityKit.pingSafe(app)
            case .foremostChanged(let app): return "com.icgforemost.foremost-changed." + PriorityKit.pingSafe(app)
            }
        }
    }
    /// Letters and digits only, so every app spells the same name the same way ("Sample App" → "SampleApp").
    static func pingSafe(_ app: String) -> String { String(app.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }.map(Character.init)) }

    /// Call after writing your feed, receipt or calendar requests (P1).
    static func ping(_ p: Ping) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(p.name as CFString), nil, nil, true)
    }
    /// Calls `handler` (on the main queue) each time `p` is posted by any app, until the returned token is released (P2).
    /// Also read on launch and every 20 minutes anyway (P3): a ping can be missed while your app is closed.
    /// The callback never touches the Listener itself, only a number looked up under a lock, so a Listener freed while a ping is
    /// arriving can't be used after it is gone.
    final class Listener: @unchecked Sendable {
        public let name: String
        let key: Int
        nonisolated(unsafe) static var handlers: [Int: @Sendable () -> Void] = [:]
        nonisolated(unsafe) static var next = 1
        static let lock = NSLock()
        init(_ name: String, _ handler: @escaping @Sendable () -> Void) {
            self.name = name
            key = Self.lock.withLock { let k = Self.next; Self.next += 1; Self.handlers[k] = handler; return k }
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), UnsafeRawPointer(bitPattern: key), { _, observer, _, _, _ in
                guard let observer else { return }
                let k = Int(bitPattern: observer)
                guard let h = Listener.lock.withLock({ Listener.handlers[k] }) else { return }
                DispatchQueue.main.async { h() }
            }, name as CFString, nil, .deliverImmediately)
        }
        deinit {
            CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(), UnsafeRawPointer(bitPattern: key), CFNotificationName(name as CFString), nil)
            _ = Self.lock.withLock { Self.handlers.removeValue(forKey: key) }
        }
    }
    static func listen(_ p: Ping, _ handler: @escaping @Sendable () -> Void) -> Listener { Listener(p.name, handler) }
}
