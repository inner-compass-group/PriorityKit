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
        /// H8 (SDK 1.15): the whole task, when the user moves it. The note as written, web addresses in the title or note, and the task's own OmniFocus link.
        public var note: String?, links: [String]?, omnifocus: String?
        /// H8: his flag, and 1 (first) to 5. `priorityFrom` says "title" (the {1} to {5} he typed) or "ranking".
        public var flagged: Bool?, priority: Int?, priorityFrom: String?
        /// H8: OmniFocus's repeat rule, as an iCalendar rule ("FREQ=WEEKLY"). `attachment`: a picture or file is in OmniFocus and can't come along.
        public var repeats: String?, attachment: Bool?
        /// H8: the day he planned to do it. Its own
        /// date: never a due date, never a start date. Planted fault: OFP_PLANT_NOHANDOFFPLANNED.
        public var planned: Date?
        /// H8: when the user pressed Move. If you hold the task already with an older `at`, save these parts too and give it a new `at`.
        public var movedAt: Date?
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
            id = try c.decode(String.self, forKey: .id); try PriorityKit.named(id, c)
            // No name reads as an empty one: leaving the item out would tell an app that holds it that it was withdrawn. Planted fault: OFP_PLANT_NAMELESSLOST.
            name = ProcessInfo.processInfo.environment["OFP_PLANT_NAMELESSLOST"] == nil ? (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "" : try c.decode(String.self, forKey: .name)
            project = (try? c.decodeIfPresent(String.self, forKey: .project)) ?? ""; folders = (try? c.decodeIfPresent([String].self, forKey: .folders)) ?? []
            tags = (try? c.decodeIfPresent([String].self, forKey: .tags)) ?? []; why = (try? c.decodeIfPresent(String.self, forKey: .why)) ?? ""
            tagged = (try? c.decodeIfPresent(Bool.self, forKey: .tagged)) ?? false
            // Planted fault for H7_aHandOffCarriesItsDatesAndLength: a reader that drops them.
            if ProcessInfo.processInfo.environment["OFP_PLANT_NOHANDOFFDATES"] == nil {
                due = try? c.decodeIfPresent(Date.self, forKey: .due); minutes = try? c.decodeIfPresent(Int.self, forKey: .minutes)
                // No task takes 0 minutes or less: that is no estimate. Planted fault: OFP_PLANT_ZEROMINUTES.
                if let m = minutes, m < 1, ProcessInfo.processInfo.environment["OFP_PLANT_ZEROMINUTES"] == nil { minutes = nil }
                start = try? c.decodeIfPresent(Date.self, forKey: .start)
            }
            // H8. Something of the wrong kind is left out, and the task still comes through. Planted faults: OFP_PLANT_NOHANDOFFNOTE, OFP_PLANT_NOHANDOFFLINKS, OFP_PLANT_ANYPRIORITY.
            let env = ProcessInfo.processInfo.environment
            if env["OFP_PLANT_NOHANDOFFNOTE"] == nil { note = try? c.decodeIfPresent(String.self, forKey: .note) }
            if env["OFP_PLANT_NOHANDOFFLINKS"] == nil { links = try? c.decodeIfPresent([String].self, forKey: .links); omnifocus = try? c.decodeIfPresent(String.self, forKey: .omnifocus) }
            flagged = try? c.decodeIfPresent(Bool.self, forKey: .flagged); priority = try? c.decodeIfPresent(Int.self, forKey: .priority)
            if let p = priority, !(1...5).contains(p), env["OFP_PLANT_ANYPRIORITY"] == nil { priority = nil }
            priorityFrom = priority == nil ? nil : try? c.decodeIfPresent(String.self, forKey: .priorityFrom)
            repeats = try? c.decodeIfPresent(String.self, forKey: .repeats); attachment = try? c.decodeIfPresent(Bool.self, forKey: .attachment)
            movedAt = try? c.decodeIfPresent(Date.self, forKey: .movedAt)
            if env["OFP_PLANT_NOHANDOFFPLANNED"] == nil { planned = try? c.decodeIfPresent(Date.self, forKey: .planned) }
        }
    }
    /// H9 (SDK 1.15): what an app keeps of a handed task, said in its receipt (`keeps`). the task manager moves a task only to an app that keeps
    /// everything that task has; say only what is saved and shown in your app.
    enum HandOffField: String, Codable, CaseIterable, Sendable { case note, links, flagged, priority, due, start, planned, minutes, repeats, tags }
    struct HandOffList: Equatable, Sendable {
        /// When the task manager wrote it, and how many it says it holds (echo it back as `sentCount`, H3).
        public var written: Date, count: Int, items: [HandOffItem]
        /// Ids the user said are in the wrong app (H4), or filed for another app that has them now (H14): drop your copy.
        public var removed: [String]
        /// H14 (SDK 1.15): for the ids in `removed` that another app has now, that app's name, so yours can say where it went.
        public var nowIn: [String: String] = [:]
        /// SDK 1.15: when each of `removed` was marked (H4).
        public var removedAt: [String: Date] = [:]
        /// SDK 1.15: whether your copy goes. `movedAt`: the press saved with your copy (H13), nil for one never moved whole. A mark older than it, or one
        /// that only says another app has the task, never takes a task moved to you, even when every list has lost sight of the move (a folder
        /// put back to an earlier day): yours may be the only copy (H4, H14). Planted fault: OFP_PLANT_DROPSANY.
        public func drops(_ id: String, movedAt: Date?) -> Bool {
            guard removed.contains(id) else { return false }
            guard let movedAt, ProcessInfo.processInfo.environment["OFP_PLANT_DROPSANY"] == nil else { return true }
            return nowIn[id] == nil && (removedAt[id] ?? .distantPast) > movedAt
        }
        /// H10 (SDK 1.15): ids that left OmniFocus because the user moved them to your app. Your copy is now the only one: keep it, and put it in
        /// your feed once it is no longer in `items`. An id that leaves `items` and is not named here was finished or withdrawn.
        public var moved: [Moved] = []
        public struct Moved: Codable, Equatable, Sendable { public var id: String, at: Date }
    }
    /// One task your app took (H2).
    struct Taken: Equatable, Sendable {
        public var id: String, at: Date
        /// SDK 1.13.0: true once your app has finished the task, so the task manager can show it done (HandOff status). Defaults to false,
        /// the only value 1.12.2 and earlier could write.
        public var done: Bool
        /// SDK 1.15 (H12): the item in your app, by your own address ("yourapp://item/3"), the same as `link` on its row in your feed, so ICG
        /// Foremost knows the two are one task whatever it is called. An address of any other kind is left out.
        public var link: URL?
        /// SDK 1.15 (H13): the `movedAt` of the whole task you have saved, kept with your copy, so the task manager knows which press of Move this
        /// answers. Never one read from the list just now: your copy may be from before that press, with only the title.
        public var movedAt: Date?
        public init(id: String, at: Date, done: Bool = false) { self.id = id; self.at = at; self.done = done }
        /// SDK 1.15: with the item's own address (H12) and the press it answers (H13). The first form is kept as it was, so 1.14 code compiles unchanged.
        public init(id: String, at: Date, done: Bool = false, link: URL?, movedAt: Date? = nil) { self.id = id; self.at = at; self.done = done; self.link = link; self.movedAt = movedAt }
        /// SDK 1.15: for an item you saved just now, whole. It answers that item's press (H13), and `at` is never older than its `movedAt`, so a move counts even when this device's clock is
        /// behind the one where Move was pressed (H10). Planted fault: OFP_PLANT_SLOWCLOCK.
        public init(_ item: HandOffItem, at: Date = .now, done: Bool = false, link: URL? = nil) {
            self.init(id: item.id, at: ProcessInfo.processInfo.environment["OFP_PLANT_SLOWCLOCK"] == nil ? max(at, item.movedAt ?? at) : at, done: done, link: link, movedAt: item.movedAt)
        }
    }
    /// One task your app gives back or refuses, with why (H5).
    struct GivenBack: Equatable, Sendable {
        public var id: String, at: Date, why: String
        public init(id: String, at: Date, why: String) { self.id = id; self.at = at; self.why = why }
    }

    /// An id of blanks names nothing, like a missing one (H8): writeTaken would refuse the whole receipt for it. Planted fault: OFP_PLANT_BLANKID.
    internal static func named<K: CodingKey>(_ id: String, _ c: KeyedDecodingContainer<K>) throws {
        guard id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, ProcessInfo.processInfo.environment["OFP_PLANT_BLANKID"] == nil else { return }
        throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "a blank id (H8)"))
    }
    /// When a list that can't be read last changed. A date from a clock over an hour ahead is not believed (G9): when it arrived or changed on
    /// this device stands in, so it holds the others up for 60 days at most, never until that date. Planted fault: OFP_PLANT_AHEADFILE.
    internal static func lastChange(_ file: Date?, here: Date?, now: Date) -> Date {
        guard let file, file > now.addingTimeInterval(PriorityKit.clockSlack), ProcessInfo.processInfo.environment["OFP_PLANT_AHEADFILE"] == nil else { return file ?? .distantFuture }
        return min(here ?? now, now)
    }
    /// The newest "For <App>.json" under <shared folder>/Task Manager/ (or straight in a picked folder), with the same limits as readDone (G4).
    /// nil says nothing about any task: drop nothing, keep what you hold, read again later (H10). It is nil too when any device's list that could
    /// matter is there but can't be read now (half written, empty, not downloaded): it may be the newest, or name a task moved to you.
    /// One not changed for 60 days no longer holds the others up. Planted fault: OFP_PLANT_HALFLIST.
    static func readHandOff(app: String, macs: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal, seconds: Double = 10) -> HandOffList? {
        limited(seconds) { () -> HandOffList? in
            struct Removed: Decodable {
                var id: String, at: Date?, nowIn: String?
                enum CodingKeys: String, CodingKey { case id, at, nowIn }
                init(from decoder: Decoder) throws { let c = try decoder.container(keyedBy: CodingKeys.self); id = try c.decode(String.self, forKey: .id); try PriorityKit.named(id, c); at = try? c.decodeIfPresent(Date.self, forKey: .at)
                    nowIn = (try? c.decodeIfPresent(String.self, forKey: .nowIn)).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
            }
            // A mark with no id names nothing and is passed over; a move or an item with no id could be any task, so that list can't be trusted (H8).
            struct Mark: Decodable { var it: Removed?; init(from decoder: Decoder) throws { it = try? Removed(from: decoder); if it == nil, ProcessInfo.processInfo.environment["OFP_PLANT_ONEBADMARK"] != nil { throw CocoaError(.coderInvalidValue) } } }
            struct File: Decodable { var format: String; var app: String; var written: Date; var count: Int?; var items: [HandOffItem]?; var removed: [Mark]?; var moved: [Removed]?
                var marks: [Removed] { (removed ?? []).compactMap(\.it) } }
            struct Kind: Decodable { var format: String; var app: String }
            let d = PriorityKit.decoder()
            let fm = FileManager.default
            let files = PriorityKit.copies(of: "For \(app).json", macs: macs)
            var best: (File, URL)?, unread: Date?
            let env = ProcessInfo.processInfo.environment, now = Date()
            func changed(_ f: URL) -> Date {
                let v = try? f.resourceValues(forKeys: [.contentModificationDateKey, .attributeModificationDateKey])
                return PriorityKit.lastChange(v?.contentModificationDate, here: v?.attributeModificationDate, now: now)
            }
            // From every device's list, not only the newest: one that never heard of the move may have written last (H10). Planted fault: OFP_PLANT_MOVEDNEWEST.
            var moved: [String: Date] = [:]
            // The same for Wrong App (H4): each device keeps its own marks, so a newer list from another still offers the task (Device2 for Sample App,
            // Dec 28 2026). 30 days, so a retired device's old list doesn't hold a mark for good. Planted faults: OFP_PLANT_REMOVEDNEWEST, OFP_PLANT_REMOVEDFOREVER.
            var wrong: [String: Date] = [:]
            // Filed for another app that has it now (H14), and the whole tasks he pressed Move for, by every device's list (H4).
            var refiled: [String: (at: Date, app: String)] = [:], pressed: [String: HandOffItem] = [:]
            let forever = ProcessInfo.processInfo.environment["OFP_PLANT_REMOVEDFOREVER"] != nil
            for f in files {
                guard isLocal(f) else {
                    // Not here yet: ask for it, and wait for it.
                    try? fm.startDownloadingUbiquitousItem(at: f)
                    unread = max(unread ?? .distantPast, changed(f)); continue
                }
                let data = try? Data(contentsOf: f)
                // Another app's list, or another kind of file, is not ours. A newer hand-off format is ours and can't be read.
                if let k = data.flatMap({ try? d.decode(Kind.self, from: $0) }), k.app != app || (k.format != handOffFormat && !k.format.hasPrefix("omnifocus-handoff-")) { continue }
                // No `items` at all is not an empty list: every task would read as withdrawn. Planted fault: OFP_PLANT_NOITEMS.
                guard let file = data.flatMap({ try? d.decode(File.self, from: $0) }), file.format == handOffFormat, file.items != nil || env["OFP_PLANT_NOITEMS"] != nil else {
                    if env["OFP_PLANT_HALFLIST"] == nil { unread = max(unread ?? .distantPast, changed(f)) }
                    continue
                }
                // A move with an odd time still names your only copy: the list's own time stands in.
                for m in file.moved ?? [] { let at = m.at ?? file.written; moved[m.id] = max(moved[m.id] ?? .distantPast, at) }
                // A mark from a clock more than an hour ahead is not believed (G9).
                for r in file.marks {
                    let at = r.at ?? file.written
                    guard at < now.addingTimeInterval(PriorityKit.clockSlack), forever || now.timeIntervalSince(at) < 30 * 86_400 else { continue }
                    if let to = r.nowIn { if at > refiled[r.id]?.at ?? .distantPast { refiled[r.id] = (at, to) } } else { wrong[r.id] = max(wrong[r.id] ?? .distantPast, at) }
                }
                for i in file.items ?? [] { if let at = i.movedAt, at > pressed[i.id]?.movedAt ?? .distantPast { pressed[i.id] = i } }
                if best.map({ PriorityKit.believed((file.written, f), over: ($0.0.written, $0.1), now: now) }) ?? true { best = (file, f) }
            }
            // Planted fault: OFP_PLANT_OLDCLOUD waits only for one newer than the best.
            if let u = unread, let b = best, u > b.0.written || (u > now.addingTimeInterval(-60 * 86_400) && env["OFP_PLANT_OLDCLOUD"] == nil) { return nil }
            if ProcessInfo.processInfo.environment["OFP_PLANT_MOVEDNEWEST"] != nil { moved = Dictionary((best?.0.moved ?? []).map { ($0.id, $0.at ?? .distantPast) }, uniquingKeysWith: { a, _ in a }) }
            let all = ProcessInfo.processInfo.environment["OFP_PLANT_NOMOVEDLIST"] == nil ? moved.sorted { $0.key < $1.key }.map { HandOffList.Moved(id: $0.key, at: $0.value) } : []
            return best.map {
                // The newest list's own marks stand however old, but no mark takes a moved task: yours may be the only copy (H4, H10; Device2's random
                // orders, Dec 29 2026). A device that sends a task whole speaks for it until it takes that back, clears it, or 30 days pass: until then
                // it may be clearing it this minute, so a mark from another device waits for it, and the whole task is read from its list, whatever the
                // newest list knows. `count` stays the newest list's own, to echo as it is (H3). Planted faults: OFP_PLANT_REMOVEDMOVED,
                // OFP_PLANT_OWNMARK (the list's own mark takes a moved task), OFP_PLANT_OLDMARK (the press is looked for only in the newest list),
                // OFP_PLANT_LISTEDTWICE (a task twice, or marked and still offered).
                let written = $0.0.written, here = $0.0.items ?? [], marks = $0.0.marks, offered = Set(here.map(\.id))
                var sent: [String: Date] = env["OFP_PLANT_OLDMARK"] == nil ? pressed.compactMapValues(\.movedAt) : [:]
                if env["OFP_PLANT_OLDMARK"] != nil { for i in here { if let at = i.movedAt { sent[i.id] = at } } }
                func kept(_ id: String, _ at: Date) -> Bool {
                    env["OFP_PLANT_REMOVEDMOVED"] == nil && (moved[id] != nil || (sent[id].map { $0 >= at || now.timeIntervalSince($0) < 30 * 86_400 } ?? false))
                }
                // H14: that another app has it is worked out, not pressed, so it never takes a task he pressed Move for, nor one a later list offers
                // you again. Planted faults: OFP_PLANT_REFILEWINS, OFP_PLANT_REFILESTAYS.
                func stays(_ id: String, _ at: Date) -> Bool {
                    (env["OFP_PLANT_REFILEWINS"] == nil && (moved[id] != nil || sent[id] != nil)) || (offered.contains(id) && at < written && env["OFP_PLANT_REFILESTAYS"] == nil)
                }
                let own = marks.filter { m in m.nowIn != nil ? !stays(m.id, m.at ?? written) : env["OFP_PLANT_OWNMARK"] != nil || !kept(m.id, m.at ?? written) }.map(\.id)
                let newestOnly = env["OFP_PLANT_REMOVEDNEWEST"] != nil
                let gone = newestOnly ? [] : Set(wrong.filter { !kept($0.key, $0.value) }.keys).union(refiled.filter { !stays($0.key, $0.value.at) }.keys).subtracting(own).sorted()
                var seen = Set(own + gone); if env["OFP_PLANT_LISTEDTWICE"] != nil { seen = [] }
                let whole = env["OFP_PLANT_OLDMARK"] != nil ? [:] : pressed.filter { moved[$0.key] == nil && now.timeIntervalSince($0.value.movedAt ?? .distantPast) < 30 * 86_400 }
                let back = whole.values.filter { !offered.contains($0.id) }.sorted { $0.id < $1.id }
                let items = (here.map { whole[$0.id] ?? $0 } + back).filter { env["OFP_PLANT_LISTEDTWICE"] != nil ? !gone.contains($0.id) : seen.insert($0.id).inserted }
                let out = Set(own + gone), names = Dictionary(marks.compactMap { m in m.nowIn.map { (m.id, $0) } }, uniquingKeysWith: { a, _ in a }).merging(refiled.mapValues(\.app)) { a, _ in a }
                let when = Dictionary(marks.map { ($0.id, $0.at ?? written) }, uniquingKeysWith: max).merging(wrong, uniquingKeysWith: max).merging(refiled.mapValues(\.at)) { a, _ in a }
                return HandOffList(written: written, count: $0.0.count ?? here.count, items: items, removed: own + gone,
                                   nowIn: names.filter { out.contains($0.key) && wrong[$0.key] == nil }, removedAt: when.filter { out.contains($0.key) }, moved: all)
            }
        }.flatMap { $0 }
    }

    /// Your receipt, "omnifocus-taken.json" in your app's folder (H2, H3): what you took, what you give back and what you refused, and the
    /// count you read, so both sides can match. Written whole, in place, never over a missing folder.
    /// saved (H11): every task in `taken` is on disk now, and stays in your app when it leaves the list as moved. Planted fault: OFP_PLANT_NOSAVED.
    /// `at` in `taken` is written in whole seconds, rounded up, so it is never older than the `movedAt` it answers (H10). An id both taken and given back,
    /// or refused, is written only as given back: you don't hold it. Planted faults: OFP_PLANT_ATCUT, OFP_PLANT_TAKENANDBACK.
    static func writeTaken(app: String, taken: [Taken], givenBack: [GivenBack] = [], refused: [GivenBack] = [], sentCount: Int?, keeps: [HandOffField]? = nil, saved: Bool = false, to folder: URL, seconds: Double = 10) throws {
        struct Entry: Encodable { var id: String; var at: Date; var done: Bool; var link: String?; var movedAt: Date? }
        struct Back: Encodable { var id: String; var at: Date; var why: String }
        struct File: Encodable { var format: String; var app: String; var taken: [Entry]; var sentCount: Int?; var sentBack: [Back]; var refused: [Back]; var keeps: [String]?; var saved: Bool? }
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
        let env = ProcessInfo.processInfo.environment, back = env["OFP_PLANT_TAKENANDBACK"] == nil ? Set((givenBack + refused).map(\.id)) : []
        // Less than a thousandth over is a whole second a Double could not hold exactly.
        func up(_ d: Date) -> Date { env["OFP_PLANT_ATCUT"] == nil ? Date(timeIntervalSince1970: (d.timeIntervalSince1970 - 0.001).rounded(.up)) : d }
        // Only an app's own address (H12). Planted fault: OFP_PLANT_ANYTAKENLINK.
        func own(_ u: URL) -> String? {
            guard let s = u.scheme?.lowercased(), u.host != nil else { return nil }
            return ["http", "https", "file", "javascript", "data", "ftp", "smb", "afp"].contains(s) && env["OFP_PLANT_ANYTAKENLINK"] == nil ? nil : u.absoluteString
        }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try e.encode(File(format: takenFormat, app: app, taken: taken.filter { !back.contains($0.id) }.map { Entry(id: $0.id, at: up($0.at), done: $0.done, link: $0.link.flatMap(own),
                                         // H13: the press this copy answers, as it was read. Planted fault: OFP_PLANT_NOPRESS.
                                         movedAt: env["OFP_PLANT_NOPRESS"] == nil ? $0.movedAt.map { Date(timeIntervalSince1970: $0.timeIntervalSince1970.rounded()) } : nil) }, sentCount: sentCount,
                                     sentBack: givenBack.map { Back(id: $0.id, at: $0.at, why: $0.why) }, refused: refused.map { Back(id: $0.id, at: $0.at, why: $0.why) },
                                     keeps: keeps.map { Set($0).map(\.rawValue).sorted() },
                                     saved: saved && ProcessInfo.processInfo.environment["OFP_PLANT_NOSAVED"] == nil ? true : nil))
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
    /// A name with none of those gets 16 characters worked out from it, so two such apps never share one (1.15.0). Planted fault: OFP_PLANT_EMPTYPING.
    static func pingSafe(_ app: String) -> String {
        let plain = String(app.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }.map(Character.init))
        guard plain.isEmpty, ProcessInfo.processInfo.environment["OFP_PLANT_EMPTYPING"] == nil else { return plain }
        return String(PriorityKit.checksum(ids: [app]).prefix(16))
    }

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
    /// Hears a ping until the Listener is released (P2).
    static func listen(_ p: Ping, _ handler: @escaping @Sendable () -> Void) -> Listener { Listener(p.name, handler) }
}
