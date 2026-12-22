import Foundation
import PriorityKit

// A sample task manager's reader: lists every app's feed in the folder, checks it, and shows its items by priority.
// Usage: swift run sample-reader <folder>
guard CommandLine.arguments.count == 2 else { print("usage: sample-reader <folder>"); exit(2) }
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasSuffix(" priorities.json") }.sorted()
if names.isEmpty { print("no lists in \(folder.path)") }
for name in names {
    guard let data = FileManager.default.contents(atPath: folder.appendingPathComponent(name).path),
          let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { print("\(name): not readable"); continue }
    let problems = PriorityKit.conformance(feed: data)
    let app = top["app"] as? String ?? name
    print("\(app): \(problems.isEmpty ? "follows the spec" : problems.joined(separator: "; "))")
    let items = (top["items"] as? [[String: Any]] ?? []).sorted { ($0["priority"] as? Int ?? 9) < ($1["priority"] as? Int ?? 9) }
    for i in items { print("  {\(i["priority"] ?? "?")} \(i["title"] ?? "")") }
}
