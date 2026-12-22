import Foundation
// A flat copy has no PriorityKit module to import.
#if canImport(PriorityKit)
import PriorityKit
#endif

/// Optional part of the PriorityKit SDK: icgforemost:// links (SPEC.md part 4). Add the ForemostLinks product only if your app uses them.
public extension PriorityKit {
    /// Instant actions in the task manager, with no file round trip: open the link with NSWorkspace.shared.open (Mac), UIApplication.shared.open
    /// (iPhone) or Shortcuts' Open URL. Open only shows the task. Finish, reopen and add are asked in the task manager and happen only when
    /// the user presses the button there, so an app can never change their list by itself.
    enum Action: Equatable, Sendable {
        case open(id: String), finish(id: String, app: String), reopen(id: String, app: String), add(title: String, app: String)
        public var url: URL {
            var c = URLComponents(); c.scheme = "icgforemost"
            switch self {
            case .open(let id): c.host = "open"; c.queryItems = [.init(name: "id", value: id)]
            case .finish(let id, let app): c.host = "finish"; c.queryItems = [.init(name: "id", value: id), .init(name: "app", value: app)]
            case .reopen(let id, let app): c.host = "reopen"; c.queryItems = [.init(name: "id", value: id), .init(name: "app", value: app)]
            case .add(let title, let app): c.host = "add"; c.queryItems = [.init(name: "title", value: title), .init(name: "app", value: app)]
            }
            return c.url!
        }
    }

}
