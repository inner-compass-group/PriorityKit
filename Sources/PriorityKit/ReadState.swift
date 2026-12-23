import Foundation

/// SDK 1.12, gap 7. Why a read of a shared file came back
/// with nothing, so an app can say "waiting for a cloud drive" rather than "nothing done". The reads themselves are unchanged: they still
/// return nil in every one of these cases, never an empty list.
public extension PriorityKit {
    enum ReadState: Equatable, Sendable {
        /// Read; `count` items (0 means the file truly lists nothing).
        case ok(count: Int)
        /// No such file in any device's folder.
        case missing
        /// A newer copy is still coming down from the cloud; the read waits for it.
        case downloading
        /// Files are there but none follows the spec (cut short, wrong format, another app's).
        case invalid
        /// The drive did not answer in time.
        case timedOut
        public var plain: String {
            switch self {
            case .ok(let n): return n == 0 ? "read: it lists nothing" : "read: \(n) item\(n == 1 ? "" : "s")"
            case .missing: return "no file yet"
            case .downloading: return "waiting for a newer copy to download"
            case .invalid: return "a file is there but can't be used (cut short or wrong format)"
            case .timedOut: return "the drive did not answer in time"
            }
        }
    }

    /// The state of "Done for <App>.json" under `macs`, as `readDoneList` would see it.
    static func doneState(app: String, macs: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal, seconds: Double = 10,
                          now: Date = .now) -> ReadState {
        limited(seconds) { () -> ReadState in
            if let found = scanDone(app: app, macs: macs, isLocal: isLocal, now: now) { return .ok(count: found.items.count) }
            let fm = FileManager.default, name = "Done for \(app).json"
            let files = (((try? fm.contentsOfDirectory(atPath: macs.path)) ?? []).map {
                macs.appendingPathComponent($0).appendingPathComponent("Task Manager").appendingPathComponent(name)
            } + [macs.appendingPathComponent(name)]).filter { fm.fileExists(atPath: $0.path) }
            if files.isEmpty { return .missing }
            if files.contains(where: { !isLocal($0) }) { return .downloading }
            return .invalid
        } ?? .timedOut
    }
}
