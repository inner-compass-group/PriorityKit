// Sample App takes tasks from the task manager. Everything between the hand-off list and the receipt is in TaskIntake.
import Foundation
import PriorityKit
import TaskIntake

/// The app's own item. Yours is whatever your app keeps already.
struct SampleItem { var id: String, taskID: String, title: String, note: String }

final class SampleApp {
    var items: [SampleItem] = []          // your own database
    var log: [String] = []                // counts and reasons only, never a title
    let shared: URL, store: IntakeFileStore

    /// shared: the folder the user picked. home: this app's own folder on this device, such as Application Support/Sample App.
    init(shared: URL, home: URL) throws {
        self.shared = shared
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        store = IntakeFileStore(file: home.appendingPathComponent("intake.json"))
    }

    /// On launch, on the task manager's ping, every 20 minutes, and after each change below. From a background task: it waits for the disk.
    func takeTasks(device: String) {
        let result = IntakeRound.run(app: "Sample App", shared: shared, receipts: shared.appendingPathComponent("\(device)/Sample App"), store: store,
                                     shows: [.note, .due, .planned, .priority, .links]) { news, book in   // the parts the screens show
            for n in news {
                switch n {
                case .new(let task), .newerParts(let task, _):
                    // Look first: a round that stopped here last time runs again.
                    if let i = items.firstIndex(where: { $0.taskID == task.id }) { items[i].title = task.item.name; items[i].note = task.item.note ?? "" }
                    else { items.append(SampleItem(id: UUID().uuidString, taskID: task.id, title: task.item.name, note: task.item.note ?? "")) }
                    let mine = items.first { $0.taskID == task.id }!
                    book.made(task.id, ownID: mine.id, ownLink: URL(string: "sampleapp://item/\(mine.id)"))
                case .dropped(let task, _): items.removeAll { $0.taskID == task.id }
                case .left(let task) where task.item.movedAt == nil && !task.onlyCopy:   // finished or withdrawn there
                    items.removeAll { $0.taskID == task.id }; try book.remove(task.id, at: .now)
                case .left, .onlyCopy: break   // stays here; list book.forYourFeed in your own feed
                }
            }
        }
        log.append(result.stopped?.why ?? "Took \(result.taken), holds \(result.held).")
    }

    /// The Send Back button. Returns why not, in words to show.
    func sendBack(_ taskID: String) -> String? {
        do { try store.change { try $0.giveBack(taskID, why: "not for Sample App", at: .now) } } catch { return (error as? IntakeRefusal)?.why ?? (error as? IntakeStop)?.why }
        items.removeAll { $0.taskID == taskID }; return nil
    }

    /// The details screen: draw each row as you like.
    func details(_ taskID: String) throws -> [IntakeDetails.Row] {
        guard case .book(let book) = try store.load(), let task = book.record(taskID) else { return [] }
        return IntakeDetails(task, locale: .current, timeZone: .current).rows
    }
}
