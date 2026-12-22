import ForemostSDK
import Foundation

// A sample source app: writes three to-dos into the shared folder and says what it wrote.
// Usage: swift run sample-source <folder>
guard CommandLine.arguments.count == 2 else { print("usage: sample-source <folder>"); exit(2) }
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let items = [
    Foremost.Item(id: "invoice-42", title: "Send invoice 42", priority: 2, deadline: Date().addingTimeInterval(86_400), minutes: 10),
    Foremost.Item(id: "call-printer", title: "Call the printer about the proofs", priority: 3, minutes: 15),
    Foremost.Item(id: "plan-week", title: "Plan next week", priority: 4, goal: Date().addingTimeInterval(3 * 86_400), minutes: 30),
]
do {
    try Foremost.writeFeed(app: "Sample App", items: items, to: folder, capabilities: ["done"], makeFolder: true)
    Foremost.ping(.appChanged("Sample App"))
    print("wrote \(items.count) to-dos to \(folder.appendingPathComponent("Sample App priorities.json").path)")
} catch { print("not written: \(error)"); exit(1) }
