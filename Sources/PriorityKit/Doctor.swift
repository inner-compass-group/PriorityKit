import Foundation

/// What priorityctl reports: every shared file under a shared folder, checked against the
/// spec, and each feed's SDK and protocol. Reads one level of <shared folder>/ and its "Task Manager" folder only; never scans wider,
/// and prints ids and rule numbers, never a title.
public extension PriorityKit {
    /// One shared file and the rules it breaks.
    struct FileReport: Sendable, Equatable { public var path: String, problems: [String] }
    /// One feed's SDK, protocol and number.
    struct VersionLine: Sendable, Equatable { public var app: String, mac: String, sdk: String?, route: String?, protocolVersion: Int?, seq: Int?, behind: Bool }

    /// The shared files under `macs`: feeds, done files, hand-off lists, ranks, requests, receipts and calendar requests, in each device's
    /// folder or straight in the picked one.
    static func sharedFiles(macs: URL) -> [URL] {
        let fm = FileManager.default
        var out: [URL] = []
        let few = ProcessInfo.processInfo.environment["OFP_PLANT_DOCTORFEW"] != nil   // planted fault: only feeds and done files, as before 1.15.0
        func shared(_ n: String) -> Bool {
            n.hasSuffix(" priorities.json") || (n.hasSuffix(".json") && (["Done for "] + (few ? [] : ["For ", "Ranked for ", "Actions for "])).contains { n.hasPrefix($0) })
        }
        let names = ((try? fm.contentsOfDirectory(atPath: macs.path)) ?? []).sorted()
        if !few { out += names.filter { shared($0) || isConflictedCopy($0) }.map { macs.appendingPathComponent($0) } }
        for mac in names {
            let dir = macs.appendingPathComponent(mac)
            for sub in [dir] + homes(in: dir) {
                for name in ((try? fm.contentsOfDirectory(atPath: sub.path)) ?? []).sorted()
                where shared(name) || isConflictedCopy(name) {
                    out.append(sub.appendingPathComponent(name))
                }
                for app in ((try? fm.contentsOfDirectory(atPath: sub.path)) ?? []).sorted() {
                    for file in ["calendar-requests.json"] + (few ? [] : ["omnifocus-taken.json"]) {
                        let c = sub.appendingPathComponent(app).appendingPathComponent(file)
                        if fm.fileExists(atPath: c.path) { out.append(c) }
                    }
                }
            }
        }
        return out
    }
    /// A cloud drive's conflicted copy of a shared file ("….json"); SDK 1.12, gap 5.
    static func isConflictedCopy(_ name: String) -> Bool { name.hasSuffix(").json") && name.lowercased().contains("conflict") }
    /// doctor: every shared file and what's wrong with it (empty problems: it follows the spec). A conflicted copy is always a
    /// problem: no reader opens it, so whatever it holds is lost until someone merges it by hand.
    static func doctor(macs: URL) -> [FileReport] {
        sharedFiles(macs: macs).map { u in
            if isConflictedCopy(u.lastPathComponent) {
                return FileReport(path: u.path, problems: ["G8: a cloud conflicted copy; no reader opens it, so merge what it holds into the real file, then remove it"])
            }
            guard let d = try? Data(contentsOf: u) else { return FileReport(path: u.path, problems: ["cannot be read"]) }
            return FileReport(path: u.path, problems: conformance(file: d))
        }
    }
    /// versions: each feed's SDK, route, protocol and seq; `behind` when its version is older than this SDK's or missing.
    static func versions(macs: URL) -> [VersionLine] {
        sharedFiles(macs: macs).filter { $0.lastPathComponent.hasSuffix(" priorities.json") }.compactMap { u in
            guard let d = try? Data(contentsOf: u), let top = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return nil }
            let sdk = top["sdk"] as? [String: Any], v = sdk?["version"] as? String
            return VersionLine(app: (top["app"] as? String) ?? u.lastPathComponent, mac: u.deletingLastPathComponent().lastPathComponent,
                               sdk: v, route: sdk?["route"] as? String, protocolVersion: (top["protocolVersion"] as? NSNumber)?.intValue,
                               seq: (top["seq"] as? NSNumber)?.intValue, behind: v.map { $0.compare(version, options: .numeric) == .orderedAscending } ?? true)
        }
    }
}
