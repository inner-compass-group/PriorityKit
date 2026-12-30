import Foundation
#if canImport(ForemostTwoWay)
import ForemostTwoWay
import PriorityKit
#endif

/// Every part of a saved task as plain rows, for any screen to draw.
public struct IntakeDetails: Equatable, Sendable {
    public struct Row: Equatable, Sendable, Identifiable {
        /// The part's word in the list ("due"; or "takenAt", "finishedAt", "ownID", "ownLink", "onlyCopy", "leftListAt", "stays", "extras.<name>", "later.<name>"), so an app can
        /// put its own word in place of `label`.
        public var field: String, label: String, text: String
        /// The part came with the task and could not be read; `text` says so.
        public var isUnreadable: Bool
        public var id: String { field }
    }
    public var rows: [Row] = []
    public static let couldNotRead = "Could not be read. It is still in the task manager."

    /// Leaves out what the task does not have, except a part that is named as unreadable. Dates are written for `locale`, in its own calendar, and `timeZone`.
    public init(_ r: IntakeRecord, locale: Locale, timeZone: TimeZone) {
        var calendar = locale.calendar; calendar.timeZone = timeZone
        let style = Date.FormatStyle(date: .complete, time: .shortened, locale: locale, calendar: calendar, timeZone: timeZone)
        func day(_ d: Date?) -> String? { d.map { $0.formatted(style) } }
        func yes(_ b: Bool?) -> String? { b.map { $0 ? "Yes" : "No" } }
        let i = r.item
        func add(_ field: String, _ label: String, _ text: String?) {
            let bad = r.unreadable.contains(field)
            if let text { rows.append(Row(field: field, label: label, text: bad ? text + "\n" + Self.newerCouldNotRead : text, isUnreadable: bad)) }
            else if bad { rows.append(Row(field: field, label: label, text: Self.couldNotRead, isUnreadable: true)) }
        }
        // Every part, as the package itself says it (H26), in the order of OmniFocus's own inspector. One that holds nothing has no row.
        let words = (try? IntakeParts.flat(i)) ?? [:], bad = Set(r.unreadable.map(IntakeParts.part))
        func has(_ w: String) -> Bool { switch words[w] { case nil, .null?, .text("")?, .list([])?: false; default: true } }
        let shownWith = ["project": ["folders"], "files": ["attachment"], "tags": ["tagRefs"], "availability": ["doneAt", "droppedAt"]]
        for d in i.details(day: { $0.formatted(style) }) {
            let isBad = bad.contains(IntakeParts.part(of: d.word)) && !["availability", "extra"].contains(d.word), holds = ([d.word] + (shownWith[d.word] ?? [])).contains(where: has)
            if d.word == "extra" { rows += i.extra.filter { !i.unread.contains($0.key) && $0.key != "minutes" }.sorted { $0.key < $1.key }.map { Row(field: "later." + $0.key, label: $0.key, text: Self.text($0.value), isUnreadable: false) }; continue }
            guard holds || isBad || i.notGiven[d.word] != nil else { continue }
            // A good value held here while a newer one could not be read, or nothing at all.
            let good = holds && !i.unread.contains(d.word)
            rows.append(Row(field: d.word, label: d.label, text: !isBad ? d.text : good ? d.text + "\n" + Self.newerCouldNotRead : i.notGiven[d.word] != nil ? d.text : Self.couldNotRead, isUnreadable: isBad))
        }
        func add(more f: String, _ label: String, _ text: String?) { if let text, !text.isEmpty { rows.append(Row(field: f, label: label, text: text, isUnreadable: false)) } }
        add(more: "priority", "Priority", i.priority.map { "\($0) of 5" }); add(more: "priorityFrom", "Priority comes from", i.priorityFrom)
        add(more: "why", "Why it came here", i.why); add(more: "tagged", "Tagged for this app", i.tagged ? "Yes" : nil)
        add(more: "omnifocus", "Link in OmniFocus", i.omnifocus); add(more: "movedAt", "Moved here", day(i.movedAt))
        add("takenAt", "Taken", day(r.takenAt)); add("savedAt", "Last saved", r.savedAt == r.takenAt ? nil : day(r.savedAt)); add("finishedAt", r.droppedHere ? "Dropped" : "Finished", day(r.finishedAt))
        add(more: "stays", "Left as it was", r.stays?.why)
        add("leftListAt", "Left the task manager's list", day(r.leftListAt)); add("onlyCopy", "Only copy", r.onlyCopy ? "Yes" : nil)
        add("ownID", "Id in this app", r.ownID); add("ownLink", "Address in this app", r.ownLink?.absoluteString)
        for (k, v) in r.extras.sorted(by: { $0.key < $1.key }) { add("extras." + k, k, v) }
        for (k, v) in r.later.sorted(by: { $0.key < $1.key }) { add("later." + k, k, v.words) }
        // Named as unreadable by a later version, or a part with no row above.
        let shown = Set(rows.filter { $0.isUnreadable }.map { IntakeParts.part(of: $0.field) })
        for f in r.unreadable.filter({ !shown.contains(IntakeParts.part(of: $0)) }).sorted() { rows.append(Row(field: f, label: f, text: Self.couldNotRead, isUnreadable: true)) }
    }
    /// A word from a later version, as plain text.
    private static func text(_ v: PriorityKit.JSONValue) -> String { (try? JSONDecoder().decode(IntakeWord.self, from: JSONEncoder().encode(v)))?.words ?? "" }
    static let newerCouldNotRead = "A newer one could not be read. It is still in the task manager."
}

extension IntakeWord {
    /// As plain text, for the details list.
    var words: String {
        switch self {
        case .null: "None"
        case .flag(let v): v ? "Yes" : "No"
        case .whole(let v): "\(v)"
        case .big(let v): "\(v)"
        case .exact(let v): v.description
        case .number(let v): "\(v)"
        case .text(let v): v
        case .list(let v): v.map(\.words).joined(separator: ", ")
        case .group(let v): v.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.words)" }.joined(separator: ", ")
        }
    }
}
