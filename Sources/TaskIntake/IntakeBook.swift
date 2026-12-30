import Foundation
#if canImport(ForemostTwoWay)
import ForemostTwoWay
import PriorityKit
#endif

/// An id your app does not hold any more, or never took: given back, refused, or let go (a Wrong App mark, or a task that left the list).
public struct IntakeAnswer: Codable, Equatable, Sendable {
    public var id: String, at: Date, why: String
    /// The saved task as it was, so giving it back can be undone and its extras are not lost if it is taken again.
    public var record: IntakeRecord?
    public var later: [String: IntakeWord]
    public init(id: String, at: Date, why: String, record: IntakeRecord? = nil, later: [String: IntakeWord] = [:]) {
        self.id = id; self.at = at; self.why = why; self.record = record; self.later = later
    }
    enum Word: String, CaseIterable { case id, at, why, record }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyWord.self)
        guard let at = try c.date(Word.at) else { throw DecodingError.valueNotFound(Date.self, .init(codingPath: c.codingPath, debugDescription: "at")) }
        self.init(id: try c.decode(String.self, forKey: AnyWord(Word.id)), at: at, why: try c.decode(String.self, forKey: AnyWord(Word.why)),
                  record: try c.decodeIfPresent(IntakeRecord.self, forKey: AnyWord(Word.record)), later: try c.later(than: Word.allCases.map(\.rawValue)))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyWord.self)
        try c.encode(id, forKey: AnyWord(Word.id)); try c.encode(at.exact, forKey: AnyWord(Word.at)); try c.encode(why, forKey: AnyWord(Word.why))
        try c.encodeIfPresent(record, forKey: AnyWord(Word.record)); try c.encode(later: later)
    }
}

/// Everything saved for one app on one device. Keep one book for each device: a device's receipt speaks for its own book only (H9, H11).
public struct IntakeBook: Codable, Equatable, Sendable {
    public static let format = "priority-intake-v1"
    public internal(set) var records: [IntakeRecord]
    public internal(set) var givenBack: [IntakeAnswer], refused: [IntakeAnswer]
    /// Ids let go lately, so an older list that arrives late never brings one back. Kept 90 days.
    public internal(set) var letGo: [IntakeAnswer]
    /// The count of the last list read (H3), and when that list was written.
    public internal(set) var lastCount: Int?, lastWritten: Date?
    public var later: [String: IntakeWord]

    public init(records: [IntakeRecord] = [], givenBack: [IntakeAnswer] = [], refused: [IntakeAnswer] = [], letGo: [IntakeAnswer] = [],
                lastCount: Int? = nil, lastWritten: Date? = nil, later: [String: IntakeWord] = [:]) {
        self.records = records; self.givenBack = givenBack; self.refused = refused; self.letGo = letGo
        self.lastCount = lastCount; self.lastWritten = lastWritten; self.later = later
    }

    // MARK: looking

    public func record(_ id: String) -> IntakeRecord? { records.first { $0.id == id } }
    /// Tasks moved here that left the hand-off list and are still open: put these, and no other handed task, in your own feed (H10).
    public var forYourFeed: [IntakeRecord] { records.filter { $0.onlyCopy && $0.leftListAt != nil && $0.finishedAt == nil } }

    // MARK: what your app and its user do. Each is a change in memory; save it with `IntakeStore.change`.

