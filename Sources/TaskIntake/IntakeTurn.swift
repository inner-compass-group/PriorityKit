import Foundation
#if canImport(ForemostTwoWay)
import ForemostTwoWay
import PriorityKit
#endif

/// SDK 1.18: one turn of a task, by its dates. A repeating task keeps its id at the sender from turn to turn, and only its dates move, so what was
/// finished or dropped here is known by the id and these dates, never by the id alone.
public struct IntakeTurn: Codable, Equatable, Hashable, Sendable {
    public var due: Date?, start: Date?, planned: Date?
    /// The date the repeat moves ("due", "start" or "planned"), when the sender said so.
    public var by: String?
    public init(due: Date? = nil, start: Date? = nil, planned: Date? = nil, by: String? = nil) { self.due = due; self.start = start; self.planned = planned; self.by = by }

    /// The turn a task is at. A date that is not set on the task itself comes from around it, so it says nothing about the turn.
    public init(_ i: PriorityKit.HandOffItem) {
        func its(_ word: String, _ counts: Date?, _ own: Date?) -> Date? { i.own != nil && i.notGiven["own." + word] == nil ? own : counts }
        self.init(due: its("due", i.due, i.own?.due), start: its("start", i.start, i.own?.start), planned: its("planned", i.planned, i.own?.planned), by: i.repeatAnchor?.rawValue)
    }
    public var hasDates: Bool { due != nil || start != nil || planned != nil }

    /// Which way the date that counts moved since `old`: the date the repeat moves, or else the first of due, start and planned that both have.
    /// nil: they have no date in common.
    func moved(since old: IntakeTurn) -> ComparisonResult? {
        for word in [by ?? old.by].compactMap({ $0 }) + ["due", "start", "planned"] {
            if let a = self[word], let b = old[word] { return b.compare(a) }
        }
        return nil
    }
    func isLater(than old: IntakeTurn) -> Bool { moved(since: old) == .orderedAscending }
    subscript(_ word: String) -> Date? { switch word { case "due": due; case "start": start; case "planned": planned; default: nil } }
    static let dates = ["due", "start", "planned"]

    // Exact numbers, as in the rest of the book.
    enum Word: String, CaseIterable { case due, start, planned, by }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyWord.self)
        self.init(due: try c.date(Word.due), start: try c.date(Word.start), planned: try c.date(Word.planned), by: try c.decodeIfPresent(String.self, forKey: AnyWord(Word.by)))
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyWord.self)
        try c.encodeIfPresent(due?.exact, forKey: AnyWord(Word.due)); try c.encodeIfPresent(start?.exact, forKey: AnyWord(Word.start)); try c.encodeIfPresent(planned?.exact, forKey: AnyWord(Word.planned)); try c.encodeIfPresent(by, forKey: AnyWord(Word.by))
    }
}

/// SDK 1.18: why a task stayed as it was though a list still offers it.
public enum IntakeStays: String, Equatable, Sendable, CaseIterable {
    case sameTurn, earlierDate, noDates, doesNotRepeat, olderList, otherDates, unreadable, finishedThere, movedHere, olderPress, clockAhead
    /// In plain words, to show the user.
    public var why: String {
        switch self {
        case .sameTurn: "The task manager still lists the turn that was finished here."
        case .earlierDate: "Its date in the task manager moved earlier, so this is not its next turn."
        case .noDates: "The list gives no date for it, so its next turn can't be told."
        case .doesNotRepeat: "It does not repeat, so it stays finished whatever its date is."
        case .olderList: "The list with the later date was written before it was finished here."
        case .otherDates: "The list and this app hold no date of the same kind, so its next turn can't be told."
        case .unreadable: "Its date or its repeat in the list could not be read."
        case .finishedThere: "The list says it is finished or dropped there."
        case .movedHere: "It was moved here whole, and the list does not offer it again."
        case .olderPress: "The list holds an older press of Move than the one saved here."
        case .clockAhead: "The list comes from a clock that is more than an hour ahead."
        }
    }
}

