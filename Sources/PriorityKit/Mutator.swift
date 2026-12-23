import Foundation

/// SDK 1.12, gap 6. A Done file and an
/// Actions request can both finish the same item. Both go through one `Mutator`: the app's one handler, called only when the item
/// isn't already in the asked state, so finishing from both paths runs the app's handler once.
public extension PriorityKit {
    enum Mutation: Equatable, Sendable {
        case close(String), reopen(String), snooze(String, Date), plan(String, Date?), estimate(String, Int)
        public var id: String {
            switch self { case .close(let i), .reopen(let i), .snooze(let i, _), .plan(let i, _), .estimate(let i, _): return i }
        }
    }
    struct Mutator {
        /// nil when the app has no such item; otherwise whether it is closed now.
        public let isClosed: (String) -> Bool?
        /// The app's one place that changes its own items. Returns nil when done, or why it could not be.
        public let handle: (Mutation) -> String?
        public init(isClosed: @escaping (String) -> Bool?, handle: @escaping (Mutation) -> String?) { self.isClosed = isClosed; self.handle = handle }

        /// Runs one mutation; a close of a closed item or a reopen of an open one is already done and never reaches `handle`.
        public func run(_ m: Mutation) -> String? {
            guard let closed = isClosed(m.id) else { return "no item \(m.id)" }
            switch m {
            case .close where closed, .reopen where !closed: return nil
            default: return handle(m)
            }
        }
        /// The Done file's actions (`PriorityKit.actions`) through the one handler. Returns the ids actually finished and reopened.
        public func run(done a: (finish: [String], reopen: [String])) -> (finished: [String], reopened: [String]) {
            (a.finish.filter { isClosed($0) == false && run(.close($0)) == nil }, a.reopen.filter { isClosed($0) == true && run(.reopen($0)) == nil })
        }
        /// For `answer(_:log:current:apply:)` and `answer(_:answered:current:apply:)`: an Actions request as a mutation.
        public func apply(_ c: Change) -> String? {
            switch c.known {
            case .complete: return run(.close(c.id))
            case .reopen: return run(.reopen(c.id))
            case .snooze: return c.date.map { run(.snooze(c.id, $0)) } ?? "snooze needs a date"
            case .plan: return run(.plan(c.id, c.plannedDay()))
            case .estimate: return c.minutes.map { run(.estimate(c.id, $0)) } ?? "estimate needs minutes"
            case nil: return "unknown kind \(c.kind)"
            }
        }
    }
}
