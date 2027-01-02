import Foundation

/// Checks a file any app wrote against SPEC.md, rule by rule, so an app in any language can prove it follows
/// the API. Each problem starts with its
/// rule number. Empty means the file follows the spec.
public extension PriorityKit {
    /// The SDK's own version. Raise the middle number for a new call, the last for a fix; the first only with a -v2 format.
    static let version = "1.19.0"

    /// A feed ("<App> priorities.json"). Rules F1 to F7, F11, F12 and G2.
    static func conformance(feed data: Data) -> [String] {
        guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return ["F1: not a JSON object"] }
        let top = bare(raw)
        var out: [String] = []
        if top["format"] as? String != feedFormat { out.append("F1: format must be \(feedFormat)") }
        if ((top["app"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty { out.append("F1: no app name") }
        if date(top["written"]) == nil { out.append("F1/G2: written is missing or not an ISO 8601 date") }
        for k in ["readDoneAt"] where top[k] != nil && date(top[k]) == nil { out.append("G2: \(k) is not an ISO 8601 date") }
        if let seen = top["doneSeen"] {
            if let s = seen as? [String: Any], date(s["written"]) != nil, whole(s["count"]).map({ $0 >= 0 }) == true {} else { out.append("F11: doneSeen needs written and count") }
        }
        out += markProblems(top["sdk"]) + pingProblems(top["pingEcho"], rule: "F14", field: "pingEcho")
        guard let items = (top["items"] as? [[String: Any]])?.map(bare) else { return out + ["F2: items must be a list"] }
        out += finishedProblems(top["finishedHere"], open: Set(items.compactMap { $0["id"] as? String }), written: date(top["written"]))
        out += sealProblems(top, ids: items.map { ($0["id"] as? String) ?? "" })
        out += removedProblems(top["removed"], open: Set(items.compactMap { $0["id"] as? String }), written: date(top["written"]), newer: fromNewer(top))
        out += actionProblems(top, items: items)
        if let open = top["open"] { if let n = whole(open), n >= items.count {} else { out.append("F7: open must be a whole number no smaller than the \(items.count) items listed") } }
        var ids = Set<String>()
        for (n, i) in items.enumerated() {
            let id = (i["id"] as? String) ?? "", name = id.isEmpty ? "item \(n + 1)" : id
            if id.trimmingCharacters(in: .whitespaces).isEmpty { out.append("F2: \(name) has no id") }
            else if !ids.insert(id).inserted { out.append("F2: \(name) appears twice") }
            if ((i["title"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty { out.append("F2: \(name) has no title") }
            if let p = whole(i["priority"]), (1...5).contains(p) {} else { out.append("F3: \(name) needs priority 1 to 5") }
            let flagged = i["flagged"]
            if i["restricted"] != nil && !isBool(i["restricted"]) { out.append("F5: \(name) restricted must be true or false") }
            // Missing means false (feeds written before the SDK); when present it must be a real true or false.
            if let f = flagged, !(f is Bool) || (f as? NSNumber).map({ CFGetTypeID($0) != CFBooleanGetTypeID() }) == true { out.append("F4: \(name) flagged must be true or false") }
            if i["due"] != nil && date(i["due"]) == nil { out.append("G2: \(name) due is not an ISO 8601 date") }
            if i["flagDate"] != nil {
                if date(i["flagDate"]) == nil { out.append("G2: \(name) flagDate is not an ISO 8601 date") }
                if (flagged as? Bool) != true { out.append("F4: \(name) has a flagDate but is not flagged") }
            }
            if let d = date(i["due"]), let f = date(i["flagDate"]), f > d { out.append("F4: \(name) flagDate is after its due date") }
            if let g = i["group"], PriorityKit.group(g as? String ?? "") == nil { out.append("F5: \(name) group must be A, B or C (AA, BB, CC or 1, 2, 3 also)") }
            if i["minutes"] != nil, (whole(i["minutes"]) ?? 0) <= 0 { out.append("F5: \(name) minutes must be a positive whole number") }
            if i["rank"] != nil, (whole(i["rank"]) ?? 0) <= 0 { out.append("F5: \(name) rank must be 1 or more") }
            if let l = i["link"] { if let s = l as? String, URL(string: s)?.scheme != nil {} else { out.append("F6: \(name) link is not a link") } }
        }
        return out
    }

    /// F12: "finishedHere", when present, lists {id, at} for to-dos finished inside the app: each id once, never also open, each with an
    /// ISO 8601 time no later than the file and no more than 30 days (a day's grace) before it.
    static func finishedProblems(_ value: Any?, open: Set<String>, written: Date?) -> [String] {
        guard let value, !(value is NSNull) else { return [] }
        guard let list = value as? [Any] else { return ["F12: finishedHere must be a list"] }
        var out: [String] = [], seen = Set<String>()
        for (n, raw) in list.enumerated() {
            guard let e = (raw as? [String: Any]).map(bare) else { out.append("F12: finishedHere entry \(n + 1) is not an object"); continue }
            let id = (e["id"] as? String) ?? "", name = id.isEmpty ? "finishedHere entry \(n + 1)" : id
            if id.trimmingCharacters(in: .whitespaces).isEmpty { out.append("F12: \(name) has no id"); continue }
            if !seen.insert(id).inserted { out.append("F12: \(name) is finished twice") }
            if open.contains(id) { out.append("F12: \(name) is both open and finished") }
            guard let at = date(e["at"]) else { out.append("F12: \(name) at is missing or not an ISO 8601 date"); continue }
            if let w = written {
                if at > w.addingTimeInterval(300) { out.append("F12: \(name) finished after the file was written") }
                if w.timeIntervalSince(at) > finishedKeep + 86_400 { out.append("F12: \(name) is older than 30 days; drop it") }
            }
        }
        return out
    }

    /// A done file ("Done for <App>.json"). Rules D1 and D2 (a broken entry is reported here, though readers skip it).
    static func conformance(done data: Data) -> [String] {
        guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return ["D1: not a JSON object"] }
        let top = bare(raw)
        var out: [String] = []
        if top["format"] as? String != doneFormat { out.append("D1: format must be \(doneFormat)") }
        if ((top["app"] as? String) ?? "").isEmpty { out.append("D1: no app name") }
        if date(top["written"]) == nil { out.append("D1/G2: written is missing or not an ISO 8601 date") }
        guard let items = (top["items"] as? [[String: Any]])?.map(bare) else { return out + ["D2: items must be a list"] }
        out += pingProblems(top["ping"], rule: "D8", field: "ping")
        if let l = top["latestSdk"] {
            if let m = l as? [String: Any], let v = m["version"] as? String, v.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil,
               m["tag"] is String, m["notes"] == nil || m["notes"] is String {} else { out.append("D9: latestSdk needs version x.y.z, tag and notes") }
        }
        if let c = top["count"], whole(c) != items.count { out.append("D6: count says \(whole(c).map(String.init) ?? "?") but \(items.count) entries are listed") }
        for (n, i) in items.enumerated() where ((i["id"] as? String) ?? "").isEmpty || date(i["at"]) == nil {
            out.append("D2: entry \(n + 1) needs an id and an ISO 8601 at")
        }
        for (n, i) in items.enumerated() where i["undone"] != nil && !isBool(i["undone"]) { out.append("D2: entry \(n + 1) undone must be true or false") }
        return out
    }

    /// F13: "sdk" is {"name": ..., "version": "x.y.z"}, written by the SDK (missing is allowed: apps on a script or an older SDK).
    static func markProblems(_ v: Any?) -> [String] {
        guard let v else { return [] }
        guard let m = v as? [String: Any], m["name"] as? String == "PriorityKit",
              m["route"] == nil || ["swift", "script"].contains(m["route"] as? String ?? "") || (m["route"] is String && fromNewer(["sdk": m])),
              m["by"] == nil || m["by"] is String,
              let ver = m["version"] as? String, ver.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression) != nil
        else { return ["F13: sdk must be {\"name\": \"PriorityKit\", \"version\": \"x.y.z\"} with optional \"route\": \"script\" or \"swift\" and \"by\""] }
        return []
    }
    /// F15 and F16 (SDK 1.7): seq, count, checksum, protocolVersion and capabilities, each optional, each right when given.
    static func sealProblems(_ top: [String: Any], ids: [String]) -> [String] {
        var out: [String] = []
        if let v = top["seq"], whole(v).map({ $0 >= 1 }) != true { out.append("F15: seq must be a whole number from 1") }
        if let v = top["count"], whole(v) != ids.count { out.append("F15: count says \(whole(v).map(String.init) ?? "?") but \(ids.count) items are listed") }
        if let v = top["checksum"], (v as? String) != checksum(ids: ids) { out.append("F15: checksum does not match the item ids (a file cut short or edited by hand)") }
        if let v = top["protocolVersion"], whole(v) != protocolVersion { out.append("F16: protocolVersion must be \(protocolVersion)") }
        if let v = top["capabilities"] {
            if let list = v as? [String], list.contains("feed"), Set(list).isSubset(of: capabilityNames) || fromNewer(top) {} else {
                out.append("F16: capabilities must be a list holding \"feed\" and only \(capabilityNames.sorted().joined(separator: ", "))")
            }
        }
        return out
    }
    /// G3: whether a file says it was written by a newer SDK than this one, which may use words this one has not learned (1.15.0: an
    /// older checker refused a newer, good feed for one new word). Planted fault: OFP_PLANT_CLOSEDLISTS.
    internal static func fromNewer(_ top: [String: Any]) -> Bool {
        guard ProcessInfo.processInfo.environment["OFP_PLANT_CLOSEDLISTS"] == nil, let v = (top["sdk"] as? [String: Any])?["version"] as? String else { return false }
        return older(version, than: v)
    }
    /// F17: removed entries have an id (each once) and an at within 30 days, a known why, and are not also open.
    static func removedProblems(_ v: Any?, open: Set<String>) -> [String] { removedProblems(v, open: open, written: nil, newer: false) }
    internal static func removedProblems(_ v: Any?, open: Set<String>, written: Date?, newer: Bool) -> [String] {
        guard let v else { return [] }
        guard let list = (v as? [[String: Any]])?.map(bare) else { return ["F17: removed must be a list"] }
        var out: [String] = [], seen = Set<String>()
        let loose = ProcessInfo.processInfo.environment["OFP_PLANT_REMOVEDLOOSE"] != nil
        for (n, r) in list.enumerated() {
            let id = (r["id"] as? String) ?? ""
            if !loose, !id.isEmpty, !seen.insert(id).inserted { out.append("F17: \(id) is removed twice") }
            if !loose, let w = written, let at = date(r["at"]), w.timeIntervalSince(at) > finishedKeep + 86_400 { out.append("F17: removed \(id) is older than 30 days; drop it") }
            if id.isEmpty || date(r["at"]) == nil { out.append("F17: removed entry \(n + 1) needs an id and an ISO 8601 at") }
            if let w = r["why"], !["deleted", "moved", "notMine"].contains(w as? String ?? ""), !(newer && w is String) { out.append("F17: removed \(id) why must be deleted, moved or notMine") }
            if open.contains(id) { out.append("F17: \(id) is both open and removed") }
        }
        return out
    }
    /// D8 and F14: a ping is {"id": ..., "at": ISO 8601}.
    static func pingProblems(_ v: Any?, rule: String, field: String) -> [String] {
        guard let v else { return [] }
        guard let p = v as? [String: Any], !((p["id"] as? String) ?? "").isEmpty, date(p["at"]) != nil else { return ["\(rule): \(field) needs an id and an ISO 8601 at"] }
        return []
    }

    /// A calendar request file ("calendar-requests.json"). Rules C1 and C2.
    static func conformance(calendar data: Data) -> [String] {
        guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return ["C1: not a JSON object"] }
        let top = bare(raw)
        var out: [String] = []
        if top["format"] as? String != calendarFormat { out.append("C1: format must be \(calendarFormat)") }
        if ((top["app"] as? String) ?? "").isEmpty { out.append("C1: no app name") }
        guard let items = (top["items"] as? [[String: Any]])?.map(bare) else { return out + ["C1: items must be a list"] }
        var ids = Set<String>()
        for (n, i) in items.enumerated() {
            let id = (i["id"] as? String) ?? "", name = id.isEmpty ? "item \(n + 1)" : id
            if id.isEmpty { out.append("C1: \(name) has no id") } else if !ids.insert(id).inserted { out.append("C1: \(name) appears twice") }
            if ((i["title"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty { out.append("C1: \(name) has no title") }
            if let s = date(i["start"]), let e = date(i["end"]) { if e <= s { out.append("C1: \(name) ends before it starts") } }
            else { out.append("C1/G2: \(name) needs ISO 8601 start and end") }
            if let l = i["link"], !["https", "http", "zoommtg"].contains(URL(string: l as? String ?? "")?.scheme?.lowercased() ?? "") { out.append("C2: \(name) link must be https, http or zoommtg") }
        }
        // C6 (SDK 1.11): seq, count and removed, each optional, each right when given.
        if let v = top["seq"], (whole(v) ?? 0) < 1 { out.append("C6: seq must be a whole number of 1 or more") }
        if let v = top["count"], whole(v) != items.count { out.append("C6: count is \(whole(v).map(String.init) ?? "not a number") but the file holds \(items.count) items") }
        if let r = top["removed"] {
            if let list = r as? [String] {
                for id in list where ids.contains(id) { out.append("C6: \(id) is both listed and removed") }
            } else { out.append("C6: removed must be a list of ids") }
        }
        return out
    }

    static let rankedFormat = "foremost-ranked-v1"
    /// R1 R2: format, app, written; each id once; rank 1 or more when present; inTodayTop true or false.
    static func conformance(ranked data: Data) -> [String] {
        guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return ["R1: not a JSON object"] }
        let top = bare(raw); var out: [String] = []
        if top["format"] as? String != rankedFormat { out.append("R1: format must be \(rankedFormat)") }
        if ((top["app"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty { out.append("R1: no app name") }
        if date(top["written"]) == nil { out.append("R1/G2: written is missing or not an ISO 8601 date") }
        guard let items = (top["items"] as? [[String: Any]])?.map(bare) else { return out + ["R2: items must be a list"] }
        var ids = Set<String>()
        for (n, i) in items.enumerated() {
            let id = (i["id"] as? String) ?? ""
            if id.isEmpty { out.append("R2: item \(n + 1) has no id") } else if !ids.insert(id).inserted { out.append("R2: \(id) appears twice") }
            if i["rank"] != nil, (whole(i["rank"]) ?? 0) < 1 { out.append("R2: \(id) rank must be 1 or more") }
            if !isBool(i["inTodayTop"]) { out.append("R2: \(id) inTodayTop must be true or false") }
        }
        return out
    }
    /// "For <App>.json", the tasks handed to an app. Rules H1, H7, H8 and H10.
    internal static func conformance(handOff data: Data) -> [String] {
        guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return ["H1: not a JSON object"] }
        let top = bare(raw); var out: [String] = []
        if ((top["app"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty { out.append("H1: no app name") }
        if date(top["written"]) == nil { out.append("H1/G2: written is missing or not an ISO 8601 date") }
        guard let items = ((top["items"] ?? [[String: Any]]()) as? [[String: Any]])?.map(bare) else { return out + ["H1: items must be a list"] }
        if let c = top["count"], whole(c) != items.count { out.append("H1: count says \(whole(c).map(String.init) ?? "?") but \(items.count) tasks are listed") }
        out += conformance(moved: top)
        for m in (top["removed"] as? [[String: Any]] ?? []).map(bare) where m["nowIn"] != nil && ((m["nowIn"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty { out.append("H14: \((m["id"] as? String) ?? "a removed entry") nowIn must be an app's name") }
        var ids = Set<String>()
        for (n, i) in items.enumerated() {
            let id = (i["id"] as? String) ?? "", name = id.isEmpty ? "task \(n + 1)" : id
            // SDK 1.16, break test 10: every part a reader would drop is named here. Planted fault: OFP_PLANT_CHECKERQUIET.
            if ProcessInfo.processInfo.environment["OFP_PLANT_CHECKERQUIET"] == nil {
                if !id.isEmpty, !ids.insert(id).inserted { out.append("H1: \(name) appears twice") }
                for k in ["project", "why"] where i[k] != nil && !(i[k] is String) { out.append("H1: \(name) \(k) must be text") }
                for k in ["folders", "tags"] where i[k] != nil && !(i[k] is [String]) { out.append("H1: \(name) \(k) must be a list of text") }
                if i["tagged"] != nil, !isBool(i["tagged"]) { out.append("H1: \(name) tagged must be true or false") }
                for k in ["added", "changed", "doneAt", "droppedAt"] where i[k] != nil && date(i[k]) == nil { out.append("G2: \(name) \(k) is not an ISO 8601 date") }
                for k in ["floating", "doneWithSteps", "inOrder", "inbox", "repeatCatchUp"] where i[k] != nil && !isBool(i[k]) { out.append("G2: \(name) \(k) must be true or false") }
                for k in ["reminders", "steps", "tagRefs", "files", "linkedFiles"] where i[k] != nil && !(i[k] is [Any]) { out.append("G2: \(name) \(k) must be a list") }
            }
            if id.isEmpty || !(i["name"] is String) { out.append("H1: \(name) needs an id and a name") }
            for k in ["due", "start"] where i[k] != nil && date(i[k]) == nil { out.append("H7/G2: \(name) \(k) is not an ISO 8601 date") }
            if i["minutes"] != nil, whole(i["minutes"]) == nil { out.append("H7: \(name) minutes must be a whole number") }
            for k in ["note", "omnifocus", "priorityFrom", "repeats"] where i[k] != nil && !(i[k] is String) { out.append("H8: \(name) \(k) must be text") }
            if i["planned"] != nil, date(i["planned"]) == nil { out.append("H8/G2: \(name) planned is not an ISO 8601 date") }
            if i["movedAt"] != nil, date(i["movedAt"]) == nil { out.append("H8/G2: \(name) movedAt is not an ISO 8601 date") }
            if i["links"] != nil, !(i["links"] is [String]) { out.append("H8: \(name) links must be a list of addresses") }
            for k in ["flagged", "attachment"] where i[k] != nil && !isBool(i[k]) { out.append("H8: \(name) \(k) must be true or false") }
            if i["priority"] != nil, !(1...5).contains(whole(i["priority"]) ?? 0) { out.append("H8: \(name) priority must be 1 to 5") }
        }
        return out
    }
    /// H10: the ids that left OmniFocus because the user moved them.
    internal static func conformance(moved top: [String: Any]) -> [String] {
        guard let raw = top["moved"] else { return [] }
        guard let list = raw as? [[String: Any]] else { return ["H10: moved must be a list"] }
        var seen = Set<String>()
        return list.map(bare).flatMap { m -> [String] in
            let id = (m["id"] as? String) ?? ""
            if id.isEmpty { return ["H10: a moved entry has no id"] }
            return (seen.insert(id).inserted ? [] : ["H10: \(id) moved twice"]) + (date(m["at"]) == nil ? ["H10/G2: \(id) at is missing or not an ISO 8601 date"] : [])
        }
    }
    /// "omnifocus-taken.json", an app's receipt. Rules H2, H3, H5 and H9. (Version 1 lists plain ids.)
    internal static func conformance(taken data: Data) -> [String] {
        guard let raw = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return ["H2: not a JSON object"] }
        let top = bare(raw); var out: [String] = []
        if ((top["app"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty { out.append("H2: no app name") }
        for w in ["undecided", "notHeld"] { if let c = top[w], (whole(c) ?? -1) < 0 { out.append("H33: \(w) must be a whole number, 0 or more") } }
        if let c = top["sentCount"], (whole(c) ?? -1) < 0 { out.append("H3: sentCount must be a whole number, 0 or more") }
        if top["keeps"] != nil, !(top["keeps"] is [String]) { out.append("H9: keeps must be a list of names") }
        if top["saved"] != nil, !isBool(top["saved"]) { out.append("H11: saved must be true or false") }
        if top["takesFiles"] != nil, !isBool(top["takesFiles"]) { out.append("H34: takesFiles must be true or false") }
        for k in ["taken", "sentBack", "refused"] where top[k] != nil {
            guard let list = top[k] as? [Any] else { out.append("H2: \(k) must be a list"); continue }
            var seen = Set<String>()
            for (n, e) in list.enumerated() {
                let d = (e as? [String: Any]).map(bare), id = (e as? String) ?? (d?["id"] as? String) ?? ""
                if id.isEmpty { out.append("H2: \(k) entry \(n + 1) has no id") } else if k == "taken", !seen.insert(id).inserted { out.append("H2: \(id) taken twice") }
                if let d, k == "taken", d["done"] != nil, !isBool(d["done"]) { out.append("H2: \(id) done must be true or false") }
                if let d, d["at"] != nil, date(d["at"]) == nil { out.append("H2/G2: \(id) at is not an ISO 8601 date") }
                if let d, d["movedAt"] != nil, date(d["movedAt"]) == nil { out.append("H13/G2: \(id) movedAt is not an ISO 8601 date") }
                if k != "taken", let d, ((d["why"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty { out.append("H5: \(id) needs a reason") }
            }
        }
        return out
    }

    /// Picks the check by the file's own format.
    static func conformance(file data: Data) -> [String] {
        switch ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["format"] as? String {
        case doneFormat: return conformance(done: data)
        case calendarFormat: return conformance(calendar: data)
        case changesFormat: return conformance(changes: data)
        case rankedFormat: return conformance(ranked: data)
        case "omnifocus-handoff-v1": return conformance(handOff: data)
        case "omnifocus-taken-v1", "omnifocus-taken-v2": return conformance(taken: data)
        case let other? where other != feedFormat: return ["F1: unknown format \"\(other)\"; a feed says \(feedFormat)"]
        default: return conformance(feed: data)
        }
    }

}

/// Shared checks, public one by one in a plain extension (a source app, Dec 22 2026: "'public' modifier is redundant" four times
/// inside the public extension above, shown in every app's build).
extension PriorityKit {
    /// A JSON null is the same as a missing field (G3).
    public static func bare(_ d: [String: Any]) -> [String: Any] { d.filter { !($0.value is NSNull) } }
    /// No regex literal: Swift 5 mode rejects `/.../` without a flag.
    static let dateShape = try? NSRegularExpression(pattern: #"^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(\.\d{1,9})?(Z|[+-]\d{2}:\d{2})$"#)
    public static func date(_ v: Any?) -> Date? {
        // Strict: the whole string, and no day rolled over (Feb 30 is not Mar 2).
        guard let s = v as? String, let re = dateShape,
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        func part(_ n: Int) -> String? { Range(m.range(at: n), in: s).map { String(s[$0]) } }
        guard let zone = part(8) else { return nil }
        let f = ISO8601DateFormatter()
        if part(7) != nil { f.formatOptions = [.withInternetDateTime, .withFractionalSeconds] }
        guard let d = f.date(from: s) ?? { f.formatOptions = [.withInternetDateTime]; return f.date(from: String(s.prefix(19)) + zone) }() else { return nil }
        var cal = Calendar(identifier: .gregorian)
        let off = zone == "Z" ? 0 : (zone.hasPrefix("-") ? -1 : 1) * ((Int(zone.dropFirst().prefix(2)) ?? 0) * 3600 + (Int(zone.suffix(2)) ?? 0) * 60)
        cal.timeZone = TimeZone(secondsFromGMT: off) ?? TimeZone(identifier: "GMT")!
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
        guard c.year == part(1).flatMap(Int.init), c.month == part(2).flatMap(Int.init), c.day == part(3).flatMap(Int.init),
              c.hour == part(4).flatMap(Int.init), c.minute == part(5).flatMap(Int.init), c.second == part(6).flatMap(Int.init) else { return nil }
        return d
    }
    public static func isBool(_ v: Any?) -> Bool { (v as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false }
    public static func whole(_ v: Any?) -> Int? {
        // Exact: 1.00000000000000001 is not 1, and nothing past Int's range.
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), let i = Int(n.stringValue) else { return nil }
        return i
    }
}

/// Fixed times an app asks the task manager to put on the calendar (calendar-requests-v1, SPEC.md part 3).
public extension PriorityKit {
    static let calendarFormat = "calendar-requests-v1"
    struct CalendarRequest: Codable, Equatable, Sendable {
        public var id: String, title: String, start: Date, end: Date, place: String?, link: URL?, note: String?
        public init(id: String, title: String, start: Date, end: Date, place: String? = nil, link: URL? = nil, note: String? = nil) {
            self.id = id; self.title = title; self.start = start; self.end = end; self.place = place; self.link = link; self.note = note
        }
    }
    /// The file as bytes, checked first (C1, C2): throws KitError.invalid rather than write a bad list.
    static func calendarRequests(app: String, items: [CalendarRequest]) throws -> Data { try calendarFile(app: app, items: items, seq: nil, count: nil, removed: nil) }
    /// Written in one go (SDK 1.16): read back through JSONSerialization to add C6's words, a title, place or note lost an unseen mark (U+FEFF) at its start.
    private static func calendarFile(app: String, items: [CalendarRequest], seq: Int?, count: Int?, removed: [String]?) throws -> Data {
        struct Row: Encodable { var id: String, title: String, start: Date, end: Date, place: String?, link: String?, note: String? }
        struct File: Encodable { var format: String, app: String, items: [Row], seq: Int?, count: Int?, removed: [String]? }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try e.encode(File(format: calendarFormat, app: app, items: items.map {
            Row(id: $0.id, title: $0.title, start: $0.start, end: $0.end, place: $0.place, link: $0.link?.absoluteString, note: $0.note) }, seq: seq, count: count, removed: removed))
        let p = conformance(calendar: data)
        guard p.isEmpty else { throw KitError.invalid(p) }
        return data
    }
    /// The file with C6's seq, count and removed (the ids taken back on purpose since the last list), checked first.
    static func calendarRequests(app: String, items: [CalendarRequest], removed: [String], seq: Int) throws -> Data {
        var seen = Set(items.map(\.id)); let gone = removed.filter { seen.insert($0).inserted }
        return try calendarFile(app: app, items: items, seq: seq, count: items.count, removed: gone.isEmpty ? nil : gone)
    }
    /// Writes "calendar-requests.json" into `folder` whole, in place, with the same limits as writeFeed (G4, G5).
    static func writeCalendarRequests(app: String, items: [CalendarRequest], to folder: URL, seconds: Double = 10) throws {
        try writeCalendarRequests(app: app, items: items, stamped: nil, to: folder, seconds: seconds)
    }
    /// C6 (SDK 1.11): the same, numbered (seq one past the file already there) and counted, with the ids taken back on purpose
    /// since the last list, so the task manager tells a cancel from a list that lost its events.
    static func writeCalendarRequests(app: String, items: [CalendarRequest], removed: [String], to folder: URL, seconds: Double = 10) throws {
        try writeCalendarRequests(app: app, items: items, stamped: removed, to: folder, seconds: seconds)
    }
    internal static func writeCalendarRequests(app: String, items: [CalendarRequest], stamped removed: [String]?, to folder: URL, seconds: Double) throws {
        try safeName(app)
        let file = folder.appendingPathComponent("calendar-requests.json")
        // Checked here, before touching the drive; the numbered list itself is made inside the time limit and the file's own queue, so a
        // hung drive times out and two writers never take the same seq.
        _ = try removed.map { try calendarRequests(app: app, items: items, removed: $0, seq: 1) } ?? calendarRequests(app: app, items: items)
        let result: Result<Void, Error>? = limited(seconds, on: queue(for: file)) {
            Result {
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else { throw KitError.noFolder(folder.path) }
                let data = try removed.map { try calendarRequests(app: app, items: items, removed: $0, seq: nextSeq(file)) } ?? calendarRequests(app: app, items: items)
                // C5 (SDK 1.10.2): the file it replaces, when whole, is kept first as "calendar-requests.json.last-good", also in place
                // (never a temp file renamed in: G5), so a write cut short still leaves a list to read.
                if let old = try? Data(contentsOf: file), conformance(calendar: old).isEmpty, old != data {
                    try? replace(lastGood(file), with: old)   // a safety copy that fails never stops the new list (1.15.0)
                }
                try replace(file, with: data)
            }
        }
        guard let result else { throw KitError.timedOut(folder.path) }
        try result.get()
    }
    /// C5: the copy kept beside a list before it is written over.
    internal static func lastGood(_ file: URL) -> URL { file.deletingLastPathComponent().appendingPathComponent(file.lastPathComponent + ".last-good") }
}

/// F15 (SDK 1.7): whether a new feed replaces the last good one, or is held. Used by the task manager when it reads feeds.
public extension PriorityKit {
    struct Seal: Equatable, Sendable {
        public var seq: Int?, ids: [String], finishedOrRemoved: Set<String>
        public init(seq: Int?, ids: [String], finishedOrRemoved: Set<String> = []) { self.seq = seq; self.ids = ids; self.finishedOrRemoved = finishedOrRemoved }
    }
    /// nil: take the new feed. Otherwise why it is held (the last good copy stays).
    static func hold(new: Seal, lastGood: Seal?) -> String? {
        guard let old = lastGood else { return nil }
        if let n = new.seq, let o = old.seq, n < o { return "an older copy (seq \(n) after \(o))" }
        let now = Set(new.ids)
        let vanished = old.ids.filter { !now.contains($0) && !new.finishedOrRemoved.contains($0) }
        if vanished.count >= 5 && vanished.count * 2 >= old.ids.count {
            return "\(vanished.count) of \(old.ids.count) items vanished at once without being finished or removed"
        }
        return nil
    }
    /// F15: a file's own count and checksum agree with its items, or why not.
    static func torn(_ data: Data) -> String? {
        guard let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return "not readable" }
        return sealProblems(bare(top), ids: ((top["items"] as? [[String: Any]]) ?? []).map { ($0["id"] as? String) ?? "" })
            .first { $0.hasPrefix("F15: count") || $0.hasPrefix("F15: checksum") }
    }
}

/// D9 (SDK 1.8): whether a feed was written by an SDK older than the newest one known: this checker's own version, or the latestSdk
/// in the done file beside it (<shared folder>/Task Manager/Done for <App>.json). foremost-check prints it as "update available"
/// and fails on it only with --strict, which the user's own apps use so their AI sees it at the next build.
public extension PriorityKit {
    static func behind(feed data: Data, at path: URL? = nil) -> String? {
        guard let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], top["format"] as? String == feedFormat,
              let have = (top["sdk"] as? [String: Any])?["version"] as? String else { return nil }
        var newest = version
        if let path, let app = top["app"] as? String,
           let d = (homes(in: path.deletingLastPathComponent()) + [path.deletingLastPathComponent()]).lazy.compactMap({ try? Data(contentsOf: $0.appendingPathComponent("Done for \(app).json")) }).first,
           let done = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
           let v = (done["latestSdk"] as? [String: Any])?["version"] as? String, older(newest, than: v) { newest = v }
        return older(have, than: newest) ? "SDK behind: \(have), newest \(newest)" : nil
    }
    /// One file as the command line tools check it: what breaks a rule, and what is late (with `strict`, a missing stamp too). One place, so
    /// foremost-check and priorityctl never disagree (SDK 1.15.0).
    static func check(file data: Data, at path: URL, strict: Bool) -> (problems: [String], late: String?) {
        (conformance(file: data) + (strict ? misnamed(data, at: path) : []), behind(feed: data, at: path) ?? (strict ? unstamped(feed: data) : nil))
    }
    /// F1, --strict only: "<App> priorities.json" is named for the app inside it.
    internal static func misnamed(_ data: Data, at path: URL) -> [String] {
        let file = path.lastPathComponent
        guard file.hasSuffix(" priorities.json"), let app = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["app"] as? String,
              file != app + " priorities.json" else { return [] }
        return ["F1: the file is named \"\(file)\" but its app is \"\(app)\""]
    }
    /// --strict only: a feed with no
    /// sdk stamp can't say how old it is, so the user's own apps fail on it. Without --strict it still passes (G3, oldest feeds read).
    static func unstamped(feed data: Data) -> String? {
        guard let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], top["format"] as? String == feedFormat else { return nil }
        return (top["sdk"] as? [String: Any])?["version"] is String ? nil : "SDK unknown: no sdk field with a version (feed() adds it)"
    }
}
