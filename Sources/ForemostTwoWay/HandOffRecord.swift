import Foundation
#if canImport(PriorityKit)
import PriorityKit
#endif

/// A JSON value of any kind, kept as it came (H23).
public extension PriorityKit {
    enum JSONValue: Codable, Equatable, Sendable {
        case null, bool(Bool), int(Int), number(Double), exact(Decimal), text(String), list([JSONValue]), object([String: JSONValue])
        public init(from decoder: Decoder) throws {
            // A value nested deeper than anything a person makes is not kept, so reading it never runs out of room. The word that holds it is unread or left out.
            let env = ProcessInfo.processInfo.environment
            guard decoder.codingPath.count < 100 || env["OFP_PLANT_DEEPREAD"] != nil else { throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "too deep")) }
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .null }
            else if let v = try? c.decode(Bool.self) { self = .bool(v) }
            else if let v = try? c.decode(Int.self) {
                // Past 2^53 the decoder can round a number with a fraction to a whole one.
                if v.magnitude > 1 << 53, env["OFP_PLANT_LONGNUMBERCUT"] == nil, let d = try? c.decode(Decimal.self), d != Decimal(v) { self = .exact(d) } else { self = .int(v) }
            }
            else if let v = try? c.decode(Double.self) {
                // `exact` only when a plain number would lose digits (H23). Planted fault: OFP_PLANT_LONGNUMBERCUT.
                if env["OFP_PLANT_LONGNUMBERCUT"] == nil, let d = try? c.decode(Decimal.self), let plain = Decimal(string: "\(v)"), plain != d { self = .exact(d) } else { self = .number(v) }
            }
            else if let v = try? c.decode(String.self) { self = .text(v) }
            else if let v = try? c.decode([JSONValue].self) { self = .list(v) }
            else { self = .object(try c.decode([String: JSONValue].self)) }
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .null: try c.encodeNil()
            case .bool(let v): try c.encode(v)
            case .int(let v): try c.encode(v)
            case .number(let v): try c.encode(v)
            case .exact(let v): try c.encode(v)
            case .text(let v): try c.encode(v)
            case .list(let v): try c.encode(v)
            case .object(let v): try c.encode(v)
            }
        }
    }
    internal struct AnyWord: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ s: String) { stringValue = s }
        init?(stringValue s: String) { stringValue = s }
        init?(intValue: Int) { nil }
    }

    /// H23: the words of an object that are not in `known`, as they came; and written back.
    internal static func others(than known: [String], in decoder: Decoder) throws -> [String: JSONValue] {
        guard ProcessInfo.processInfo.environment["OFP_PLANT_NOEXTRA"] == nil else { return [:] }
        let c = try decoder.container(keyedBy: AnyWord.self)
        var out: [String: JSONValue] = [:]
        for k in c.allKeys where !known.contains(k.stringValue) { out[k.stringValue] = try c.decode(JSONValue.self, forKey: k) }
        return out
    }
    internal static func write(_ extra: [String: JSONValue], to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyWord.self)
        for (k, v) in extra { try c.encode(v, forKey: AnyWord(k)) }
    }

    /// H24 (SDK 1.16): one task from OmniFocus as your app saves it: the item as it was read, and your app's own fields beside it, under your
    /// app's name. Your fields are never sent and never touched by a refresh. The item is the import: what the user changes in your app
    /// goes in your own fields.
    struct HandOffRecord: Codable, Equatable, Sendable {
        public var item: HandOffItem
        public var own: [String: [String: JSONValue]]
        /// False once a list was read that no longer names this task. The record stays: finished, withdrawn or moved here is told by the
        /// list's `moved`, `removed` and `drops`, never by absence alone.
        public var listed: Bool
        public init(_ item: HandOffItem, own: [String: [String: JSONValue]] = [:], listed: Bool = true) { self.item = item; self.own = own; self.listed = listed }

        /// The saved records after reading `list`, all at once: save the answer whole or not at all. A task known by its id gets the new words and
        /// keeps your fields; a new one is added at the end; none is ever removed here. No list (it could not be read) changes nothing. A task
        /// saved whole from a press of Move is never replaced by a list that carries an older press or none (H13).
        /// A word OmniFocus could not give this time (`notGiven`, not "unsupported") keeps its last value, still named in `notGiven`.
        /// Planted faults: OFP_PLANT_PARTIALUNLISTS, OFP_PLANT_FAILEDCLEARS, OFP_PLANT_REFRESHDROPS, OFP_PLANT_REFRESHFORGETS, OFP_PLANT_REFRESHOLDPRESS, OFP_PLANT_NOLISTCLEARS.
        public static func refresh(_ saved: [HandOffRecord], with list: HandOffList?) -> [HandOffRecord] {
            let env = ProcessInfo.processInfo.environment
            guard let list else { return env["OFP_PLANT_NOLISTCLEARS"] != nil ? [] : saved }
            let new = Dictionary(list.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var known = Set<String>(), out: [HandOffRecord] = []
            for var r in saved {
                known.insert(r.item.id)
                guard let n = new[r.item.id] else {
                    if !list.partial || env["OFP_PLANT_PARTIALUNLISTS"] != nil { r.listed = false }
                    if env["OFP_PLANT_REFRESHDROPS"] == nil { out.append(r) }
                    continue
                }
                r.listed = true
                let older = r.item.movedAt.map { (n.movedAt ?? .distantPast) < $0 } ?? false
                if !older || env["OFP_PLANT_REFRESHOLDPRESS"] != nil { r.item = env["OFP_PLANT_FAILEDCLEARS"] == nil ? n.keepingWhatFailed(from: r.item) : n }
                if env["OFP_PLANT_REFRESHFORGETS"] != nil { r.own = [:] }
                out.append(r)
            }
            for i in list.items where known.insert(i.id).inserted { out.append(HandOffRecord(i)) }
            return out
        }
    }
}
public extension PriorityKit.HandOffList {
    /// For your own tests: a list made up in memory. `readHandOff` makes the real ones.
    init(written: Date, items: [PriorityKit.HandOffItem], removed: [String] = []) { self.init(written: written, count: items.count, items: items, removed: removed) }
}
