import CryptoKit
import Foundation

/// The two files between an app and the task manager, written and read the same way by every app.
/// 1. The app writes "<App> priorities.json" (priority-feed-v1): its open to-dos, each with a priority.
/// 2. the task manager writes "Done for <App>.json" (priority-done-v1): what the user checked off there. The app finishes those,
///    reopens any marked undone, and says when it read the file (readDoneAt), so both sides can match counts.
/// Items finished in the app leave its next feed and are named in its "finishedHere" list for 30 days (SDK 1.5, rule F12), so ICG
/// Foremost shows them as done there, never as just gone.
public enum PriorityKit {
    public static let feedFormat = "priority-feed-v1", doneFormat = "priority-done-v1"

    /// One to-do. `priority` is required: 1 most important, 5 least. `deadline` only when it truly can't be done
    /// after that day; a day he'd just like it done by is `goal` (shown as an orange flag, never "due").
    public struct Item: Codable, Equatable, Sendable {
        public var id: String, title: String, priority: Int
        public var deadline: Date?, goal: Date?
        public var minutes: Int?, nextStep: String?, note: String?
        /// the user's life area: "AA" Awareness & Action, "BB" Bonds & Bliss, "CC" Currency & Cognition.
        public var group: String?
        /// Opens this item in its own app (its URL scheme or a file).
        public var link: URL?
        /// The app's own order, when it has one (1 first). Optional.
        public var rank: Int?
        /// True for restricted work, which the task manager files under restricted and never sends to an AI.
        /// F5: restricted work (school, clinical, client): the task manager keeps it on the device and never sends it to an AI.
        public var restricted: Bool?
        /// F18 (SDK 1.9): the app's revision of this item, changed whenever the app changes it, so a request based on an older read is
        /// answered "conflict" (A6). Optional.
        public var rev: String?
        /// F21 (SDK 1.9.1): when the app will start it (a snooze it applied, or its own start date), and the day it is planned for (a
        /// plan it applied), so the task manager shows what the app did with a request. Optional.
        public var start: Date?, planned: Date?
        public init(id: String, title: String, priority: Int, deadline: Date? = nil, goal: Date? = nil, minutes: Int? = nil,
                    nextStep: String? = nil, note: String? = nil, link: URL? = nil, group: String? = nil, rank: Int? = nil, restricted: Bool? = nil, rev: String? = nil,
                    start: Date? = nil, planned: Date? = nil) {
            self.id = id; self.title = title; self.priority = priority; self.deadline = deadline; self.goal = goal
            self.minutes = minutes; self.nextStep = nextStep; self.note = note; self.link = link; self.group = group.map { PriorityKit.group($0) ?? $0 }
            self.rank = rank; self.restricted = restricted; self.rev = rev; self.start = start; self.planned = planned
        }
    }

    /// F5 (SDK 1.14): the three groups, as A, B, C, 1, 2, 3 or AA, BB, CC, written as AA, BB or CC; nil for anything else.
    /// The task manager places the item in that group's own time blocks; an app never names a time or a block.
    public static func group(_ raw: String) -> String? {
        switch raw.trimmingCharacters(in: .whitespaces).uppercased() {
        case "A", "AA", "1": "AA"
        case "B", "BB", "2": "BB"
        case "C", "CC", "3": "CC"
        default: nil
        }
    }

    /// What is wrong with a list before it is sent. Empty means it may be written.
    public static func problems(_ items: [Item]) -> [String] {
        var out: [String] = [], seen = Set<String>()
        for i in items {
            let name = i.id.isEmpty ? "an item" : i.id
            if i.id.trimmingCharacters(in: .whitespaces).isEmpty { out.append("an item has no id") }
            if !seen.insert(i.id).inserted { out.append("\(name): the same id twice") }
            if i.title.trimmingCharacters(in: .whitespaces).isEmpty { out.append("\(name): no title") }
            if !(1...5).contains(i.priority) { out.append("\(name): priority must be 1 to 5") }
            if let g = i.group, PriorityKit.group(g) == nil { out.append("\(name): group must be A, B or C (Group 1, 2 or 3)") }
            if let d = i.deadline, let g = i.goal, g > d { out.append("\(name): its goal is after its deadline") }
        }
        return out
    }