    /// The item a task became in your app, and any extra fields. Returns false when the task is not held.
    @discardableResult public mutating func made(_ id: String, ownID: String?, ownLink: URL? = nil, extras: [String: String] = [:]) -> Bool {
        change(id) { $0.ownID = ownID ?? $0.ownID; $0.ownLink = ownLink ?? $0.ownLink; $0.extras.merge(extras) { _, new in new } }
    }
    /// The user decided: this app takes the task. The next receipt names it. Accept it only once your own copy is saved.
    @discardableResult public mutating func accept(_ id: String, at: Date) -> Bool {
        change(id) { if $0.undecided { $0.undecided = false; $0.savedAt = max($0.savedAt, at) } }
    }
    /// Tasks that wait for the user's decision, to show in your app.
    public var undecided: [IntakeRecord] { records.filter(\.undecided) }
    /// Sets your app's own extra field, or takes it away with nil.
    @discardableResult public mutating func setExtra(_ name: String, _ value: String?, for id: String) -> Bool { change(id) { $0.extras[name] = value } }
    /// Finished here: this turn of it (SDK 1.18). A time from before the turn that is listed now means the turn before it, so telling the book of an old
    /// finish again changes nothing.
    @discardableResult public mutating func finish(_ id: String, at: Date) -> Bool { change(id) { $0.close(.done, at: at, turn: nil) } }
    @discardableResult public mutating func reopen(_ id: String) -> Bool { change(id) { $0.open(at: nil) } }
    /// The user changed parts of the task in your app. Those parts are theirs from now on: no later press writes over them (H8).
    @discardableResult public mutating func edit(_ id: String, _ body: (inout PriorityKit.HandOffItem) -> Void) -> Bool {
        change(id) { r in
            var new = r.item; body(&new)
            // Only what the user changed: raw values and reasons for a missing part are not theirs.
            func plain(_ i: PriorityKit.HandOffItem) -> IntakeParts.Words? { var i = i; i.extra = [:]; i.notGiven = [:]; i.unread = []; return try? IntakeParts.flat(i) }
            guard let old = plain(r.item), let now = plain(new), var words = try? IntakeParts.flat(r.item) else { r.item = new; return }
            for p in IntakeParts.names(old).union(IntakeParts.names(now)) {
                var g = IntakeParts.group(p, in: now)
                guard !exactly(g, IntakeParts.group(p, in: old)) else { continue }
                // Set here is set on the task itself, not by its project.
                if r.item.own != nil, ["due", "start", "planned", "flagged"].contains(p) { g["own." + p] = g[p] }
                IntakeParts.put(p, g, in: &words); r.editedHere.insert(p); r.unreadable = r.unreadable.filter { IntakeParts.part(of: $0) != p }
            }
            // One that can't be written down (a date that is no date) is kept as it is, so the save fails and says so.
            r.item = (try? IntakeParts.item(IntakeParts.nested(words))) ?? new; r.unreadable.formUnion(r.item.unread)
        }
    }
    /// H5: gives a task back, with a reason. Refuses, and says why, when your copy may be the only one. One not decided yet can go back even
    /// after Move was pressed: no receipt of this device ever named it.
    public mutating func giveBack(_ id: String, why: String, at: Date) throws {
        guard let i = records.firstIndex(where: { $0.id == id }) else { throw IntakeRefusal.notHeld }
        let r = records[i]
        if !Plant.backAfterMove.isOn {
            if r.onlyCopy { throw IntakeRefusal.onlyCopy }
            if !r.undecided, r.item.movedAt != nil || r.unreadable.contains(IntakeParts.press) { throw IntakeRefusal.moveWasPressed }
        }
        if r.leftListAt != nil { throw IntakeRefusal.leftTheList }
        if blank(why) { throw IntakeRefusal.needsAReason }
        givenBack.removeAll { $0.id == id }; refused.removeAll { $0.id == id }
        givenBack.append(IntakeAnswer(id: id, at: at, why: why, record: r)); records.remove(at: i)
    }
    /// Takes back a give back: the task is held again just as it was, with your own id and extras.
    public mutating func undoGiveBack(_ id: String, at: Date) throws {
        guard record(id) == nil else { throw IntakeRefusal.alreadyHeld }
        guard let i = givenBack.lastIndex(where: { $0.id == id }), var r = givenBack[i].record else { throw IntakeRefusal.notGivenBack }
        r.savedAt = max(r.savedAt, at); givenBack.remove(at: i); records.append(r)
    }
    /// Lets go of a task that left the list: one that was finished or withdrawn in the task manager (`IntakeNews.left`), or one moved here that is
    /// finished in your app. Refuses for an open task that has the only copy.
    public mutating func remove(_ id: String, at: Date) throws {
        guard let i = records.firstIndex(where: { $0.id == id }) else { throw IntakeRefusal.notHeld }
        if records[i].onlyCopy, records[i].finishedAt == nil { throw IntakeRefusal.onlyCopy }
        if records[i].leftListAt == nil { throw IntakeRefusal.stillOnTheList }
        note(letGo: id, at: at, why: "left the list"); records.remove(at: i)
    }

