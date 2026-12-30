import Foundation
#if canImport(ForemostTwoWay)
import ForemostTwoWay
import PriorityKit
#endif

/// The hand-off list, read by the package's own reader (`readHandOff`). It names each part it could not read (`item.unread`, H16), and gives no list at
/// all for one that holds another number of tasks than it says, or two tasks with one id.
public struct IntakeReading: Equatable, Sendable {
    /// nil: no list, or one that can't be trusted now. Nothing is changed; read again later (H10).
    public var list: PriorityKit.HandOffList?
    public var notes: IntakeListNotes
    public init(_ list: PriorityKit.HandOffList?, notes: IntakeListNotes = .init()) { self.list = list; self.notes = notes }

    /// Reads "For <app>.json" from every device's folder in `shared`. Waits for the disk, up to `seconds` (G4): never call it on the main thread.
    public static func read(app: String, shared: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal, seconds: Double = 10) -> IntakeReading {
        IntakeReading(PriorityKit.readHandOff(app: app, macs: shared, isLocal: isLocal, seconds: seconds))
    }
}
