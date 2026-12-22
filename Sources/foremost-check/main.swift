import Foundation
import PriorityKit

// foremost-check FILE...: checks feeds, done files and calendar requests against SPEC.md (any language's app can run it).
// Prints each broken rule by number; exit 1 when any file breaks one.
let files = Array(CommandLine.arguments.dropFirst())
if files.isEmpty { print("usage: foremost-check FILE..."); exit(2) }
var bad = false
for f in files {
    guard let data = FileManager.default.contents(atPath: f) else { print("\(f): cannot be read"); bad = true; continue }
    let p = PriorityKit.conformance(file: data) + [PriorityKit.behind(feed: data, at: URL(fileURLWithPath: f))].compactMap { $0 }
    if p.isEmpty { print("\(f): follows the task manager API v1 (SDK \(PriorityKit.version))") } else { bad = true; p.forEach { print("\(f): \($0)") } }
}
exit(bad ? 1 : 0)