/// What is remembered of a task's turns: what was finished, dropped or opened again here, and the turns the lists named. It is saved under one word,
/// "turns", which a version before 1.18 keeps and writes back as it came. A later version puts a new word beside `marks` and `listed`, where this one
/// keeps it, never inside one of their entries.
struct IntakeTurns: Equatable, Sendable {
    struct Mark: Equatable, Hashable, Sendable {
        enum Kind: String, Sendable { case done, dropped, open }
        var kind: Kind, at: Date, turn: IntakeTurn
        /// The press of Move that was held then: only a later one opens the task again.
        var press: Date?
        /// Opened again with no time given: it takes back the mark it was made on, and a later finish here ends it, whatever its time.
        var untimed = false
    }
    /// One turn, and when the first and the last list that named it with a repeat were written.
    struct Listed: Equatable, Sendable { var turn: IntakeTurn, first: Date, last: Date }
    var marks: [Mark] = [], listed: [Listed] = [], stays: IntakeStays?
    /// Words of a later version, kept.
    var later: [String: IntakeWord] = [:]
    /// The most of each that is kept: the newest. Enough for a list or a mark that arrives many turns late.
    static let most = 12

    var isEmpty: Bool { marks.isEmpty && listed.isEmpty && stays == nil && later.isEmpty }

    // MARK: adding. Both come out the same whatever the order, and however often.

    private static func order(_ t: IntakeTurn) -> [Double] { [t.due, t.start, t.planned].map { $0?.exact ?? -.infinity } }
    static func before(_ a: IntakeTurn, _ b: IntakeTurn) -> Bool { order(a) == order(b) ? (a.by ?? "") < (b.by ?? "") : order(a).lexicographicallyPrecedes(order(b)) }
    private static func before(_ a: Mark, _ b: Mark) -> Bool {
        if a.at != b.at { return a.at < b.at }
        if (a.kind == .open) != (b.kind == .open) { return b.kind == .open }
        if a.turn != b.turn { return before(a.turn, b.turn) }
        return (a.kind.rawValue, a.press?.exact ?? -.infinity, a.untimed ? 1 : 0) < (b.kind.rawValue, b.press?.exact ?? -.infinity, b.untimed ? 1 : 0)
    }
    mutating func add(_ m: [Mark]) { marks = Plant.devicesDisagree.isOn ? m : Array(Set(marks).union(m).sorted(by: Self.before).suffix(Self.most)) }
    mutating func add(_ l: [Listed]) {
        for n in l {
            if let i = listed.firstIndex(where: { $0.turn == n.turn }) { listed[i].first = min(listed[i].first, n.first); listed[i].last = max(listed[i].last, n.last) } else { listed.append(n) }
        }
        listed.sort { $0.last == $1.last ? Self.before($0.turn, $1.turn) : $0.last < $1.last }; listed = Array(listed.suffix(Self.most))
    }

    // MARK: what holds now

    /// The turn a mark speaks of. One made when no date was known speaks of the first turn that any list named.
    func turn(of m: Mark) -> IntakeTurn { m.turn.hasDates ? m.turn : listed.min { $0.first == $1.first ? Self.before($0.turn, $1.turn) : $0.first < $1.first }?.turn ?? m.turn }
    /// The finish or drop that counts: of those after the last time it was opened here, the one for the latest turn, and the first one for that turn.
    func closing(press: Date?) -> Mark? {
        let opened = marks.last { $0.kind == .open }?.at
        var out: Mark?
        for m in marks where m.kind != .open {
            if let opened, m.at <= opened { continue }
            // Moved here again since: the user wants it here, open.
            if let press, press > m.at, m.press.map({ press > $0 }) ?? true { continue }
            if let o = out { if turn(of: m).isLater(than: turn(of: o)) { out = m } } else { out = m }
        }
        return out
    }
    /// The turns listed after `m`, later than its own: with any, that mark is over, and the task is open at the last of them.
    func after(_ m: Mark) -> [Listed] {
        if Plant.doneByID.isOn { return [] }
        let turn = turn(of: m)
        return listed.filter { ($0.last > m.at || Plant.oldListOpens.isOn) && $0.turn.isLater(than: turn) }
    }
    /// The turn that is open here now, as far as the lists say: the last one after the mark that counts, or of all when nothing is finished.
    func open(press: Date?) -> IntakeTurn? {
        (closing(press: press).map(after) ?? listed).map(\.turn).reduce(nil as IntakeTurn?) { a, b in a.map { b.isLater(than: $0) ? b : $0 } ?? b }
    }
    /// The turn the lists named at that time, for a finish that says only when.
    func named(at: Date) -> IntakeTurn? {
        // The one named last by then; of two that were listed both before and after it, the earlier turn, so that the later one is never lost.
        listed.filter { $0.first <= at }.max { min($0.last, at) == min($1.last, at) ? Self.before($1.turn, $0.turn) : min($0.last, at) < min($1.last, at) }?.turn
    }
}