    struct FeedItem: Codable {
        var id: String, title: String, priority: Int, due: Date?, flagged: Bool, flagDate: Date?, minutes: Int?, note: String?, link: String?, group: String?
        var rank: Int?, restricted: Bool?, rev: String?, start: Date?, planned: Date?
    }
    /// The Done file an app last read and how many items it held, so both apps can match counts.
    public struct DoneSeen: Codable, Equatable, Sendable {
        public var written: Date, count: Int
        public init(written: Date, count: Int) { self.written = written; self.count = count }
    }
    /// One to-do finished inside the app itself, named in the feed's "finishedHere" list for 30 days (rule F12).
    public struct Finished: Codable, Equatable, Sendable {
        public var id: String, at: Date
        public init(id: String, at: Date) { self.id = id; self.at = at }
    }
    /// How long a finished item stays in "finishedHere".
    public static let finishedKeep: TimeInterval = 30 * 86_400
    /// The finished list as it is written: newer than 30 days, one entry per id (the earliest), none that is open again, oldest first.
    public static func finishedList(_ finished: [Finished], open: [Item], now: Date) -> [Finished] {
        let openIDs = Set(open.map(\.id))
        var first: [String: Date] = [:]
        for f in finished where !f.id.trimmingCharacters(in: .whitespaces).isEmpty && !openIDs.contains(f.id) && now.timeIntervalSince(f.at) < finishedKeep {
            first[f.id] = min(first[f.id] ?? now, f.at, now)  // a clock that ran ahead never stops the feed (1.14.1)
        }
        return first.map { Finished(id: $0.key, at: $0.value) }.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
    }
    /// What finished in the app since its last feed: ids it listed then and doesn't hold open now, apart from the ones the task manager
    /// closed itself (those came in through "Done for <App>.json" and are not echoed back), added to `earlier`. Keep the ids you list
    /// each time (the next call's `listedBefore`) and the result (the next call's `earlier`). An id that is open again leaves the list.
    public static func finishedHere(listedBefore: [String], openNow: [Item], closedByForemost: Set<String> = [], earlier: [Finished] = [],
                                    now: Date = .now) -> [Finished] {
        let open = Set(openNow.map(\.id)), known = Set(earlier.map(\.id))
        let new = listedBefore.filter { !open.contains($0) && !closedByForemost.contains($0) && !known.contains($0) }.map { Finished(id: $0, at: now) }
        return finishedList(earlier + new, open: openNow, now: now)
    }
    struct FeedFile: Codable { var format: String, app: String, written: Date, readDoneAt: Date?, doneSeen: DoneSeen?, open: Int, items: [FeedItem]
        var finishedHere: [Finished]?
        /// F13 (SDK 1.6): which SDK wrote the file, always set by the SDK itself.
        var sdk = Mark()
        /// F14 (SDK 1.6): the ping the task manager put in the done file this app last read, sent back so both sides see a round trip.
        var pingEcho: DonePing?
        /// F15 (SDK 1.7): the write's number (one more than the last), how many items, and a checksum of their ids, so a reader can
        /// tell an older or cut-short file from a real change.
        var seq: Int?, count: Int, checksum: String
        /// F16 (SDK 1.7): which protocol and what this app can do with what the task manager sends.
        var protocolVersion = PriorityKit.protocolVersion, capabilities: [String]
        /// F17 (SDK 1.7): items taken away without being finished, kept 30 days.
        var removed: [Removed]?
        /// F19, F20 (SDK 1.9): which requests this app accepts, and its answers to the requests in "Actions for <App>.json".
        var acceptsActions: [String]?, acks: [Ack]? }
    /// F16: the protocol this SDK speaks. Raised only with a -v2 format.
    public static let protocolVersion = 1
    /// F16: what an app may say it can do. "feed" always; "done" reads done files; "finishedHere" sends F12; "ranked" reads
    /// Ranked for <App>.json; "handOff" takes tasks; "calendar" writes calendar requests; "actions" applies priority-action-v1 (1.8).
    public static let capabilityNames: Set<String> = ["feed", "done", "finishedHere", "ranked", "handOff", "calendar", "actions"]
    /// F17: an item taken away without being finished.
    public struct Removed: Codable, Equatable, Sendable {
        public var id: String, at: Date, why: String
        public init(id: String, at: Date, why: String = "deleted") { self.id = id; self.at = at; self.why = why }
    }
    /// F15: SHA-256 of the item ids in order, joined by a line feed, as lowercase hex. Any language can work it out.
    public static func checksum(ids: [String]) -> String {
        SHA256.hash(data: Data(ids.joined(separator: "\n").utf8)).map { String(format: "%02x", $0) }.joined()
    }
    /// The seq in a feed file already there, or 0.
    static func lastSeq(_ file: URL) -> Int {
        guard let d = try? Data(contentsOf: file), let top = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return 0 }
        // A number no write could have reached is a damaged file, not a count: one past it would overflow (SDK 1.14.1).
        guard let n = top["seq"] as? NSNumber, n.doubleValue >= 0, n.doubleValue < 9_007_199_254_740_992 else { return 0 }
        return n.intValue
    }
    /// F15: the next number is one past the file's, but never below the clock in whole
    /// seconds since 1970, so a feed whose file went missing (moved, deleted, a new Mac) still numbers past what the task manager last
    /// saw, rather than restarting at 1 and being held as older. Seconds since 1970, the same as the coordinator's priority-feed.py.
    static func nextSeq(_ file: URL, now: Date = .now) -> Int {
        max(lastSeq(file) + 1, Int(now.timeIntervalSince1970))
    }
    /// F13: the SDK's own name and version in every feed.
    struct Mark: Codable { var name = "PriorityKit", version = PriorityKit.version }
    /// D8 and F14 (SDK 1.6): a check mark the task manager puts in each done file; the app's next feed carries it back. It changes nothing
    /// in anyone's to-dos.
    public struct DonePing: Codable, Equatable, Sendable {
        public var id: String, at: Date
        public init(id: String, at: Date) { self.id = id; self.at = at }
    }
    /// D9: the newest SDK, as the task manager writes it into every done file.
    public struct LatestSDK: Codable, Equatable, Sendable {
        public var version: String, tag: String, notes: String
        public init(version: String, tag: String, notes: String) { self.version = version; self.tag = tag; self.notes = notes }
    }
    /// What this copy of the SDK is, as the task manager writes it into done files.
    public static var thisSDK: LatestSDK { LatestSDK(version: version, tag: "sdk/PriorityKit/v" + version, notes: releaseNotes) }
    /// One line on what the newest version brings.
    public static let releaseNotes = "1.19.0: attached files and pictures in a note can come along with a moved task. Copy them with copyFiles and pass files to IntakeRound.run; INTAKE.md says how. Fixed: the receipt of TaskIntake no longer answers a press of Move when the files of the task are not proved. An app that does nothing keeps such tasks in the task manager."
    nonisolated(unsafe) static var latestSeen: LatestSDK?
    static func noteLatest(_ l: LatestSDK?) { guard let l else { return }; pingsLock.lock(); latestSeen = l; pingsLock.unlock() }
    /// True when `a` is an older version than `b` ("1.6.0" < "1.10.0").
    public static func older(_ a: String, than b: String) -> Bool { a.compare(b, options: .numeric) == .orderedAscending }
    /// A newer SDK than this copy, as the last done file read said (D9), or nil. Show "the PriorityKit SDK x is available" in your
    /// app's the task manager settings when set.
    public static var sdkUpdate: LatestSDK? {
        pingsLock.lock(); defer { pingsLock.unlock() }
        return latestSeen.flatMap { older(version, than: $0.version) ? $0 : nil }
    }
    /// The line your app shows, or nil.
    public static var sdkUpdateLine: String? { sdkUpdate.map { "the PriorityKit SDK \($0.version) is available (this app has \(version)): \($0.notes)" } }
    /// The ping in the done file each app last read here, sent back by feed() unless the app passes its own.
    nonisolated(unsafe) static var pings: [String: DonePing] = [:]
    static let pingsLock = NSLock()
    /// The check mark in the done file this app last read here; feed() sends it back (F14).
    public static func lastPing(app: String) -> DonePing? { pingsLock.lock(); defer { pingsLock.unlock() }; return pings[app] }
    static func notePing(_ p: DonePing?, app: String) { guard let p else { return }; pingsLock.lock(); pings[app] = p; pingsLock.unlock() }

    /// A value an app adds at the top of its feed for itself or for the task manager (Sample App: sentCount, openTotal, from,
    /// libraryChanged). The kit's own keys always win.
    public enum Extra: Sendable, Equatable { case text(String), number(Int), decimal(Double), flag(Bool), date(Date) }

    /// The feed as bytes. Throws with the problems if the list is not valid, so a bad list never replaces a good one.
    public static func feed(app: String, items: [Item], readDoneAt: Date? = nil, doneSeen: DoneSeen? = nil, extras: [String: Extra] = [:],
                            open: Int? = nil, finished: [Finished] = [], pingEcho: DonePing? = nil, seq: Int? = nil,
                            capabilities: Set<String> = ["done"], removed: [Removed] = [], accepts: Set<ChangeKind> = [], acks: [Ack] = [],
                            now: Date = .now) throws -> Data {
        try safeName(app)
        let p = problems(items)
        guard p.isEmpty else { throw KitError.invalid(p) }
        let rows = items.map { FeedItem(id: $0.id, title: $0.title, priority: $0.priority, due: $0.deadline, flagged: $0.goal != nil,
                                        flagDate: $0.goal, minutes: $0.minutes, note: words($0), link: $0.link?.absoluteString, group: $0.group.map { group($0) ?? $0 },
                                        rank: $0.rank, restricted: $0.restricted, rev: $0.rev, start: $0.start, planned: $0.planned) }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let file = FeedFile(format: feedFormat, app: app, written: now, readDoneAt: readDoneAt, doneSeen: doneSeen, open: open ?? rows.count, items: rows,
                                                    finishedHere: finished.isEmpty ? nil : finishedList(finished, open: items, now: now),
                                                    pingEcho: pingEcho ?? lastPing(app: app), seq: seq, count: rows.count,
                                                    checksum: checksum(ids: rows.map(\.id)),
                                                    capabilities: (capabilities.union(["feed"]).union(finished.isEmpty ? [] : ["finishedHere"])
                                                        .union(accepts.isEmpty ? [] : ["actions"])).sorted(),
                                                    removed: removedList(removed, open: items, now: now),
                                                    acceptsActions: accepts.isEmpty ? nil : accepts.map(\.rawValue).sorted(), acks: acks.isEmpty ? nil : acks)
        // The kit's own keys always win, set or not.
        let reserved: Set<String> = ["format", "app", "written", "readDoneAt", "doneSeen", "open", "items", "finishedHere", "sdk", "pingEcho", "seq", "count", "checksum",
                                     "protocolVersion", "capabilities", "removed", "acceptsActions", "acks"]
        // Written in one go (SDK 1.16): read back through JSONSerialization to add them, a title or note lost an unseen mark (U+FEFF) at its start.
        return try checked(e.encode(WithExtras(file: file, extras: extras.filter { !reserved.contains($0.key) })))
    }
    private struct WithExtras: Encodable {
        struct Key: CodingKey { var stringValue: String; var intValue: Int? { nil }; init(_ s: String) { stringValue = s }; init?(stringValue s: String) { stringValue = s }; init?(intValue: Int) { nil } }
        var file: FeedFile, extras: [String: Extra]
        func encode(to encoder: Encoder) throws {
            try file.encode(to: encoder)
            var c = encoder.container(keyedBy: Key.self)
            for (k, v) in extras {
                switch v {
                case .text(let x): try c.encode(x, forKey: Key(k))
                case .number(let x): try c.encode(x, forKey: Key(k))
                case .decimal(let x): if x.isFinite { try c.encode(x, forKey: Key(k)) }  // JSON has no NaN or infinity (1.14.1)
                case .flag(let x): try c.encode(x, forKey: Key(k))
                case .date(let x): try c.encode(x, forKey: Key(k))
                }
            }
        }
    }
    /// F17: newer than 30 days, one per id (the latest), none still open, oldest first.
    public static func removedList(_ removed: [Removed], open: [Item], now: Date) -> [Removed]? {
        let openIDs = Set(open.map(\.id))
        var last: [String: Removed] = [:]
        for r in removed where !r.id.isEmpty && !openIDs.contains(r.id) && now.timeIntervalSince(r.at) < finishedKeep {
            var r = r; r.at = min(r.at, now)
            if let o = last[r.id], o.at >= r.at { continue }
            last[r.id] = r
        }
        let out = last.values.sorted { ($0.at, $0.id) < ($1.at, $1.id) }
        return out.isEmpty ? nil : out
    }
    /// The finished bytes pass the same check other apps' files face, or nothing is written.
    static func checked(_ data: Data) throws -> Data {
        let p = conformance(feed: data)
        guard p.isEmpty else { throw KitError.invalid(p) }
        return data
    }
    /// An app name becomes a file name: one plain name, never a path.
    public static func safeName(_ app: String) throws {
        let t = app.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty, !app.contains("/"), !app.contains(":"), t != ".", t != ".." else { throw KitError.invalid(["G1: app name must be one plain name, not \"\(app)\""]) }
    }
    /// The note the task manager shows: the app's own words, then its next step.
    static func words(_ i: Item) -> String? {
        let parts = [i.note, i.nextStep.map { "Next: " + $0 }].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }
    /// Writes "<App> priorities.json" into `folder`, whole. By default the folder must already exist (a wrong folder name never starts a
    /// new a cloud drive folder) and the file is written in place (cloud drives keep one file, no rename). The list is checked first.
    /// `seconds`: the longest the disk may take. On a
    /// time out this throws KitError.timedOut and the caller goes on; the write may still finish later. `before`: the app's own check
    /// just before writing, such as Sample App single-writer guard; throw to stop the write.
    public static func writeFeed(app: String, items: [Item], to folder: URL, readDoneAt: Date? = nil, doneSeen: DoneSeen? = nil,
                                 extras: [String: Extra] = [:], open: Int? = nil, finished: [Finished] = [], pingEcho: DonePing? = nil,
                                 capabilities: Set<String> = ["done"], removed: [Removed] = [], accepts: Set<ChangeKind> = [], acks: [Ack] = [],
                                 makeFolder: Bool = false, inPlace: Bool = true, seconds: Double = 10,
                                 before: (@Sendable (URL) throws -> Void)? = nil, now: Date = .now) throws {
        // Checked here first, so a bad list throws at once and never waits on the disk.
        _ = try feed(app: app, items: items, readDoneAt: readDoneAt, doneSeen: doneSeen, extras: extras, open: open, finished: finished, pingEcho: pingEcho,
                     capabilities: capabilities, removed: removed, accepts: accepts, acks: acks, now: now)
        let build: @Sendable (Int) throws -> Data = { seq in
            try feed(app: app, items: items, readDoneAt: readDoneAt, doneSeen: doneSeen, extras: extras, open: open, finished: finished, pingEcho: pingEcho,
                     seq: seq, capabilities: capabilities, removed: removed, accepts: accepts, acks: acks, now: now)
        }
        let file = folder.appendingPathComponent("\(app) priorities.json")
        // One queue per file: a write that ran past its limit still finishes before the next write to that file starts, so an older
        // list can never land after a newer one. The caller still waits at most `seconds`.
        let result: Result<Void, Error>? = limited(seconds, on: queue(for: file)) {
            Result {
                var isDir: ObjCBool = false
                if !FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir) || !isDir.boolValue {
                    guard makeFolder else { throw KitError.noFolder(folder.path) }
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                }
                try before?(file)
                // F15: one more than the file already there, worked out on the file's own queue so two writes never share a number.
                let data = try build(nextSeq(file))
                try replace(file, with: data, inPlace: inPlace)
                // D9: "<App> sdk-update.txt" beside the feed says a newer SDK exists, for the app's own checks; gone once current.
                let note = folder.appendingPathComponent("\(app) sdk-update.txt")
                if let line = sdkUpdateLine { try? Data((line + "\n").utf8).write(to: note) }
                else if FileManager.default.fileExists(atPath: note.path) { try? FileManager.default.removeItem(at: note) }
            }
        }
        guard let result else { throw KitError.timedOut(folder.path) }
        try result.get()
    }

    final class Box<T>: @unchecked Sendable { var value: T?; init() {} }
    nonisolated(unsafe) static var queues: [String: DispatchQueue] = [:]
    nonisolated(unsafe) static var realPaths: [String: String] = [:]
    static let queuesLock = NSLock()
    /// The one line of writes for a file, so two writers never mix. Inside the SDK; will stop being public in 2.0.
    public static func queue(for file: URL) -> DispatchQueue {
        // By where the file really is, so a shortcut to its folder, or other capitals in its path, share one line (SDK 1.16, break test 9). A drive that
        // does not answer never holds this up (G4). Planted fault: OFP_PLANT_LINEBYPATH.
        // Looked up once for each path and remembered: a file already written keeps its line even while its drive is slow to answer.
        let folder = file.deletingLastPathComponent(), given = file.standardizedFileURL.path, byPath = ProcessInfo.processInfo.environment["OFP_PLANT_LINEBYPATH"] != nil
        queuesLock.lock(); var key = byPath ? given : realPaths[given]; queuesLock.unlock()
        if key == nil, let real = limited(1, { folder.resolvingSymlinksInPath().appendingPathComponent(file.lastPathComponent).standardizedFileURL.path }) {
            key = real.precomposedStringWithCanonicalMapping.lowercased()
            queuesLock.lock(); realPaths[given] = key; queuesLock.unlock()
        }
        return line(key ?? given.precomposedStringWithCanonicalMapping.lowercased(), file)
    }
    private static func line(_ key: String, _ file: URL) -> DispatchQueue {
        queuesLock.lock(); defer { queuesLock.unlock() }
        if let q = queues[key] { return q }
        let q = DispatchQueue(label: "PriorityKit.write." + file.lastPathComponent); queues[key] = q; return q
    }
    /// Writes a shared file in place (G5) and reads it back; one the disk cut short is written once more (F15). When a write fails partway, as on a full
    /// disk, what was there is put back (emptying the file made the room for it), and a piece of a file that was not there before goes away (SDK 1.16, break
    /// test 6). Inside the SDK; will stop being public in 2.0. Planted fault: OFP_PLANT_NOPUTBACK.
    public static func replace(_ file: URL, with data: Data, inPlace: Bool = true) throws {
        let fm = FileManager.default, was = fm.fileExists(atPath: file.path)
        // Never opens a copy that is only in the cloud: that would wait for its download (G4).
        let old = inPlace && was && isLocal(file) ? try? Data(contentsOf: file) : nil
        do {
            try data.write(to: file, options: inPlace ? [] : .atomic)
            if (try? Data(contentsOf: file)) != data { try data.write(to: file, options: inPlace ? [] : .atomic) }
        } catch {
            // A write by way of a second file never touched the old one.
            if inPlace, ProcessInfo.processInfo.environment["OFP_PLANT_NOPUTBACK"] == nil {
                if let old { try? old.write(to: file) } else if !was { try? fm.removeItem(at: file) }
            }
            throw error
        }
    }
    /// When a list that can't be read last changed. A date from a clock over an hour ahead is not believed (G9): when it arrived or changed on
    /// this device stands in, so it holds the others up for 60 days at most, never until that date. Planted fault: OFP_PLANT_AHEADFILE.
    public static func lastChange(_ file: Date?, here: Date?, now: Date) -> Date {
        guard let file, file > now.addingTimeInterval(PriorityKit.clockSlack), ProcessInfo.processInfo.environment["OFP_PLANT_AHEADFILE"] == nil else { return file ?? .distantFuture }
        return min(here ?? now, now)
    }
    /// When a shared file that is here holds no whole JSON (cut short, empty, or it can't be opened), when it was last changed: it may be the newest, so an older one
    /// from another device never stands in for it. nil: it is whole. Inside the SDK. Planted fault: OFP_PLANT_HALFSKIPPED.
    public static func halfWritten(_ file: URL, _ data: Data?, now: Date) -> Date? {
        guard ProcessInfo.processInfo.environment["OFP_PLANT_HALFSKIPPED"] == nil else { return nil }
        if let data, (try? JSONSerialization.jsonObject(with: data)) != nil { return nil }
        let v = try? file.resourceValues(forKeys: [.contentModificationDateKey, .attributeModificationDateKey])
        return lastChange(v?.contentModificationDate, here: v?.attributeModificationDate, now: now)
    }
    /// Runs `work` on `queue` (a private serial queue, which never waits on the shared pool) and waits at most `seconds`.
    public static func limited<T>(_ seconds: Double, on queue: DispatchQueue, _ work: @escaping @Sendable () -> T) -> T? {
        let box = Box<T>(), done = DispatchSemaphore(value: 0)
        queue.async { box.value = work(); done.signal() }
        return done.wait(timeout: .now() + seconds) == .success ? box.value : nil
    }
    /// Runs `work` off this thread and waits at most `seconds`; nil when it took longer. Call it from a background task: the caller waits.
    public static func limited<T>(_ seconds: Double, _ work: @escaping @Sendable () -> T) -> T? { limited(seconds, pool: .shared, work) }
    /// `pool`: whose count of running reads this joins (tests use their own, so tests running at once never share a count).
    static func limited<T>(_ seconds: Double, pool: Running, _ work: @escaping @Sendable () -> T) -> T? {
        let box = Box<T>(), done = DispatchSemaphore(value: 0)
        // Its own thread, never the shared global queue: that queue is capped near the CPU count, so many callers at once waited out
        // their limit for no disk reason.
        // At most `maxStuck` reads still running at once: a frozen drive never answers, so each call would leave one more thread
        // behind for good. Past the cap a read answers nil at once, as a time-out would.
        guard pool.enter() else { return nil }
        Thread.detachNewThread { box.value = work(); pool.leave(); done.signal() }
        return done.wait(timeout: .now() + seconds) == .success ? box.value : nil
    }
    /// How many reads may still be running (stuck) at once.
    public static let maxStuck = 32
    final class Running: @unchecked Sendable {
        static let shared = Running()
        var count = 0
        let lock = NSLock()
        func enter() -> Bool { lock.lock(); defer { lock.unlock() }; guard count < maxStuck else { return false }; count += 1; return true }
        func leave() { lock.lock(); count -= 1; lock.unlock() }
        var now: Int { lock.lock(); defer { lock.unlock() }; return count }
    }
    /// Reads still running now (stuck ones included).
    public static var stuckNow: Int { Running.shared.now }

    /// One thing the user checked off (or took back) in the task manager.
    public struct Done: Codable, Equatable, Sendable {
        public var id: String, at: Date, undone: Bool
        public init(id: String, at: Date, undone: Bool) { self.id = id; self.at = at; self.undone = undone }
        /// A missing "undone" means false.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id); at = try c.decode(Date.self, forKey: .at)
            undone = try c.decodeIfPresent(Bool.self, forKey: .undone) ?? false
        }
    }
    /// One entry that may be broken: a bad entry is skipped, never the whole file.
    struct MaybeDone: Decodable { var done: Done?; init(from decoder: Decoder) throws { done = try? Done(from: decoder) } }
    struct DoneFile: Decodable {
        var format: String, app: String, written: Date, feedWritten: Date?, feedCount: Int?, count: Int?, items: [Done], ping: DonePing?
        var latestSdk: LatestSDK?
        enum CodingKeys: String, CodingKey { case format, app, written, feedWritten, feedCount, count, items, ping, latestSdk }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            format = try c.decode(String.self, forKey: .format); app = try c.decode(String.self, forKey: .app)
            written = try c.decode(Date.self, forKey: .written)
            feedWritten = try? c.decodeIfPresent(Date.self, forKey: .feedWritten); feedCount = try? c.decodeIfPresent(Int.self, forKey: .feedCount)
            count = try? c.decodeIfPresent(Int.self, forKey: .count)
            ping = try? c.decodeIfPresent(DonePing.self, forKey: .ping)
            latestSdk = try? c.decodeIfPresent(LatestSDK.self, forKey: .latestSdk)
            // The list itself must be a list; bad entries are skipped.
            items = try c.decode([MaybeDone].self, forKey: .items).compactMap(\.done)
        }
    }

    /// Whether a file's bytes are on this device now. A cloud file that is only online (cloud drives) is not opened, since opening it
    /// blocks while it downloads; the kit asks for it instead and reads it next time.
    public static func isLocal(_ url: URL) -> Bool {
        guard let v = try? url.resourceValues(forKeys: [.isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]) else { return false }
        if v.isUbiquitousItem != true { return true }
        return v.ubiquitousItemDownloadingStatus == .current
    }
    /// The newest "Done for <App>.json" under any Mac's folder in `macs` (<shared folder>/Task Manager/), or straight in a picked
    /// folder, or nil. Files that are not on this device yet are asked for and skipped; if one of them was changed after the newest
    /// file that is here, nil is returned (wait for it rather than act on an older list).
    public static func readDone(app: String, macs: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal,
                                seconds: Double = 10) -> (written: Date, items: [Done])? {
        // Never longer than `seconds` on the disk.
        readDoneList(app: app, macs: macs, isLocal: isLocal, seconds: seconds).map { ($0.written, $0.items) }
    }
    /// The whole Done file: also which feed it answered (feedWritten, feedCount) and its own count, so the app can show a red notice
    /// when counts don't match.
    public struct DoneList: Sendable, Equatable {
        public var written: Date, items: [Done], feedWritten: Date?, feedCount: Int?, count: Int?
        /// D8 (SDK 1.6): the task manager's check mark in that file; the next feed() sends it back by itself.
        public var ping: DonePing? = nil
        /// D9 (SDK 1.8): the newest SDK the task manager knows of. `PriorityKit.sdkUpdate` says whether it is newer than this copy.
        public var latestSdk: LatestSDK? = nil
        /// Which file was read. When two Macs' files were written in the same second, the later path in sort order wins.
        public var file: URL
    }
    /// The whole newest done file: its entries, when it was written, its ping and the newest SDK. nil: none yet, or a newer one is still coming.
    public static func readDoneList(app: String, macs: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal,
                                    seconds: Double = 10) -> DoneList? {
        limited(seconds) { scanDone(app: app, macs: macs, isLocal: isLocal) }.flatMap { $0 }
    }
    /// The name of the task manager's own folder inside each device's folder. Set it only when yours has another name; nil when it writes
    /// straight in the shared folder.
    nonisolated(unsafe) public static var deviceSubfolder: String? = "Task Manager"  // name-check: path
    /// The names that folder has had. Both are read (1.15.0). Planted fault: OFP_PLANT_ONEFOLDER reads only the first.
    static let homes = ["OmniFocus", "Task"].map { $0 + ($0 == "Task" ? " Manager" : " Priority") }
    /// The folders to look in for one device: a name of your own and no other; both known names while `deviceSubfolder` was left as it was.
    /// Planted fault: OFP_PLANT_OWNFOLDER.
    static func homes(in device: URL, named mine: String? = deviceSubfolder) -> [URL] {
        let env = ProcessInfo.processInfo.environment, known = env["OFP_PLANT_ONEFOLDER"] == nil ? homes : Array(homes.prefix(1))
        guard let mine else { return [] }
        return (homes.contains(mine) || env["OFP_PLANT_OWNFOLDER"] != nil ? known : [mine]).map { device.appendingPathComponent($0) }
    }
    /// Every copy of one shared file: in each device's folder, and straight in `macs`.
    public static func copies(of name: String, macs: URL) -> [URL] {
        let fm = FileManager.default
        return (((try? fm.contentsOfDirectory(atPath: macs.path)) ?? []).flatMap { homes(in: macs.appendingPathComponent($0)) } + [macs])
            .map { $0.appendingPathComponent(name) }.filter { fm.fileExists(atPath: $0.path) }
    }
    /// Reads the same dates the checker accepts, fractions of a second too: a file with them passed every check and was then not read
    /// (SDK 1.15.0). What the SDK writes is unchanged. Planted fault: OFP_PLANT_NOFRACTIONS.
    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        let strict = ProcessInfo.processInfo.environment["OFP_PLANT_NOFRACTIONS"] != nil  // as `.iso8601` reads on older systems
        d.dateDecodingStrategy = .custom { from in
            let s = try from.singleValueContainer().decode(String.self)
            guard !(strict && s.contains(".")), let v = date(s) else {
                throw DecodingError.dataCorrupted(.init(codingPath: from.codingPath, debugDescription: "not a date (G2)"))
            }
            return v
        }
        return d
    }
    typealias Found = DoneList
    static func scanDone(app: String, macs: URL, isLocal: (URL) -> Bool, now: Date = .now) -> Found? {
        let d = PriorityKit.decoder()
        let fm = FileManager.default
        let files = PriorityKit.copies(of: "Done for \(app).json", macs: macs)
        var waiting: Date? = nil
        var read: [(file: DoneFile, url: URL)] = []
        for f in files {
            if isLocal(f) {
                let data = try? Data(contentsOf: f)
                if let file = data.flatMap({ try? d.decode(DoneFile.self, from: $0) }) { read.append((file, f)) }
                else if let changed = halfWritten(f, data, now: now) { waiting = max(waiting ?? .distantPast, changed) }
            } else {
                try? fm.startDownloadingUbiquitousItem(at: f)
                let changed = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantFuture
                waiting = max(waiting ?? .distantPast, changed)
            }
        }
        guard let pick = read.filter({ $0.file.format == doneFormat && $0.file.app == app })
            .max(by: { newer(($1.file.written, $1.url), than: ($0.file.written, $0.url), now: now) }) else { return nil }
        let newest = pick.file
        if let w = waiting, w > newest.written { return nil }
        notePing(newest.ping, app: app); noteLatest(newest.latestSdk)
        return DoneList(written: newest.written, items: newest.items, feedWritten: newest.feedWritten, feedCount: newest.feedCount, count: newest.count,
                        ping: newest.ping, latestSdk: newest.latestSdk, file: pick.url)
    }
    /// Cloud conflicted copies of one shared file, such as "Done for X.json", in any device's
    /// folder or straight in `macs`. The readers never open them (exact names only); this says they are there, so an answer inside
    /// one is shown, not silently lost. `name` is the file's own name, e.g.
    /// "Done for X.json".
    public static func conflictedCopies(of name: String, macs: URL) -> [URL] {
        let fm = FileManager.default, stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        let dirs = ((try? fm.contentsOfDirectory(atPath: macs.path)) ?? []).flatMap { homes(in: macs.appendingPathComponent($0)) } + [macs]
        return dirs.flatMap { dir in
            ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter {
                $0.hasPrefix(stem + " (") && $0.hasSuffix(")." + ext) && $0.lowercased().contains("conflict")
            }.sorted().map { dir.appendingPathComponent($0) }
        }
    }
    /// `newer`, for the readers in ForemostTwoWay (G9). Planted fault: OFP_PLANT_HANDOFFCLOCK goes by the time alone.
    public static func believed(_ a: (written: Date, url: URL), over b: (written: Date, url: URL), now: Date) -> Bool {
        if ProcessInfo.processInfo.environment["OFP_PLANT_HANDOFFCLOCK"] != nil { return (a.written, a.url.path) > (b.written, b.url.path) }
        return newer(a, than: b, now: now)
    }
    /// How far ahead of this Mac's clock a file's `written` may be before it is taken as a wrong clock (SDK 1.12, gap 9).
    public static let clockSlack: TimeInterval = 3600
    /// Which of two files from different Macs to trust as newer. A file stamped more than `clockSlack` ahead of this Mac's clock
    /// came from a Mac whose clock is wrong: any file with a believable time beats it, so one fast clock can't win for a day
    ///. Among believable files, or among wrong ones, the later time wins; same time, later path.
    public static func newer(_ a: (Date, URL), than b: (Date, URL), now: Date = .now) -> Bool {
        let fa = a.0 > now.addingTimeInterval(clockSlack), fb = b.0 > now.addingTimeInterval(clockSlack)
        if fa != fb { return !fa }
        return (a.0, a.1.path) > (b.0, b.1.path)
    }
    /// What to do with the done list: ids to finish now and ids to reopen. `alreadyHandled` holds "id|at" keys the app already
    /// acted on, so each check-off is acted on once.
    /// Only each id's latest entry counts; at the same moment an undo wins over a check-off.
    /// `finishedHere`: ids this app finished because of a Done file. When given, only those are reopened on an undo (done-file spec:
    /// reopen only what the file finished). nil reopens every undone id, as before.
    public static func actions(_ done: [Done], alreadyHandled: Set<String>, finishedHere: Set<String>? = nil) -> (finish: [String], reopen: [String]) {
        var latest: [String: Done] = [:], order: [String] = []
        for d in done {
            guard let old = latest[d.id] else { latest[d.id] = d; order.append(d.id); continue }
            if d.at > old.at || (d.at == old.at && d.undone) { latest[d.id] = d }
        }
        var finish: [String] = [], reopen: [String] = []
        for id in order {
            let d = latest[id]!
            if alreadyHandled.contains(key(d)) || alreadyHandled.contains(secondsKey(d)) { continue }
            if d.undone { if finishedHere?.contains(id) ?? true { reopen.append(id) } } else { finish.append(id) }
        }
        return (finish, reopen)
    }
    /// "id|milliseconds", plus "|undone" for an undo.
    public static func key(_ d: Done) -> String { d.id + "|" + String(Int64((d.at.timeIntervalSince1970 * 1000).rounded())) + (d.undone ? "|undone" : "") }
    /// The first kit's key (seconds), still honored so apps that saved those keys don't act twice.
    static func secondsKey(_ d: Done) -> String { d.id + "|" + String(Int(d.at.timeIntervalSince1970)) + (d.undone ? "|undone" : "") }

    /// Why nothing was written: rules broken (each starts with its number), no such folder, or the drive did not answer in time.
    public enum KitError: Error, Equatable { case invalid([String]), noFolder(String), timedOut(String) }

    /// A folder the user picks once in your app (with .fileImporter, folders only), such as one in iCloud Drive, to share through
    /// with apps from any company. Save what they picked, then pass `url()` as the folder to writeFeed(to:) and readDone(macs:).
    public enum SharedFolder {
        /// Where the choice is kept in the app's settings.
        public static let key = "priorityKitSharedFolder"
        /// Keeps the folder the user picked. False: macOS gave no lasting permission for it.
        @discardableResult public static func save(_ url: URL, _ d: UserDefaults = .standard) -> Bool {
            #if os(macOS)
            let data = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            #else
            let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
            #endif
            guard let data else { return false }
            d.set(data, forKey: key); return true
        }
        /// The picked folder, opened for this app, or nil when none is picked or it is gone.
        public static func url(_ d: UserDefaults = .standard) -> URL? {
            lock.lock(); defer { lock.unlock() }
            guard let data = d.data(forKey: key) else { return nil }
            // Opened once and kept: each opening that was never closed used up a little of what a sandboxed app may hold, until it could
            // no longer open the folder (SDK 1.15.0). Planted fault: OFP_PLANT_STARTEACH.
            if let o = opened, o.data == data, ProcessInfo.processInfo.environment["OFP_PLANT_STARTEACH"] == nil { return o.url }
            var stale = false
            #if os(macOS)
            let opts: URL.BookmarkResolutionOptions = .withSecurityScope
            #else
            let opts: URL.BookmarkResolutionOptions = []
            #endif
            guard let url = try? URL(resolvingBookmarkData: data, options: opts, relativeTo: nil, bookmarkDataIsStale: &stale) else { return nil }
            if let o = opened, o.held { o.url.stopAccessingSecurityScopedResource() }
            let held = url.startAccessingSecurityScopedResource(); starts += 1
            if stale { save(url, d) }
            opened = (d.data(forKey: key) ?? data, url, held)
            return url
        }
        /// Forgets the folder.
        public static func clear(_ d: UserDefaults = .standard) {
            lock.lock(); defer { lock.unlock() }
            if let o = opened, o.held { o.url.stopAccessingSecurityScopedResource() }
            opened = nil; d.removeObject(forKey: key)
        }
        private static let lock = NSLock()
        nonisolated(unsafe) private static var opened: (data: Data, url: URL, held: Bool)?
        /// How many times a folder was opened, for the test.
        nonisolated(unsafe) private(set) static var starts = 0
    }
}
