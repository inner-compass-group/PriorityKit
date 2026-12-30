import Foundation

/// SDK 1.12, gap 1. The app's
/// own record of each request it took, kept in a local file it owns (never the shared folder). Before `apply` runs the op is saved as
/// started; after, its answer. A stop in between leaves "started": the next pass never applies it again and answers `conflict`
/// ("stopped while applying"), so the task manager reads the item again and asks again only if it still needs to.
public extension PriorityKit {
    final class AppliedLog: @unchecked Sendable {
        struct Entry: Codable { var op: String; var started: Date; var ack: Ack? }
        struct File: Codable { var format = "priority-applied-v1"; var entries: [Entry] }
        public let url: URL
        var entries: [String: Entry] = [:]
        let lock = NSLock()
        /// Opens the log at `url` (made on the first save). An unreadable log throws, never starts empty: an empty log would apply
        /// everything again.
        public init(url: URL) throws {
            self.url = url
            if FileManager.default.fileExists(atPath: url.path) {
                let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
                let f = try d.decode(File.self, from: Data(contentsOf: url))
                for e in f.entries { entries[e.op] = e }
            }
        }
        /// Saved whole and flushed to disk before returning, kept atomic here: the log is local to the app, not a shared file (G5).
        func save() throws {
            let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.sortedKeys]
            let data = try e.encode(File(entries: entries.values.sorted { $0.op < $1.op }))
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            if let h = try? FileHandle(forWritingTo: url) { try? h.synchronize(); try? h.close() }
        }
        /// Puts one entry in and saves; when the save fails the entry is taken back, so a request nothing was done for is asked again and
        /// never answered "stopped while applying" (SDK 1.15.0). Planted fault: OFP_PLANT_KEEPSTARTED.
        func keep(_ op: String, _ entry: Entry) throws {
            let before = entries[op]
            entries[op] = entry
            do { try save() } catch {
                if ProcessInfo.processInfo.environment["OFP_PLANT_KEEPSTARTED"] == nil { entries[op] = before }
                throw error
            }
        }
        /// The answers to send in the feed, newest first.
        public var acks: [Ack] { lock.lock(); defer { lock.unlock() }; return entries.values.compactMap(\.ack).sorted { $0.at > $1.at } }
        /// Ops started and never finished (the app stopped while applying them).
        public var unfinished: [String] { lock.lock(); defer { lock.unlock() }; return entries.values.filter { $0.ack == nil }.map(\.op).sorted() }
        /// Drops entries older than `days`, once the task manager has stopped sending their ops.
        public func prune(olderThan days: Double = 30, now: Date = .now) throws {
            lock.lock(); defer { lock.unlock() }
            entries = entries.filter { now.timeIntervalSince($0.value.started) < days * 86_400 }
            try save()
        }
    }

    /// `answer` with a durable log: every request applied at most once, even across a crash between applying and answering.
    /// Throws if the log can't be saved; then nothing more is applied in this pass.
    static func answer(_ changes: [Change], log: AppliedLog, current: (String) -> Current?, apply: (Change) -> String?, now: Date = .now) throws -> [Ack] {
        log.lock.lock(); defer { log.lock.unlock() }
        var out: [Ack] = [], seen = Set<String>()
        for c in changes where seen.insert(c.op).inserted {
            if let e = log.entries[c.op] {
                if let a = e.ack { out.append(a); continue }
                let a = Ack(op: c.op, result: .conflict, at: now, reason: "the app stopped while applying this; read the item again", rev: current(c.id)?.rev)
                try log.keep(c.op, .init(op: c.op, started: e.started, ack: a)); out.append(a); continue
            }
            // Checked first with no apply, so a request rejected for its own sake never needs a started mark.
            let pre = answer([c], answered: [], current: current, apply: { _ in "probe" }, now: now)[0]
            if pre.result != .rejected || pre.reason != "probe" { try log.keep(c.op, .init(op: c.op, started: now, ack: pre)); out.append(pre); continue }
            try log.keep(c.op, .init(op: c.op, started: now, ack: nil))                                   // durable "started" before the app changes anything
            let why = apply(c)
            let a = why.map { Ack(op: c.op, result: .rejected, at: now, reason: $0) } ?? Ack(op: c.op, result: .applied, at: now)
            log.entries[c.op]?.ack = a
            try log.save()
            out.append(a)
        }
        return out
    }
}
