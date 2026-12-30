import Foundation
#if canImport(ForemostTwoWay)
import ForemostTwoWay
import PriorityKit
#endif

/// A handed task as the words it has in the list, so that every part is saved, merged and compared, one from a later version of PriorityKit
/// too: nothing here is a list of fields that could fall behind. A part goes by its main word; the words that mean nothing without it go with
/// it (`tagRefs` with `tags`, how a repeat runs with `repeats`), and so do its own word in `own` and why it is missing in `notGiven`.
enum IntakeParts {
    typealias Words = [String: IntakeWord]
    static let press = "movedAt", id = "id", repeatHow = "repeatHow"
    static let goesWith = ["priorityFrom": "priority", "repeatFrom": "repeats", "repeatAnchor": "repeats", "repeatCatchUp": "repeats", "repeatSource": "repeats", repeatHow: "repeats",
                           "tagRefs": "tags", "projectId": "project", "tentative": "inbox", "files": "attachment"]
    static let own = "own", notGiven = "notGiven", inside = ["own.", "notGiven."]

    /// The part a word belongs to: "own.due" and "notGiven.own.due" are "due".
    static func part(of word: String) -> String {
        guard word.utf8.contains(46) else { return goesWith[word] ?? word }  // a full stop
        var w = word
        while let p = inside.first(where: { w.hasPrefix($0) }) { w.removeFirst(p.count) }
        return goesWith[w] ?? w
    }

    // MARK: to words and back

    private static let mark = "@date:"
    private struct NoDate: Error {}
    /// Dates go as exact numbers with a mark, so none loses its part of a second, and a raw value that could not be read (H23) is never taken for one later.
    static func words(_ i: PriorityKit.HandOffItem) throws -> Words {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { d, to in
            guard d.exact.isFinite else { throw NoDate() }
            var c = to.singleValueContainer(); try c.encode(mark + "\(d.exact)")
        }
        return try JSONDecoder().decode(Words.self, from: e.encode(i))
    }
    static func item(_ w: Words) throws -> PriorityKit.HandOffItem {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { from in
            guard let s = try? from.singleValueContainer().decode(String.self), s.hasPrefix(mark), let n = Double(s.dropFirst(mark.count)), n.isFinite else { throw NoDate() }
            return Date(timeIntervalSinceReferenceDate: n)
        }
        return try d.decode(PriorityKit.HandOffItem.self, from: JSONEncoder().encode(w))
    }
    /// With the words inside `own` and `notGiven` standing by themselves, so each can go with its part.
    static func flat(_ w: Words) -> Words {
        var out = w
        if case .group(let g)? = w[own] { out[own] = .group([:]); for (k, v) in g { out["own." + k] = v } }
        if case .group(let g)? = w[notGiven] { out[notGiven] = nil; for (k, v) in g { out["notGiven." + k] = v } }
        return out
    }
    static func nested(_ w: Words) -> Words {
        var out = w.filter { k, _ in !inside.contains { k.hasPrefix($0) } }
        func gather(_ prefix: String) -> Words { Dictionary(uniqueKeysWithValues: w.filter { $0.key.hasPrefix(prefix) }.map { (String($0.key.dropFirst(prefix.count)), $0.value) }) }
        // No `own` at all means the sender did not say, so a word left over from an earlier one says nothing.
        if out[own] == .group([:]) { out[own] = .group(gather("own.")) }
        let why = gather("notGiven."); if !why.isEmpty { out[notGiven] = .group(why) }
        return out
    }
    static func flat(_ i: PriorityKit.HandOffItem) throws -> Words { flat(try words(i)) }

    // MARK: parts

    static func group(_ part: String, in w: Words) -> Words { w.filter { Self.part(of: $0.key) == part } }
    /// Every part at once, for a merge.
    static func groups(_ w: Words) -> [String: Words] { w.reduce(into: [:]) { $0[part(of: $1.key), default: [:]][$1.key] = $1.value } }
    static func put(_ part: String, _ g: Words, in w: inout Words) { w = w.filter { Self.part(of: $0.key) != part }; w.merge(g) { _, new in new } }
    static func names(_ w: Words) -> Set<String> { Set(w.keys.map(part)).subtracting([press, id]) }
    /// The parts that are there and were read, apart from the press.
    static func held(_ w: Words, unread: some Sequence<String>) -> Set<String> {
        var out = Set<String>()
        for (k, v) in w where !inside.contains(where: { k.hasPrefix($0) }) {
            let p = part(of: k); if p != k, p == "priority" || p == "repeats" { continue }
            switch v {
            case .null, .text(""), .list([]): continue
            case .flag(false) where k == "tagged": continue
            default: out.insert(p)
            }
        }
        return out.subtracting([press, id]).subtracting(unread.map(part))
    }
}

extension PriorityKit.HandOffItem {
    var saysHowItRepeats: Bool { repeatFrom != nil || repeatAnchor != nil || repeatCatchUp != nil }
    /// The parts it has, by name, and "repeatHow" when it says how its repeat runs.
    var parts: Set<String> {
        guard let w = try? IntakeParts.flat(self) else { return [] }
        return IntakeParts.held(w, unread: unread).union(saysHowItRepeats ? [IntakeParts.repeatHow] : [])
    }
}