extension IntakeTurns.Listed: Codable {
    enum Word: String { case first, last }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyWord.self)
        guard let f = try c.date(Word.first), let l = try c.date(Word.last) else { throw DecodingError.valueNotFound(Date.self, .init(codingPath: c.codingPath, debugDescription: "when")) }
        self.init(turn: try IntakeTurn(from: decoder), first: f, last: l)
    }
    func encode(to encoder: Encoder) throws {
        try turn.encode(to: encoder); var c = encoder.container(keyedBy: AnyWord.self)
        try c.encode(first.exact, forKey: AnyWord(Word.first)); try c.encode(last.exact, forKey: AnyWord(Word.last))
    }
}
extension IntakeTurns.Mark: Codable {
    enum Word: String { case kind, at, press, untimed }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyWord.self)
        guard let k = Kind(rawValue: try c.decode(String.self, forKey: AnyWord(Word.kind))), let at = try c.date(Word.at) else { throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "mark")) }
        self.init(kind: k, at: at, turn: try IntakeTurn(from: decoder), press: try c.date(Word.press), untimed: try c.decodeIfPresent(Bool.self, forKey: AnyWord(Word.untimed)) ?? false)
    }
    func encode(to encoder: Encoder) throws {
        try turn.encode(to: encoder); var c = encoder.container(keyedBy: AnyWord.self)
        try c.encode(kind.rawValue, forKey: AnyWord(Word.kind)); try c.encode(at.exact, forKey: AnyWord(Word.at)); try c.encodeIfPresent(press?.exact, forKey: AnyWord(Word.press))
        if untimed { try c.encode(true, forKey: AnyWord(Word.untimed)) }
    }
}
extension IntakeTurns: Codable {
    enum Word: String, CaseIterable { case marks, listed, stays }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyWord.self)
        marks = try c.decodeIfPresent([Mark].self, forKey: AnyWord(Word.marks)) ?? []; listed = try c.decodeIfPresent([Listed].self, forKey: AnyWord(Word.listed)) ?? []
        later = try c.later(than: Word.allCases.map(\.rawValue))
        // A reason only a later version knows is worked out anew with the next list.
        stays = (try c.decodeIfPresent(String.self, forKey: AnyWord(Word.stays))).flatMap(IntakeStays.init)
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyWord.self)
        if !marks.isEmpty { try c.encode(marks, forKey: AnyWord(Word.marks)) }; if !listed.isEmpty { try c.encode(listed, forKey: AnyWord(Word.listed)) }
        try c.encodeIfPresent(stays?.rawValue, forKey: AnyWord(Word.stays)); try c.encode(later: later)
    }
}

extension IntakeRecord {
    // MARK: for your app

    /// The turn that the task manager lists now. Pass it to `IntakeBook.finish(_:at:turn:)` when the user finishes the task.
    public var turn: IntakeTurn { let r = tidied; return r.turns.named(at: .distantFuture) ?? r.ownTurn }
    /// The turn that was finished or dropped here, or nil while the task is open.
    public var finishedTurn: IntakeTurn? { let r = tidied; return r.finishedAt == nil ? nil : r.turns.closing(press: r.item.movedAt).map(r.turns.turn(of:)) }
    /// It was dropped here, not finished. The receipt has one word for both, `done`.
    public var droppedHere: Bool { let r = tidied; return r.finishedAt != nil && r.turns.closing(press: r.item.movedAt)?.kind == .dropped }
    /// Why the last list that named this task left it as it was: finished, or at a later date than the list has. nil: there was nothing to leave.
    public var stays: IntakeStays? { turns.stays }

    // MARK: inside

