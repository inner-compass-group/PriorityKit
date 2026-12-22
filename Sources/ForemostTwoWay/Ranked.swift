import Foundation
// A flat copy has no PriorityKit module to import.
#if canImport(PriorityKit)
import PriorityKit
#endif

/// Where the task manager ranks each of your app's items (SPEC.md part 7, foremost-ranked-v1). Asked for by a source app, Sample App
/// checklist item 3 needs it ("show whether the task manager ranks it in today's top").
/// Only your own ids, ranks and true or false: never a title, so nothing private leaves the task manager.
public extension PriorityKit {
    static let rankedFormat = "foremost-ranked-v1"
    struct Ranked: Codable, Equatable, Sendable {
        /// Your item's id, as in your feed.
        public var id: String
        /// Its place among all of the user's open to-dos in the task manager (1 = do first); nil when it is not ranked (hidden, or done).
        public var rank: Int?
        /// In today's plan (My Day) in the task manager.
        public var inTodayTop: Bool
        public init(id: String, rank: Int?, inTodayTop: Bool) { self.id = id; self.rank = rank; self.inTodayTop = inTodayTop }
    }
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
    /// R1 R2: format, app, written; each id once; rank 1 or more when present; inTodayTop true or false.
    static func conformance(ranked data: Data) -> [String] {
        guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return ["R1: not a JSON object"] }
        let top = bare(raw); var out: [String] = []
        if top["format"] as? String != rankedFormat { out.append("R1: format must be \(rankedFormat)") }
        if ((top["app"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty { out.append("R1: no app name") }
        if date(top["written"]) == nil { out.append("R1/G2: written is missing or not an ISO 8601 date") }
        guard let items = (top["items"] as? [[String: Any]])?.map(bare) else { return out + ["R2: items must be a list"] }
        var ids = Set<String>()
        for (n, i) in items.enumerated() {
            let id = (i["id"] as? String) ?? ""
            if id.isEmpty { out.append("R2: item \(n + 1) has no id") } else if !ids.insert(id).inserted { out.append("R2: \(id) appears twice") }
            if i["rank"] != nil, (whole(i["rank"]) ?? 0) < 1 { out.append("R2: \(id) rank must be 1 or more") }
            if !isBool(i["inTodayTop"]) { out.append("R2: \(id) inTodayTop must be true or false") }
        }
        return out
    }
    /// The newest "Ranked for <App>.json" under <shared folder>/Task Manager/, with the same limits and waiting as readHandOff.
    static func readRanked(app: String, macs: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal, seconds: Double = 10) -> RankedList? {
        guard (try? safeName(app)) != nil else { return nil }
        return limited(seconds) { () -> RankedList? in
            struct File: Decodable { var format: String; var app: String; var written: Date; var items: [Ranked] }
            let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
            let fm = FileManager.default
            let files = (((try? fm.contentsOfDirectory(atPath: macs.path)) ?? []).compactMap { (device: String) -> URL? in
                PriorityKit.deviceSubfolder.map { macs.appendingPathComponent(device).appendingPathComponent($0).appendingPathComponent("Ranked for \(app).json") }
            } + [macs.appendingPathComponent("Ranked for \(app).json")]).filter { fm.fileExists(atPath: $0.path) }
            var best: (File, URL)?, waiting: Date?
            for f in files {
                guard isLocal(f) else {
                    try? fm.startDownloadingUbiquitousItem(at: f)
                    waiting = max(waiting ?? .distantPast, (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantFuture); continue
                }
                guard let data = try? Data(contentsOf: f), conformance(ranked: data).isEmpty, let file = try? d.decode(File.self, from: data), file.app == app else { continue }
                if best.map({ (file.written, f.path) > ($0.0.written, $0.1.path) }) ?? true { best = (file, f) }
            }
            if let w = waiting, let b = best, w > b.0.written { return nil }
            return best.map { RankedList(written: $0.0.written, items: $0.0.items) }
        }.flatMap { $0 }
    }
}
