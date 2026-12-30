import Foundation
// A flat copy has no modules to import.
#if canImport(ForemostTwoWay)
import ForemostTwoWay
import PriorityKit
#endif

/// One task your app took and saved.
public struct IntakeRecord: Codable, Equatable, Sendable, Identifiable {
    /// The whole task as it was handed over, with the press of Move it answers (`item.movedAt`, H13).
    public var item: PriorityKit.HandOffItem
    /// When it was first taken, and when its newest parts were saved (the receipt's `at`, H8).
    public var takenAt: Date, savedAt: Date
    /// When it was finished in your app. nil: open. It is for one turn (SDK 1.18): the next turn of a repeating task is open again.
    public var finishedAt: Date?
    /// The item it became in your app: your own id, and your own address for it (H12).
    public var ownID: String?
    public var ownLink: URL? { didSet { if ownLink?.baseURL != nil { ownLink = ownLink?.absoluteURL } } }
    /// Its id was in the list's `moved`: this app has the only copy. Never goes back to false (H10).
    public var onlyCopy: Bool
    /// When it left the list's `items`. With `onlyCopy` it now belongs in your own feed (H10); without, it was finished or withdrawn there.
    public var leftListAt: Date?
    /// The device where the press in `item.movedAt` was made, when a list said so (H15). Only that device can take the press back. nil: not known.
    public internal(set) var pressedOn: String?
    /// It arrived, and the user has not decided yet whether this app takes it. The receipt never names it, so the task manager keeps it.
    /// Only with `asksFirst`; `IntakeBook.accept` ends it.
    public internal(set) var undecided = false
    /// Your app's own extra fields.
    public var extras: [String: String]
    /// Parts the user changed in your app: a later press never writes over them (H8). `IntakeBook.edit` fills this in.
    /// By the part's word in the list; the words that go with it (`tagRefs` with `tags`, how a repeat runs with `repeats`) are theirs too.
    public var editedHere: Set<String>
    /// Parts the list had but could not be read. While any is named, the receipt does not answer the press of Move, so nothing is cleared.
    public var unreadable: Set<String>
    /// Parts that came with the task, whatever happened to them since. `keeps` is worked out from this.
    public var came: Set<String>
    /// Which turns were finished here, and which the lists named (SDK 1.18).
    var turns = IntakeTurns()
    /// Words saved by a later version of this package, kept as they are. (Words of the task itself are in `item.extra`.)
    public var later: [String: IntakeWord]

    public var id: String { item.id }

    public init(item: PriorityKit.HandOffItem, takenAt: Date, savedAt: Date? = nil, finishedAt: Date? = nil, ownID: String? = nil, ownLink: URL? = nil, onlyCopy: Bool = false,
                leftListAt: Date? = nil, extras: [String: String] = [:], editedHere: Set<String> = [], unreadable: Set<String> = [], came: Set<String>? = nil,
                later: [String: IntakeWord] = [:]) {
        // As it will read when it is loaded again.
        self.init(asRead: (try? IntakeParts.item(IntakeParts.words(item))) ?? item, takenAt: takenAt, savedAt: savedAt, finishedAt: finishedAt, ownID: ownID, ownLink: ownLink, onlyCopy: onlyCopy, leftListAt: leftListAt,
                  extras: extras, editedHere: editedHere, unreadable: unreadable, came: came, later: later)
    }
    private init(asRead item: PriorityKit.HandOffItem, takenAt: Date, savedAt: Date?, finishedAt: Date?, ownID: String?, ownLink: URL?, onlyCopy: Bool, leftListAt: Date?, extras: [String: String],
                 editedHere: Set<String>, unreadable: Set<String>, came: Set<String>?, later: [String: IntakeWord]) {
        self.item = item; self.takenAt = takenAt; self.savedAt = savedAt ?? takenAt; self.finishedAt = finishedAt; self.ownID = ownID; self.ownLink = ownLink?.absoluteURL
        self.onlyCopy = onlyCopy; self.leftListAt = leftListAt; self.extras = extras; self.editedHere = editedHere; self.unreadable = unreadable.union(item.unread)
        self.came = came ?? item.parts.union(self.unreadable.map(IntakeParts.part)); self.later = later
    }

    // MARK: saving. Dates are written as exact numbers whatever the encoder's own date setting is, so none loses its fraction of a second.

