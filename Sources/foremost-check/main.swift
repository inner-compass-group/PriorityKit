import Foundation
import PriorityKit

// foremost-check FILE...: checks feeds, done files and calendar requests against SPEC.md (any language's app can run it).
// Prints each broken rule by number; exit 1 when any file breaks one.
// An older SDK that still follows the spec is a notice, not a failure (ChatGPT review, Dec 22 2026, 11:39 AM: "A slightly older SDK
// should not automatically block a build"). --strict fails on it, for the user's own apps, so their AI still sees it at the next build.
let strict = CommandLine.arguments.contains("--strict")
let files = Array(CommandLine.arguments.dropFirst()).filter { $0 != "--strict" }
if files.isEmpty { print("usage: foremost-check FILE..."); exit(2) }
var bad = false
for f in files {
    guard let data = FileManager.default.contents(atPath: f) else { print("\(f): cannot be read"); bad = true; continue }
    let p = PriorityKit.conformance(file: data)
    let late = PriorityKit.behind(feed: data, at: URL(fileURLWithPath: f)) ?? (strict ? PriorityKit.unstamped(feed: data) : nil)
    if let late { print("\(f): \(strict ? "" : "update available (still works): ")\(late)") }
    if p.isEmpty { print("\(f): follows the task manager API v1 (SDK \(PriorityKit.version))") } else { p.forEach { print("\(f): \($0)") } }
    if !p.isEmpty || (strict && late != nil) { bad = true }
}
exit(bad ? 1 : 0)
