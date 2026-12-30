import Foundation

/// SDK 1.9, changes flow back (priority-action-v1, SPEC.md part 8). the task manager asks an app to change one of the app's own items
/// (complete, reopen, snooze, plan a day, set an estimate); the app applies each request once and answers applied, rejected or conflict
/// in its next feed; the task manager keeps each request until it is answered (the user's pick "changes flow back", coordinator Dec 22 2026,
/// 9:20 AM; the user, 11:22 AM: "start SDK 1.9 changes flow back"; ADR 0002 who owns what, ADR 0003 operation ids).
public extension PriorityKit {
    static let changesFormat = "priority-action-v1"

    /// What may be asked. Never a title, a due date or the app's own priority: those are the app's (ADR 0002).
    enum ChangeKind: String, Codable, CaseIterable, Sendable { case complete, reopen, snooze, plan, estimate }

    /// One request. `kind` stays a string so a kind this SDK doesn't know is answered "rejected", never dropped (A2).
    struct Change: Codable, Equatable, Sendable {
        /// A1: unique, never reused, at most 120 characters. `PriorityKit.newOp()` makes one.
        public var op: String
        public var kind: String
        /// The app's own item id, as in its feed.
        public var id: String
        public var at: Date
        /// snooze: until when (required). plan: the planned day (nil clears it).
        public var date: Date?
        /// estimate: minutes, a positive whole number.
        public var minutes: Int?
        /// A6: the item's `rev` when the task manager read it; nil skips the check.
        public var baseRev: String?
        /// A9 (SDK 1.10.0): for plan, the calendar day as the sender saw it, "YYYY-MM-DD". `date` is that day's local midnight as an instant,
        /// which a reader in another zone (or one that reads it as UTC) can see as the day before.
        public var day: String?
        /// The kind, when this SDK knows it.
        public var known: ChangeKind? { ChangeKind(rawValue: kind) }
        public init(op: String = PriorityKit.newOp(), kind: ChangeKind, id: String, at: Date = .now, date: Date? = nil, minutes: Int? = nil, baseRev: String? = nil) {
            self.init(op: op, kind: kind, id: id, at: at, date: date, minutes: minutes, baseRev: baseRev, calendar: .current)
        }
        /// As above, with the calendar whose day a plan names (A9); the one above uses this Mac's.
        public init(op: String = PriorityKit.newOp(), kind: ChangeKind, id: String, at: Date = .now, date: Date? = nil, minutes: Int? = nil, baseRev: String? = nil,
                    calendar: Calendar) {
            self.op = op; self.kind = kind.rawValue; self.id = id; self.at = at; self.date = date; self.minutes = minutes; self.baseRev = baseRev
            if kind == .plan, let date { day = PriorityKit.dayText(date, calendar: calendar) }
        }
        /// The planned day as local midnight in the reader's calendar: from `day` when sent, else the day `date` falls on here.
        public func plannedDay(calendar: Calendar = .current) -> Date? {
            if let day, let d = PriorityKit.day(day, calendar: calendar) { return d }
            return date.map { calendar.startOfDay(for: $0) }
        }
        /// A request of a kind this SDK may not know (tests, relays).
        public init(op: String, rawKind: String, id: String, at: Date) { self.op = op; self.kind = rawKind; self.id = id; self.at = at }
    }

    /// applied: done. rejected: not done, with why. conflict: the item changed since it was read (A6).
    enum AckResult: String, Codable, Sendable { case applied, rejected, conflict }

    /// The app's answer to one request, sent in its feed's `acks` (A5).
    struct Ack: Codable, Equatable, Sendable {
        public var op: String, result: AckResult, at: Date
        /// Why it was rejected or why it conflicts, in plain words.
        public var reason: String?
        /// conflict: the item's rev now, so the task manager can read it again and ask again.
        public var rev: String?
        public init(op: String, result: AckResult, at: Date = .now, reason: String? = nil, rev: String? = nil) {
            self.op = op; self.result = result; self.at = at; self.reason = reason; self.rev = rev
        }
    }