    private var tidied: IntakeRecord { var r = self; r.tidy(); return r }
    /// The turn of the copy held here, without the dates the user set.
    var ownTurn: IntakeTurn {
        var t = IntakeTurn(item); let edited = Set(editedHere.map(IntakeParts.part))
        if edited.contains("due") { t.due = nil }; if edited.contains("start") { t.start = nil }; if edited.contains("planned") { t.planned = nil }
        return t
    }
    /// The mark that finishes the task now, or nil when it is open.
    private var closed: IntakeTurns.Mark? { turns.closing(press: item.movedAt).flatMap { turns.after($0).isEmpty ? $0 : nil } }

    /// `finishedAt` is the truth. A version before 1.18 changes only that, and so does an app that makes a record itself: bring the marks in step.
    mutating func tidy() {
        let now = closed
        guard now?.at != finishedAt else { return }
        guard let at = finishedAt else { return turns.add([.init(kind: .open, at: now?.at ?? takenAt, turn: ownTurn, untimed: true)]) }
        var m = IntakeTurns.Mark(kind: .done, at: at, turn: turns.named(at: at) ?? ownTurn, press: item.movedAt)
        turns.add([m]); if closed?.at == at { return }
        m.turn = turns.open(press: nil) ?? m.turn; turns.marks = [m]
        if closed?.at != at { turns.listed.removeAll { $0.last > at && $0.turn.isLater(than: m.turn) } }
    }

    /// Finished or dropped here, or on another device of this user. `turn` nil: the turn that was listed at that time.
    mutating func close(_ kind: IntakeTurns.Mark.Kind, at: Date, turn: IntakeTurn?) {
        tidy()
        if finishedAt != nil, turn == nil, turns.listed.isEmpty { return }
        if turn == nil { turns.marks.removeAll { $0.untimed && $0.at >= at } }
        // Told before, of the same moment: nothing new.
        if turn == nil, turns.marks.contains(where: { $0.kind == kind && $0.at == at }) { return settle() }
        turns.add([.init(kind: kind, at: at, turn: turn ?? turns.named(at: at) ?? ownTurn, press: item.movedAt)]); turns.stays = nil
        settle()
    }
    /// Opened again. `at` nil: it takes back what holds now.
    mutating func open(at: Date?) {
        tidy()
        if let at { turns.add([.init(kind: .open, at: at, turn: ownTurn)]) }
        else if finishedAt != nil, let last = turns.marks.last(where: { $0.kind != .open }) { turns.add([.init(kind: .open, at: last.at, turn: ownTurn, untimed: true)]) }
        settle()
    }
    /// Works out from the marks and the lists whether the task is open, and at which turn.
    mutating func settle() {
        let was = finishedAt; finishedAt = closed?.at
        // The reason was for a finish that no longer holds.
        if was != nil, finishedAt == nil { turns.stays = nil }
        if let m = closed {
            // Finished, it shows the turn that was finished, whatever later one an older list named. After a newer press it shows what came with that one:
            // the receipt answers it, so not a part of it may differ (H13).
            if !onlyCopy, !turns.listed.isEmpty, m.press == item.movedAt { take(datesOf: turns.turn(of: m)) }
            return
        }
        guard let t = turns.open(press: item.movedAt) else { return }
        let isOver = turns.closing(press: item.movedAt) != nil
        // The only copy is the app's own to change, until the task manager lists the next turn of what was finished here.
        guard isOver || (!onlyCopy && (was != nil || t.isLater(than: ownTurn))) else { return }
        if isOver { dropEdits(of: t) }
        take(datesOf: t)
    }
    /// The user's own dates stay.
    private mutating func take(datesOf t: IntakeTurn) {
        let edited = Set(editedHere.map(IntakeParts.part))
        func set(_ word: String, _ path: WritableKeyPath<PriorityKit.HandOffItem, Date?>, _ own: WritableKeyPath<PriorityKit.HandOffItem.Own, Date?>) {
            guard let d = t[word], !edited.contains(word) else { return }
            if item[keyPath: path] != d { item[keyPath: path] = d; came.insert(word) }
            if item.own != nil, item.own?[keyPath: own] != d { item.own?[keyPath: own] = d }
        }
        set("due", \.due, \.due); set("start", \.start, \.start); set("planned", \.planned, \.planned)
    }
    /// A date the user set was for the turn that is over.
    mutating func dropEdits(of t: IntakeTurn) { editedHere = editedHere.filter { t[IntakeParts.part(of: $0)] == nil } }

