import Foundation
// A flat copy has no PriorityKit module to import.
#if canImport(PriorityKit)
import PriorityKit
#endif

/// Where the task manager ranks each of your app's items (SPEC.md part 7, foremost-ranked-v1). Asked for by a source app, Sample App
/// checklist item 3 needs it ("show whether the task manager ranks it in today's top").
/// Only your own ids, ranks and true or false: never a title, so nothing private leaves the task manager.
public extension PriorityKit {
    struct Ranked: Codable, Equatable, Sendable {
        /// Your item's id, as in your feed.
        public var id: String
        /// Its place among all of the user's open to-dos in the task manager (1 = do first); nil when it is not ranked (hidden, or done).
        public var rank: Int?
        /// In today's plan (My Day) in the task manager.
        public var inTodayTop: Bool
        public init(id: String, rank: Int?, inTodayTop: Bool) { self.id = id; self.rank = rank; self.inTodayTop = inTodayTop }
    }
    /// What `readRanked` found.
    struct RankedList: Equatable, Sendable { public var written: Date, items: [Ranked] }

    /// The file the task manager writes: "Ranked for <App>.json". Checked (R1, R2) before it is returned.
    static func rankedFile(app: String, items: [Ranked], now: Date = .now) throws -> Data {
        try safeName(app)
        struct File: Encodable { var format: String, app: String, written: Date, items: [Ranked] }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try e.encode(File(format: rankedFormat, app: app, written: now, items: items))
        let p = conformance(ranked: data)
        guard p.isEmpty else { throw KitError.invalid(p) }
        return data
    }
    /// The newest "Ranked for <App>.json" under <shared folder>/Task Manager/, with the same limits and waiting as readHandOff.
    static func readRanked(app: String, macs: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal, seconds: Double = 10) -> RankedList? {
        guard (try? safeName(app)) != nil else { return nil }
        return limited(seconds) { () -> RankedList? in
            struct File: Decodable { var format: String; var app: String; var written: Date; var items: [Ranked] }
            let d = PriorityKit.decoder()
            let fm = FileManager.default
            let files = PriorityKit.copies(of: "Ranked for \(app).json", macs: macs)
            var best: (File, URL)?, waiting: Date?
            let now = Date()
            for f in files {
                guard isLocal(f) else {
                    try? fm.startDownloadingUbiquitousItem(at: f)
                    waiting = max(waiting ?? .distantPast, (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantFuture); continue
                }
                let bytes = try? Data(contentsOf: f)
                // Half written: it may be the newest, so an older list never stands in for it (SDK 1.16, break test 5).
                if let changed = halfWritten(f, bytes, now: now) { waiting = max(waiting ?? .distantPast, changed); continue }
                guard let data = bytes, conformance(ranked: data).isEmpty, let file = try? d.decode(File.self, from: data), file.app == app else { continue }
                if best.map({ PriorityKit.believed((file.written, f), over: ($0.0.written, $0.1), now: now) }) ?? true { best = (file, f) }
            }
            if let w = waiting, let b = best, w > b.0.written { return nil }
            return best.map { RankedList(written: $0.0.written, items: $0.0.items) }
        }.flatMap { $0 }
    }
}