    /// A new request number, never used before (A1).
    static func newOp() -> String { "op-" + UUID().uuidString.lowercased() }
    /// "2026-12-23" for the day `date` falls on in `calendar`.
    static func dayText(_ date: Date, calendar: Calendar = .current) -> String {
        let c = gregorian(calendar).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    /// "YYYY-MM-DD" is always a day of the ordinary calendar (A9, ISO 8601), whatever calendar the device shows; only the time zone is the caller's (SDK 1.16,
    /// break test 3). Planted fault: OFP_PLANT_THEIRCALENDAR.
    internal static func gregorian(_ calendar: Calendar) -> Calendar {
        guard ProcessInfo.processInfo.environment["OFP_PLANT_THEIRCALENDAR"] == nil else { return calendar }
        var g = Calendar(identifier: .gregorian); g.timeZone = calendar.timeZone; return g
    }
    /// Local midnight of "YYYY-MM-DD" in `calendar`, or nil when it is not such a day.
    static func day(_ text: String, calendar: Calendar = .current) -> Date? {
        let p = text.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, text.count == 10, (1...12).contains(p[1]), (1...31).contains(p[2]) else { return nil }
        let calendar = gregorian(calendar)
        guard let d = calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])), calendar.component(.day, from: d) == p[2] else { return nil }
        return d
    }

    /// The file as written. Inside the SDK; will stop being public in 2.0.
    struct ChangesFile: Codable {
        var format: String, app: String, written: Date, seq: Int?, count: Int, changes: [Change]
        var sdk: Mark?
    }

    /// Bytes for "Actions for <App>.json", checked first. A8: only kinds the app's feed accepts (`acceptsActions`) may be sent.
    static func changesFile(app: String, changes: [Change], accepts: Set<ChangeKind>, seq: Int? = nil, now: Date = .now) throws -> Data {
        try safeName(app)
        let refused = changes.filter { $0.known.map { !accepts.contains($0) } ?? true }.map { "A8: \($0.op) asks \($0.kind), which \(app) does not accept" }
        guard refused.isEmpty else { throw KitError.invalid(refused) }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try e.encode(ChangesFile(format: changesFormat, app: app, written: now, seq: seq, count: changes.count, changes: changes, sdk: Mark()))
        let p = conformance(changes: data)
        guard p.isEmpty else { throw KitError.invalid(p) }
        return data
    }

    /// The task manager's side: writes "Actions for <App>.json" whole, in place, numbered one more than the file there (F15 style).
    /// An empty list is written too, so an app sees that everything it answered was taken.
    static func writeChanges(app: String, changes: [Change], accepts: Set<ChangeKind>, to folder: URL, seconds: Double = 10, now: Date = .now) throws {
        _ = try changesFile(app: app, changes: changes, accepts: accepts, now: now)
        let file = folder.appendingPathComponent("Actions for \(app).json")
        let result: Result<Void, Error>? = limited(seconds, on: queue(for: file)) {
            Result {
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else { throw KitError.noFolder(folder.path) }
                try replace(file, with: changesFile(app: app, changes: changes, accepts: accepts, seq: nextSeq(file, now: now), now: now))
            }
        }
        guard let result else { throw KitError.timedOut(folder.path) }
        try result.get()
    }

    /// What `readChanges` found. A1: `seq` only goes up; keep the last one you handled and leave a list with a lower one alone.
    struct ChangeList: Sendable, Equatable {
        public var written: Date, seq: Int?, changes: [Change], file: URL
    }

    /// The app's side: the newest "Actions for <App>.json" from any device's folder or straight in the picked folder (as readDone,
    /// D1 and D7: a newer file still downloading means nil, wait for it). A file that breaks the rules is skipped.
    static func readChanges(app: String, macs: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal, seconds: Double = 10) -> ChangeList? {
        limited(seconds) { () -> ChangeList? in
            let d = PriorityKit.decoder()
            let fm = FileManager.default
            let name = "Actions for \(app).json"
            let files = PriorityKit.copies(of: name, macs: macs)
            var waiting: Date?, read: [(ChangesFile, URL)] = []
            let now = Date()
            for f in files {
                if isLocal(f) {
                    // A kind this SDK has not learned leaves the rest readable: `answer` rejects that one request (A2, 1.15.0).
                    let strict = ProcessInfo.processInfo.environment["OFP_PLANT_STRICTKINDS"] != nil
                    let bytes = try? Data(contentsOf: f)
                    // Half written: it may be the newest, so an older list never stands in for it (SDK 1.16, break test 5).
                    if let changed = halfWritten(f, bytes, now: now) { waiting = max(waiting ?? .distantPast, changed); continue }
                    if let data = bytes, conformance(changes: data).allSatisfy({ !strict && $0.hasPrefix("A2: ") && $0.contains(" kind must be one of ") }),
                       let file = try? d.decode(ChangesFile.self, from: data), file.app == app { read.append((file, f)) }
                } else {
                    try? fm.startDownloadingUbiquitousItem(at: f)
                    waiting = max(waiting ?? .distantPast, (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantFuture)
                }
            }
            guard let pick = read.max(by: { PriorityKit.newer(($1.0.written, $1.1), than: ($0.0.written, $0.1), now: now) }) else { return nil }
            if let w = waiting, w > pick.0.written { return nil }
            return ChangeList(written: pick.0.written, seq: pick.0.seq, changes: pick.0.changes, file: pick.1)
        }.flatMap { $0 }
    }

    /// What an item looks like to `answer`: nil when the app has no such item; otherwise its current rev (nil when it keeps none).
    struct Current: Sendable { public var rev: String?; public init(rev: String?) { self.rev = rev } }

    /// The app's side, all rules at once. Returns the acks to send in the next feed: one per request still in the file, in file order
    /// (A5). A request already answered keeps its old answer and is never applied again (A4). Unknown kinds and bad values are rejected
    /// (A2, A3), an unknown item is rejected (A8), a changed item is a conflict (A6), and only then `apply` runs; it returns nil when
    /// applied, or the reason it could not be.
    static func answer(_ changes: [Change], answered: [Ack], current: (String) -> Current?, apply: (Change) -> String?, now: Date = .now) -> [Ack] {
        var old: [String: Ack] = [:]
        for a in answered { old[a.op] = a }
        var out: [Ack] = [], seen = Set<String>()
        for c in changes where seen.insert(c.op).inserted {
            if let a = old[c.op] { out.append(a); continue }
            guard let kind = c.known else { out.append(Ack(op: c.op, result: .rejected, at: now, reason: "unknown kind \(c.kind)")); continue }
            if let bad = valueProblem(c, kind) { out.append(Ack(op: c.op, result: .rejected, at: now, reason: bad)); continue }
            guard let item = current(c.id) else { out.append(Ack(op: c.op, result: .rejected, at: now, reason: "no item \(c.id)")); continue }
            if let base = c.baseRev, item.rev != base {
                out.append(Ack(op: c.op, result: .conflict, at: now, reason: "changed in the app since it was read", rev: item.rev)); continue
            }
            if let why = apply(c) { out.append(Ack(op: c.op, result: .rejected, at: now, reason: why)) }
            else { out.append(Ack(op: c.op, result: .applied, at: now)) }
        }
        return out
    }

    /// A3: what is wrong with a request's value, or nil. Inside the SDK; will stop being public in 2.0.
    static func valueProblem(_ c: Change, _ kind: ChangeKind) -> String? {
        switch kind {
        case .snooze: return c.date == nil ? "snooze needs a date" : nil
        case .estimate: return (c.minutes ?? 0) > 0 ? nil : "estimate needs minutes above 0"
        case .plan, .complete, .reopen: return nil
        }
    }

    /// The task manager's outbox (A7): requests still waiting, the ones answered (with their answer), and the ones that waited longer
    /// than `expireAfter` with no answer (shown as not answered, then dropped). Only answers to requests it sent count.
    static func outbox(_ pending: [Change], acks: [Ack], now: Date = .now, expireAfter: TimeInterval = 7 * 86_400)
        -> (keep: [Change], answered: [(change: Change, ack: Ack)], expired: [Change]) {
        var byOp: [String: Ack] = [:]
        for a in acks { byOp[a.op] = a }
        var keep: [Change] = [], answered: [(Change, Ack)] = [], expired: [Change] = []
        for c in pending {
            if let a = byOp[c.op] { answered.append((c, a)) }
            else if now.timeIntervalSince(c.at) > expireAfter { expired.append(c) }
            else { keep.append(c) }
        }
        return (keep, answered, expired)
    }

    /// "Actions for <App>.json". Rules A1 to A3, G2.
    static func conformance(changes data: Data) -> [String] {
        guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return ["A1: not a JSON object"] }
        let top = bare(raw)
        var out: [String] = []
        if top["format"] as? String != changesFormat { out.append("A1: format must be \(changesFormat)") }
        if ((top["app"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty { out.append("A1: no app name") }
        if date(top["written"]) == nil { out.append("A1/G2: written is missing or not an ISO 8601 date") }
        if top["seq"] != nil, (whole(top["seq"]) ?? 0) < 1 { out.append("A1: seq must be a whole number of 1 or more") }
        guard let list = (top["changes"] as? [[String: Any]])?.map(bare) else { return out + ["A1: changes must be a list"] }
        if let n = top["count"], whole(n) != list.count { out.append("A1: count must equal the \(list.count) changes listed") }
        var ops = Set<String>()
        for (n, c) in list.enumerated() {
            let op = (c["op"] as? String) ?? "", name = op.isEmpty ? "change \(n + 1)" : op
            if op.trimmingCharacters(in: .whitespaces).isEmpty || op.count > 120 { out.append("A1: \(name) needs an op of 1 to 120 characters") }
            else if !ops.insert(op).inserted { out.append("A1: op \(op) appears twice") }
            if ((c["id"] as? String) ?? "").isEmpty { out.append("A2: \(name) has no item id") }
            if date(c["at"]) == nil { out.append("A2/G2: \(name) at is missing or not an ISO 8601 date") }
            guard let kind = ChangeKind(rawValue: (c["kind"] as? String) ?? "") else { out.append("A2: \(name) kind must be one of \(ChangeKind.allCases.map(\.rawValue).joined(separator: ", "))"); continue }
            if c["date"] != nil && date(c["date"]) == nil { out.append("G2: \(name) date is not an ISO 8601 date") }
            if let d = c["day"] { if (d as? String).flatMap({ PriorityKit.day($0) }) == nil { out.append("A9: \(name) day is not YYYY-MM-DD") } }
            if c["minutes"] != nil, (whole(c["minutes"]) ?? 0) <= 0 { out.append("A3: \(name) minutes must be a positive whole number") }
            if c["baseRev"] != nil && ((c["baseRev"] as? String) ?? "").isEmpty { out.append("A6: \(name) baseRev must be a non-empty text") }
            switch kind {
            case .snooze: if c["date"] == nil { out.append("A3: \(name) snooze needs a date") }
            case .estimate: if c["minutes"] == nil { out.append("A3: \(name) estimate needs minutes") }
            case .plan: if c["minutes"] != nil { out.append("A3: \(name) plan takes a date only") }
            case .complete, .reopen: if c["date"] != nil || c["minutes"] != nil { out.append("A3: \(name) \(kind.rawValue) takes no value") }
            }
        }
        return out
    }

    /// F18 to F20 in a feed: each item's rev, which kinds it accepts, and its answers.
    static func actionProblems(_ top: [String: Any], items: [[String: Any]]) -> [String] {
        var out: [String] = []
        for i in items where i["rev"] != nil {
            if let r = i["rev"] as? String, !r.isEmpty, r.count <= 200 {} else { out.append("F18: \((i["id"] as? String) ?? "an item") rev must be text of 1 to 200 characters") }
        }
        if let acc = top["acceptsActions"] {
            let kinds = (acc as? [Any])?.map { ($0 as? String).flatMap(ChangeKind.init(rawValue:)) }
            if kinds == nil || (kinds!.contains(where: { $0 == nil }) && !fromNewer(top)) { out.append("F19: acceptsActions must list only \(ChangeKind.allCases.map(\.rawValue).joined(separator: ", "))") }
            else if Set(kinds!.compactMap { $0 }).count != kinds!.compactMap({ $0 }).count { out.append("F19: acceptsActions lists a kind twice") }
            if let caps = top["capabilities"] as? [String], !(kinds ?? []).isEmpty, !caps.contains("actions") { out.append("F19: acceptsActions needs \"actions\" in capabilities") }
        }
        if let acks = top["acks"] {
            guard let list = (acks as? [[String: Any]])?.map(bare) else { return out + ["F20: acks must be a list"] }
            var ops = Set<String>()
            for a in list {
                let op = (a["op"] as? String) ?? ""
                if op.isEmpty { out.append("F20: an ack has no op") } else if !ops.insert(op).inserted { out.append("F20: op \(op) answered twice") }
                if AckResult(rawValue: (a["result"] as? String) ?? "") == nil { out.append("F20: \(op) result must be applied, rejected or conflict") }
                if date(a["at"]) == nil { out.append("F20/G2: \(op) at is missing or not an ISO 8601 date") }
            }
        }
        return out
    }
}