    /// Hears which turn a list names. Returns true when that is a later turn than the one held, so its parts are to be taken in.
    /// `isNewer`: the list brings a newer press of Move. `isMoved`: a list names the task as moved here.
    mutating func hear(_ new: PriorityKit.HandOffItem, unreadable bad: Set<String>, written: Date, isNewer: Bool, isMoved: Bool, now: Date) -> Bool {
        tidy()
        let was = finishedAt == nil ? turns.open(press: item.movedAt) ?? ownTurn : nil, turn = IntakeTurn(new)
        let badParts = Set(bad.union(new.unread).map(IntakeParts.part)), repeats = new.repeats.map { !blank($0) } ?? false
        let no: IntakeStays? = if new.doneAt != nil || new.droppedAt != nil { .finishedThere }
            else if isMoved { .movedHere }
            else if written > now.addingTimeInterval(PriorityKit.clockSlack) { .clockAhead }
            else if !isNewer, let held = item.movedAt, new.movedAt != held, new.movedAt != nil || written <= held { .olderPress }
            else if !badParts.isDisjoint(with: IntakeTurn.dates + ["repeats"]) { .unreadable }
            else if !repeats, !Plant.anyDateOpens.isOn { item.repeats != nil && !turn.hasDates ? .noDates : .doesNotRepeat }
            else if !turn.hasDates { .noDates } else { nil }
        // From here on, another press: what the lists said before it is another plan.
        if isNewer { turns.listed = [] }
        if no == nil {
            // Held since before 1.18: the turn it was at then.
            if !isNewer, turns.listed.isEmpty, item.repeats != nil, ownTurn.hasDates, ownTurn != turn { turns.add([IntakeTurns.Listed(turn: ownTurn, first: min(takenAt, written), last: min(takenAt, written))]) }
            turns.add([IntakeTurns.Listed(turn: turn, first: written, last: written)])
        }
        turns.stays = no
        if let m = closed {
            if no == nil {
                turns.stays = switch turn.moved(since: turns.turn(of: m)) { case nil: .otherDates; case .orderedSame?: .sameTurn; case .orderedDescending?: .earlierDate; case .orderedAscending?: .olderList }
            }
            return false
        }
        guard no == nil else { turns.stays = nil; return false }
        guard let open = turns.open(press: item.movedAt) else { return false }
        if open.isLater(than: turn), !onlyCopy { turns.stays = .earlierDate }
        guard open == turn else { return false }
        if turns.closing(press: item.movedAt) != nil, was == nil { dropEdits(of: turn); return true }
        return !onlyCopy && was.map { turn.isLater(than: $0) } ?? false
    }
}

extension IntakeBook {
    /// As `finish(_:at:)`, for the turn you name: `record.turn` when the user finishes the task, or the turn another of the user's devices finished.
    /// Without a turn the one that was listed at that time is meant.
    @discardableResult public mutating func finish(_ id: String, at: Date, turn: IntakeTurn) -> Bool { change(id) { $0.close(.done, at: at, turn: turn) } }
    /// This turn was dropped here: not done, and not wanted. The next turn comes round as after a finish.
    @discardableResult public mutating func drop(_ id: String, at: Date, turn: IntakeTurn? = nil) -> Bool { change(id) { $0.close(.dropped, at: at, turn: turn) } }
    /// Opened again at that time. With several devices give the time: then the last of finishing and opening holds, in whatever order they arrive.
    @discardableResult public mutating func reopen(_ id: String, at: Date) -> Bool { change(id) { $0.open(at: at) } }
    /// Takes in what another device's book knows of the turns of the tasks that both hold: finished, dropped, opened again and listed. Whatever the
    /// order and however often, both end the same. Returns the ids of the tasks that changed here.
    @discardableResult public mutating func agree(with other: IntakeBook) -> Set<String> {
        let theirs = Dictionary(other.records.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }); var out = Set<String>()
        for i in records.indices {
            guard var t = theirs[records[i].id] else { continue }
            t.tidy(); records[i].tidy(); let was = records[i]
            records[i].turns.add(t.turns.marks)
            if t.item.movedAt == was.item.movedAt { records[i].turns.add(t.turns.listed) }
            records[i].settle()
            if records[i].finishedAt != was.finishedAt || records[i].item != was.item || records[i].droppedHere != was.droppedHere { out.insert(was.id) }
        }
        return out
    }
}
