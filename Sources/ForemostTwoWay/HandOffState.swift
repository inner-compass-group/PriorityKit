import Foundation
#if canImport(PriorityKit)
import PriorityKit
#endif

/// SDK 1.16 (H27): why a hand-off list can't be read, as `doneState` says for done files, and the names of what did not come through.
public extension PriorityKit {
    struct HandOffState: Equatable, Sendable {
        /// What is wrong with the file that holds the answer back.
        public enum Why: Equatable, Sendable {
            case downloading, noAccess, cutShort, newerFormat
            /// It says it holds `says` tasks and holds `holds`.
            case doesNotAddUp(says: Int, holds: Int)
            /// Two different tasks have one id.
            case sameId
        }
        /// The same words as `doneState` (`ok`, `missing`, `downloading`, `invalid`, `timedOut`).
        public var state: ReadState
        public var why: Why?
        /// The device whose list it is, when it lies in a device's folder.
        public var device: String?
        /// One sentence to show the user. While it is not `ok`, nothing is dropped or taken; what your app holds stays (H10).
        public var plain: String {
            guard let why else { return state.plain }
            let list = device.map { "The list from \($0)" } ?? "The list"
            switch why {
            case .downloading: return "\(list) is still downloading. Nothing changes until it is here."
            case .noAccess: return "\(list) can't be opened. Nothing changes until it can."
            case .cutShort: return "\(list) is cut short or damaged. Nothing changes until it is written again."
            case .newerFormat: return "\(list) is written in a newer form than this app can read. Update this app."
            case .doesNotAddUp(let says, let holds): return "\(list) says \(says) task\(says == 1 ? "" : "s") and holds \(holds). Nothing changes until it is written again."
            case .sameId: return "\(list) gives two tasks one id. Nothing changes until it is written again."
            }
        }
    }
    /// The state of "For <App>.json" under `macs`, exactly as `readHandOff` sees it: `ok` when that returns a list, else why it returned nil.
    /// Planted fault: OFP_PLANT_HANDOFFSILENT.
    static func handOffState(app: String, macs: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal, seconds: Double = 10) -> HandOffState {
        limited(seconds) { () -> HandOffState in
            let r = scanHandOff(app: app, macs: macs, isLocal: isLocal)
            if let list = r.list { return .init(state: .ok(count: list.items.count)) }
            guard let held = r.held, ProcessInfo.processInfo.environment["OFP_PLANT_HANDOFFSILENT"] == nil else { return .init(state: r.found ? .invalid : .missing) }
            let top = macs.standardizedFileURL.pathComponents, deep = held.file.standardizedFileURL.pathComponents
            return .init(state: held.why == .downloading ? .downloading : .invalid, why: held.why, device: deep.count >= top.count + 3 ? deep[top.count] : nil)
        } ?? .init(state: .timedOut)
    }

    /// H1 (break test 4): a list that says how many tasks it holds and holds another number, or gives two different tasks one id, may have lost one, and the lost one
    /// would read as withdrawn. The very same task twice loses nothing. Planted fault: OFP_PLANT_ANYCOUNT.
    internal static func short(_ items: [HandOffItem], count: Int?) -> HandOffState.Why? {
        guard ProcessInfo.processInfo.environment["OFP_PLANT_ANYCOUNT"] == nil else { return nil }
        if let count, count != items.count { return .doesNotAddUp(says: count, holds: items.count) }
        var seen: [String: HandOffItem] = [:]
        for i in items { if let one = seen[i.id], one != i { return .sameId }; seen[i.id] = i }
        return nil
    }
    internal static func newerFormat(_ data: Data?) -> Bool {
        struct Kind: Decodable { var format: String }
        guard let f = data.flatMap({ try? JSONDecoder().decode(Kind.self, from: $0) })?.format else { return false }
        return f != handOffFormat && f.hasPrefix("omnifocus-handoff-")
    }
    /// A date, or a day alone, which means 5 PM that day here (PROTOCOL-SEMANTICS, Time; break test 2). The checker still names a day alone: write full dates.
    /// Planted fault: OFP_PLANT_NODAYALONE.
    internal static func dayOrTime<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) throws -> Date? {
        do { return try c.decodeIfPresent(Date.self, forKey: key) } catch {
            guard ProcessInfo.processInfo.environment["OFP_PLANT_NODAYALONE"] == nil, let s = try? c.decode(String.self, forKey: key), let day = PriorityKit.day(s) else { throw error }
            var g = Calendar(identifier: .gregorian); g.timeZone = .current
            guard let five = g.date(bySettingHour: 17, minute: 0, second: 0, of: day) else { throw error }
            return five
        }
    }
}

public extension PriorityKit.HandOffItem {
    /// The names a person knows for the words in `unread`, once each, in the order of the task's details: "Due", "Note". Empty when the task is whole.
    /// Planted fault: OFP_PLANT_RAWNAMES.
    var unreadNames: [String] {
        if ProcessInfo.processInfo.environment["OFP_PLANT_RAWNAMES"] != nil { return unread }
        let rows = Dictionary(details(day: { _ in "" }).map { ($0.word, $0.label) }, uniquingKeysWith: { a, _ in a }), order = details(day: { _ in "" }).map(\.label)
        let same = ["folders": "project", "projectId": "project", "tagRefs": "tags", "attachment": "files", "repeatFrom": "repeats", "repeatAnchor": "repeats", "repeatCatchUp": "repeats", "repeatSource": "repeats"]
        let other = ["priority": "Priority", "priorityFrom": "Priority", "why": "Why it is here", "tagged": "Its app tag", "omnifocus": "Link to the task", "movedAt": "When it was moved", "place": "Place in its list", "own": "Its own dates and flag"]
        let names = Set(unread.map { w -> String in
            let word = w.hasPrefix("own.") ? String(w.dropFirst(4)) : w
            return rows[same[word] ?? word] ?? other[word] ?? word
        })
        return order.filter(names.contains) + names.subtracting(order).sorted()
    }
    /// One line to show on a task that is not whole, or nil: "Did not come through: Due, Note. The whole task is still in OmniFocus."
    var unreadLine: String? {
        let n = unreadNames; return n.isEmpty ? nil : "Did not come through: \(n.joined(separator: ", ")). The whole task is still in OmniFocus."
    }
}