    enum Word: String, CaseIterable { case item, takenAt, savedAt, finishedAt, ownID, ownLink, onlyCopy, leftListAt, extras, editedHere, unreadable, came, undecided, pressedOn, turns }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyWord.self)
        let item = try IntakeParts.item(c.decode([String: IntakeWord].self, forKey: AnyWord(Word.item)))
        guard let taken = try c.date(Word.takenAt) else { throw DecodingError.valueNotFound(Date.self, .init(codingPath: c.codingPath, debugDescription: "takenAt")) }
        let address = try c.decodeIfPresent(String.self, forKey: AnyWord(Word.ownLink)), link = address.flatMap { URL(string: $0) }
        if address != nil, link == nil { throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "ownLink")) }
        func words(_ w: Word) throws -> Set<String> { Set(try c.decodeIfPresent([String].self, forKey: AnyWord(w)) ?? []) }
        // A part of the wrong kind that was not saved as unreadable is an error, never a missing part: a book that can't be read must not look like a smaller one.
        let known = Set(try words(.unreadable).map(IntakeParts.part))
        if let k = item.unread.first(where: { !known.contains(IntakeParts.part(of: $0)) }) { throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: k)) }
        self.init(asRead: item, takenAt: taken, savedAt: try c.date(Word.savedAt), finishedAt: try c.date(Word.finishedAt), ownID: try c.decodeIfPresent(String.self, forKey: AnyWord(Word.ownID)),
                  ownLink: link, onlyCopy: try c.decodeIfPresent(Bool.self, forKey: AnyWord(Word.onlyCopy)) ?? false, leftListAt: try c.date(Word.leftListAt),
                  extras: try c.decodeIfPresent([String: String].self, forKey: AnyWord(Word.extras)) ?? [:], editedHere: try words(.editedHere), unreadable: try words(.unreadable),
                  came: c.contains(AnyWord(Word.came)) ? try words(.came) : nil, later: try c.later(than: Word.allCases.map(\.rawValue)))
        undecided = try c.decodeIfPresent(Bool.self, forKey: AnyWord(Word.undecided)) ?? false; pressedOn = try c.decodeIfPresent(String.self, forKey: AnyWord(Word.pressedOn))
        // Written in a way only a later version knows: kept as it is, and `finishedAt` still says whether the task is open.
        do { turns = try c.decodeIfPresent(IntakeTurns.self, forKey: AnyWord(Word.turns)) ?? IntakeTurns() } catch { later[Word.turns.rawValue] = try c.decode(IntakeWord.self, forKey: AnyWord(Word.turns)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyWord.self)
        // Through the task's own coding, so no part can be forgotten here.
        var words = try IntakeParts.words(item); if Plant.newPartsLost.isOn { for w in ["steps", "reminders", "added"] { words[w] = nil } }
        try c.encode(words, forKey: AnyWord(Word.item))
        func set<T: Encodable>(_ v: T?, _ w: Word) throws { try c.encodeIfPresent(v, forKey: AnyWord(w)) }
        try set(takenAt.exact, .takenAt); try set(savedAt.exact, .savedAt); try set(finishedAt?.exact, .finishedAt); try set(ownID, .ownID); try set(ownLink?.absoluteString, .ownLink)
        try set(onlyCopy, .onlyCopy); try set(leftListAt?.exact, .leftListAt); try set(extras.isEmpty ? nil : extras, .extras); try set(came.sorted(), .came); try set(undecided ? true : nil, .undecided); try set(pressedOn, .pressedOn)
        try set(editedHere.isEmpty ? nil : editedHere.sorted(), .editedHere); try set(unreadable.isEmpty ? nil : unreadable.sorted(), .unreadable)
        if later[Word.turns.rawValue] == nil { try set(turns.isEmpty ? nil : turns, .turns) }
        try c.encode(later: later)
    }
}

/// A value this version does not know the meaning of, kept exactly as it was read.
public enum IntakeWord: Codable, Equatable, Sendable {
    case null, flag(Bool), whole(Int64), big(UInt64), exact(Decimal), number(Double), text(String), list([IntakeWord]), group([String: IntakeWord])
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        // The likely kinds first: each wrong guess is an error thrown, and that takes time.
        if let v = try? c.decode(String.self) { self = .text(v); return }
        if c.decodeNil() { self = .null; return }
        let full = try? c.decode(Decimal.self)
        if full == nil {
            if let v = try? c.decode(Bool.self) { self = .flag(v); return }
            if let v = try? c.decode([IntakeWord].self) { self = .list(v); return }
            if let v = try? c.decode([String: IntakeWord].self) { self = .group(v); return }
        }
        // Some systems read 12.5 as the whole number 12 when it has enough digits, so a whole number must be the full value.
        if let v = try? c.decode(Int64.self), full ?? Decimal(v) == Decimal(v) { self = .whole(v) }
        else if let v = try? c.decode(UInt64.self), full ?? Decimal(v) == Decimal(v) { self = .big(v) }
        else if let v = try? c.decode(Double.self) {
            // A Decimal only for a number with more digits than a Double holds. (It can't hold the very large or very small ones.)
            if let d = full, Double(d.description) == v, Decimal(string: "\(v)") != d { self = .exact(d) } else { self = .number(v) }
        } else { self = .group(try c.decode([String: IntakeWord].self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .flag(let v): try c.encode(v)
        case .whole(let v): try c.encode(v)
        case .big(let v): try c.encode(v)
        case .exact(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .text(let v): try c.encode(v)
        case .list(let v): try c.encode(v)
        case .group(let v): try c.encode(v)
        }
    }
}

// MARK: helpers

/// Any key in a saved file, known or not.
struct AnyWord: CodingKey, ExpressibleByStringLiteral {
    var stringValue: String
    var intValue: Int? { nil }
    init(stringValue: String) { self.stringValue = stringValue }
    init(stringLiteral: String) { stringValue = stringLiteral }
    init?(intValue: Int) { nil }
    init<R: RawRepresentable>(_ r: R) where R.RawValue == String { stringValue = r.rawValue }
}
extension KeyedDecodingContainer where Key == AnyWord {
    func date<R: RawRepresentable>(_ r: R) throws -> Date? where R.RawValue == String {
        try decodeIfPresent(Double.self, forKey: AnyWord(r)).map { Date(timeIntervalSinceReferenceDate: $0) }
    }
    /// Every key not in `known`, with its value.
    func later(than known: [String]) throws -> [String: IntakeWord] {
        let known = Set(known); var out: [String: IntakeWord] = [:]
        for k in allKeys where !known.contains(k.stringValue) { out[k.stringValue] = try decode(IntakeWord.self, forKey: k) }
        return out
    }
}
extension KeyedEncodingContainer where Key == AnyWord {
    mutating func encode(later: [String: IntakeWord]) throws {
        if Plant.unknownLost.isOn { return }
        for (k, v) in later { try encode(v, forKey: AnyWord(stringValue: k)) }
    }
}
extension Date { var exact: Double { timeIntervalSinceReferenceDate } }
