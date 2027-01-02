import Foundation
#if canImport(PriorityKit)
import PriorityKit
#endif

/// The parts of the full OmniFocus record that stand in a word of their own (H25), and the plain list any app can show in task details (H26).
public extension PriorityKit.HandOffItem {
    static let unsupported = "unsupported", failed = "failed", leftOut = "leftOut"

    /// What is set on the task itself. A word missing here comes from around it, or is not set at all.
    struct Own: Codable, Equatable, Sendable {
        public var due: Date?, start: Date?, planned: Date?, flagged: Bool?, doneAt: Date?, droppedAt: Date?
        public var extra: [String: PriorityKit.JSONValue] = [:]
        enum CodingKeys: String, CodingKey, CaseIterable { case due, start, planned, flagged, doneAt, droppedAt }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            due = try PriorityKit.dayOrTime(c, .due); start = try PriorityKit.dayOrTime(c, .start); planned = try PriorityKit.dayOrTime(c, .planned); flagged = try c.decodeIfPresent(Bool.self, forKey: .flagged); doneAt = try c.decodeIfPresent(Date.self, forKey: .doneAt); droppedAt = try c.decodeIfPresent(Date.self, forKey: .droppedAt)
            extra = try PriorityKit.others(than: CodingKeys.allCases.map(\.rawValue), in: decoder)
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(due, forKey: .due); try c.encodeIfPresent(start, forKey: .start); try c.encodeIfPresent(planned, forKey: .planned); try c.encodeIfPresent(flagged, forKey: .flagged); try c.encodeIfPresent(doneAt, forKey: .doneAt); try c.encodeIfPresent(droppedAt, forKey: .droppedAt)
            try PriorityKit.write(extra, to: encoder)
        }
        public init() {}
    }
    struct TagRef: Codable, Equatable, Sendable {
        public var id: String, name: String
        /// The names of the tags it stands under, the outermost first.
        public var path: [String]?
        public var extra: [String: PriorityKit.JSONValue] = [:]
        enum CodingKeys: String, CodingKey, CaseIterable { case id, name, path }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name); path = try c.decodeIfPresent([String].self, forKey: .path)
            extra = try PriorityKit.others(than: CodingKeys.allCases.map(\.rawValue), in: decoder)
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id); try c.encode(name, forKey: .name); try c.encodeIfPresent(path, forKey: .path)
            try PriorityKit.write(extra, to: encoder)
        }
        public init(id: String, name: String, path: [String]? = nil) { self.id = id; self.name = name; self.path = path }
    }
    struct Place: Codable, Equatable, Sendable {
        public var id: String?, name: String?, kind: String?
        public var extra: [String: PriorityKit.JSONValue] = [:]
        enum CodingKeys: String, CodingKey, CaseIterable { case id, name, kind }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(String.self, forKey: .id); name = try c.decodeIfPresent(String.self, forKey: .name); kind = try c.decodeIfPresent(String.self, forKey: .kind)
            extra = try PriorityKit.others(than: CodingKeys.allCases.map(\.rawValue), in: decoder)
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(id, forKey: .id); try c.encodeIfPresent(name, forKey: .name); try c.encodeIfPresent(kind, forKey: .kind)
            try PriorityKit.write(extra, to: encoder)
        }
        public init(id: String?, name: String?, kind: String?) { self.id = id; self.name = name; self.kind = kind }
    }
    struct FileRef: Codable, Equatable, Sendable {
        public var name: String?, kind: String?, bytes: Int?
        /// H30: 64 lowercase hex digits, there when the sender left a copy for your app.
        public var sha256: String?
        /// H35: where this picture stands in the note, counted in Unicode scalars from its start. One picture can stand in more than one place. Only
        /// the whole numbers of the list; anything else in it stays in `extra` as it came. `HandOffItem.noteWithFiles` puts them in their places.
        public var noteAt: [Int]?
        public var extra: [String: PriorityKit.JSONValue] = [:]
        enum CodingKeys: String, CodingKey, CaseIterable { case name, kind, bytes, sha256, noteAt }
        public init(name: String?, kind: String? = nil, bytes: Int? = nil, sha256: String? = nil) { self.name = name; self.kind = kind; self.bytes = bytes; self.sha256 = sha256 }
        public init(name: String?, kind: String? = nil, bytes: Int? = nil, sha256: String? = nil, noteAt: [Int]?) { self.init(name: name, kind: kind, bytes: bytes, sha256: sha256); self.noteAt = noteAt }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decodeIfPresent(String.self, forKey: .name); kind = try c.decodeIfPresent(String.self, forKey: .kind); bytes = try c.decodeIfPresent(Int.self, forKey: .bytes)
            // H23: anything but a real checksum stays where a word that can't be read stays, and proves nothing.
            let sum = try c.decodeIfPresent(PriorityKit.JSONValue.self, forKey: .sha256)
            if case .text(let s)? = sum, PriorityKit.isChecksum(s) { sha256 = s }
            // H35: a place that is not a whole number never costs the file, or the other places. The word is then kept as it came too.
            let places = try c.decodeIfPresent(PriorityKit.JSONValue.self, forKey: .noteAt), read = places.map(Self.places); noteAt = read?.at
            let asCame = [sum != nil && sha256 == nil ? "sha256" : nil, read?.all == false ? "noteAt" : nil]
            extra = try PriorityKit.others(than: CodingKeys.allCases.map(\.rawValue).filter { !asCame.contains($0) }, in: decoder)
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(name, forKey: .name); try c.encodeIfPresent(kind, forKey: .kind); try c.encodeIfPresent(bytes, forKey: .bytes); try c.encodeIfPresent(sha256, forKey: .sha256)
            // Planted fault: OFP_PLANT_PLACELOST.
            let raw = extra["noteAt"], asCame = raw.map { Self.places($0).at == noteAt } ?? false, lost = ProcessInfo.processInfo.environment["OFP_PLANT_PLACELOST"] != nil
            if !asCame, !lost { try c.encodeIfPresent(noteAt, forKey: .noteAt) }
            try PriorityKit.write(extra.filter { ($0.key != "sha256" || sha256 == nil) && ($0.key != "noteAt" || asCame && !lost) }, to: encoder)
        }
        /// The whole numbers in the word, in the order they came, and whether that is all of it. nil: it is no list.
        private static func places(_ v: PriorityKit.JSONValue) -> (at: [Int]?, all: Bool) {
            guard case .list(let a) = v else { return (nil, false) }
            let whole = a.compactMap { if case .int(let n) = $0 { n } else { nil } }
            return (whole.isEmpty && !a.isEmpty ? nil : whole, whole.count == a.count)
        }
    }

    /// This item with the last known value of each word that OmniFocus could not give this time. The word stays named in `notGiven`, so the
    /// task is still not whole and `details` says the value is the last one known.
    internal func keepingWhatFailed(from old: Self) -> Self {
        let words = notGiven.filter { $0.value != Self.unsupported }.keys
        guard !words.isEmpty else { return self }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
        func object(_ i: Self) -> [String: PriorityKit.JSONValue]? {
            guard let d = try? e.encode(i), case .object(let o)? = try? JSONDecoder().decode(PriorityKit.JSONValue.self, from: d) else { return nil }
            return o
        }
        guard var mine = object(self), let last = object(old) else { return self }
        for w in words {
            if let part = w.split(separator: ".", maxSplits: 1).last.map(String.init), w.hasPrefix("own.") {
                guard case .object(let was)? = last["own"], let v = was[part] else { continue }
                var now: [String: PriorityKit.JSONValue] = [:]
                if case .object(let o)? = mine["own"] { now = o }
                if now[part] == nil { now[part] = v; mine["own"] = .object(now) }
            } else if mine[w] == nil, let v = last[w] { mine[w] = v }
        }
        guard let d = try? JSONEncoder().encode(mine), let out = try? PriorityKit.decoder().decode(Self.self, from: d) else { return self }
        return out
    }

    /// One line of the task's details: the word in the file, what to call it, and what to say.
    struct Detail: Equatable, Sendable, Identifiable {
        public var word: String, label: String, text: String
        public var id: String { word }
        public init(word: String, label: String, text: String) { self.word = word; self.label = label; self.text = text }
    }
    /// H26 (SDK 1.16): everything known of the task, in the order of OmniFocus's own inspector, for any app's task details. A part that holds
    /// nothing says "None"; one this OmniFocus does not have, one it could not give and one held back each say so, so none is taken for empty.
    /// `day` writes a date the way your app does. Planted faults: OFP_PLANT_DETAILSNONE, OFP_PLANT_DETAILSINHERITED, OFP_PLANT_DETAILSSHORT.
    func details(day: (Date) -> String) -> [Detail] {
        let env = ProcessInfo.processInfo.environment
        func say(_ word: String, _ label: String, _ text: String?) -> Detail {
            let t = text.flatMap { $0.isEmpty ? nil : $0 }
            if env["OFP_PLANT_DETAILSNONE"] == nil {
                switch notGiven[word] {
                case nil: break
                case Self.unsupported?: return Detail(word: word, label: label, text: "This version of OmniFocus does not have it")
                case Self.leftOut?: return Detail(word: word, label: label, text: "Left out on purpose")
                default: return Detail(word: word, label: label, text: t.map { $0 + " (last known; OmniFocus could not give it)" } ?? "OmniFocus could not give it")
                }
                if unread.contains(word), t == nil { return Detail(word: word, label: label, text: "Could not be read") }
            }
            return Detail(word: word, label: label, text: t ?? "None")
        }
        func from<V>(_ word: String, _ set: V?, _ counts: V?) -> String {
            guard own != nil, counts != nil, set == nil, notGiven["own." + word] == nil, env["OFP_PLANT_DETAILSINHERITED"] == nil else { return "" }
            return " (from its project or group)"
        }
        func date(_ word: String, _ label: String, _ v: Date?, _ mine: Date?) -> Detail { say(word, label, v.map { day($0) + from(word, mine, v) }) }
        func yes(_ v: Bool?) -> String? { v.map { $0 ? "Yes" : "No" } }
        let flagText = flagged.map { $0 ? "Yes" + (own != nil && own?.flagged != true && notGiven["own.flagged"] == nil && env["OFP_PLANT_DETAILSINHERITED"] == nil ? " (from its project or group)" : "") : "No" }
        let bells = reminders?.map { r -> String in
            let when = r.at.map(day) ?? r.minutesFromDue.map { $0 == 0 ? "When due" : "\(abs($0)) minutes \($0 < 0 ? "before" : "after") due" }
                ?? "Counted from its \(r.offsetFrom ?? "own") date"
            return when + (r.next.map { ", next \(day($0))" } ?? "") + (r.snoozed == true ? ", snoozed" : "")
        }.joined(separator: "\n")
        let again = repeats.map { rule in
            [rule, repeatFrom.map { $0 == .done ? "counted from when it is done" : "counted from its dates" }, repeatAnchor.map { "by its \($0.rawValue) date" },
             repeatCatchUp == true ? "missed ones are skipped" : nil].compactMap { $0 }.joined(separator: ", ")
        }
        let tagText = tagRefs.map { $0.map { (($0.path ?? []) + [$0.name]).joined(separator: " : ") } } ?? tags
        let length = note?.unicodeScalars.count ?? 0
        let fileText = files.map { $0.map { f in (f.name ?? "A file with no name") + (f.noteAt?.contains { (0...length).contains($0) } == true && length > 0 ? " (in the note)" : "") }.joined(separator: ", ") } ?? (attachment == true ? "There is one, in OmniFocus" : nil)
        var rows = [
            say("name", "Title", name),
            say("project", "Project", (folders + [project]).filter { !$0.isEmpty }.joined(separator: " : ")),
            say("tentative", "Inbox task meant for", tentative?.name), say("inbox", "In the inbox", yes(inbox)),
            say("tags", "Tags", tagText.joined(separator: ", ")),
            date("start", "Defer", start, own?.start), date("planned", "Planned", planned, own?.planned), date("due", "Due", due, own?.due),
            say("floating", "Times move with the time zone", yes(floating)),
            say("repeats", "Repeat", again), say("minutes", "Duration", minutesAsSet.map { "\($0) minutes" }),
            say("availability", "Status", droppedAt != nil ? "Dropped" : doneAt != nil ? "Completed" : availability ?? "Active"),
            say("flagged", "Flag", flagText), say("reminders", "Notifications", bells),
            date("doneAt", "Completed", doneAt, own?.doneAt), date("droppedAt", "Dropped", droppedAt, own?.droppedAt),
            say("added", "Added", added.map(day)), say("changed", "Changed", changed.map(day)),
            say("note", "Note", note), say("links", "Links", links?.joined(separator: "\n")),
            say("files", "Attachments", fileText), say("linkedFiles", "Linked files", linkedFiles?.joined(separator: "\n")),
            say("steps", "Subactions", steps.map { $0.map(\.name).joined(separator: "\n") }),
            say("inOrder", "Subactions in order", yes(inOrder)), say("doneWithSteps", "Finishes with its last subaction", yes(doneWithSteps)),
        ]
        let later = extra.keys.filter { !unread.contains($0) && $0 != "minutes" }.sorted()
        if !later.isEmpty { rows.append(Detail(word: "extra", label: "Kept, not shown by this version", text: later.joined(separator: ", "))) }
        return env["OFP_PLANT_DETAILSSHORT"] == nil ? rows : Array(rows.dropLast(3))
    }
}