    @discardableResult mutating func change(_ id: String, _ body: (inout IntakeRecord) -> Void) -> Bool {
        guard let i = records.firstIndex(where: { $0.id == id }) else { return false }
        body(&records[i]); return true
    }
    mutating func note(letGo id: String, at: Date, why: String) {
        letGo.removeAll { $0.id == id }; letGo.append(IntakeAnswer(id: id, at: at, why: why))
    }

    // MARK: comparing and saving

    /// The same down to the last letter and the last part of a second. Plain == lets two spellings of one accented letter pass as equal.
    public func matches(_ other: IntakeBook) -> Bool { self == other && exactly(self, other) }
    /// Holds one id twice: a damaged book, which can't be trusted.
    var isDamaged: Bool { Set(records.map(\.id)).count != records.count }

    enum Word: String, CaseIterable { case format, records, givenBack, refused, letGo, lastCount, lastWritten }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyWord.self)
        func bad(_ s: String) -> Error { DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: s)) }
        guard try c.decode(String.self, forKey: AnyWord(Word.format)) == Self.format else { throw bad("another format") }
        self.init(records: try c.decode([IntakeRecord].self, forKey: AnyWord(Word.records)), givenBack: try c.decodeIfPresent([IntakeAnswer].self, forKey: AnyWord(Word.givenBack)) ?? [],
                  refused: try c.decodeIfPresent([IntakeAnswer].self, forKey: AnyWord(Word.refused)) ?? [], letGo: try c.decodeIfPresent([IntakeAnswer].self, forKey: AnyWord(Word.letGo)) ?? [],
                  lastCount: try c.decodeIfPresent(Int.self, forKey: AnyWord(Word.lastCount)), lastWritten: try c.date(Word.lastWritten), later: try c.later(than: Word.allCases.map(\.rawValue)))
        if isDamaged { throw bad("one id twice") }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyWord.self)
        try c.encode(Self.format, forKey: AnyWord(Word.format)); try c.encode(records, forKey: AnyWord(Word.records)); try c.encode(givenBack, forKey: AnyWord(Word.givenBack))
        try c.encode(refused, forKey: AnyWord(Word.refused)); try c.encode(letGo, forKey: AnyWord(Word.letGo)); try c.encodeIfPresent(lastCount, forKey: AnyWord(Word.lastCount))
        try c.encodeIfPresent(lastWritten?.exact, forKey: AnyWord(Word.lastWritten)); try c.encode(later: later)
    }
}

/// Why a task can't be given back, taken back or let go.
public enum IntakeRefusal: Error, Equatable, Sendable, CaseIterable {
    case notHeld, alreadyHeld, notGivenBack, moveWasPressed, onlyCopy, leftTheList, stillOnTheList, needsAReason
    /// In plain words, to show the user.
    public var why: String {
        switch self {
        case .notHeld: "This task is not in this app."
        case .alreadyHeld: "This task is already in this app."
        case .notGivenBack: "This task was not given back."
        case .moveWasPressed: "This task was moved here whole, so it can't be given back."
        case .onlyCopy: "This app has the only copy of this task."
        case .leftTheList: "This task was finished or withdrawn in the task manager."
        case .stillOnTheList: "The task manager still lists this task."
        case .needsAReason: "Say why the task is given back."
        }
    }
}

func blank(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
/// Equal as bytes. Something that can't be written at all (a date that is no date) is equal to nothing.
func exactly<T: Encodable>(_ a: T, _ b: T) -> Bool {
    let e = JSONEncoder(); e.outputFormatting = .sortedKeys
    guard let x = try? e.encode(a), let y = try? e.encode(b) else { return false }
    return x == y
}
