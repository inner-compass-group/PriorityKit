import ForemostTwoWay
import Foundation
import PriorityKit

// priorityctl: the PriorityKit SDK's command line.
//   priorityctl validate FILE...      check feeds, done files and calendar requests against SPEC.md (as foremost-check)
//   priorityctl doctor [MACS]         check every shared file under the shared folder; exit 1 if any breaks a rule
//   priorityctl versions [MACS]       each feed's SDK, route, protocol and seq, and which are behind this SDK
//   priorityctl ping APP              ask APP to read what the task manager wrote for it now (Darwin notification, no data)
// MACS is the shared folder that holds one folder for each device. Without it: PRIORITYKIT_FOLDER, then FOREMOST_MACS, then the current
// folder. Prints ids and rule numbers, never a title.
let args = Array(CommandLine.arguments.dropFirst()), env = ProcessInfo.processInfo.environment
let macs = URL(fileURLWithPath: args.count > 1 ? args[1] : env["PRIORITYKIT_FOLDER"] ?? env["FOREMOST_MACS"] ?? FileManager.default.currentDirectoryPath)
func usage() -> Never { print("usage: priorityctl validate [--strict] FILE... | doctor [MACS] | versions [MACS] | ping APP   (SDK \(PriorityKit.version))"); exit(2) }
guard let cmd = args.first else { usage() }
switch cmd {
case "validate":
    let strict = args.contains("--strict")  // an older SDK is a notice; a failure only with --strict
    let files = Array(args.dropFirst()).filter { $0 != "--strict" }; if files.isEmpty { usage() }
    var bad = false
    for f in files {
        guard let d = FileManager.default.contents(atPath: f) else { print("\(f): cannot be read"); bad = true; continue }
        let p = PriorityKit.conformance(file: d), late = PriorityKit.behind(feed: d, at: URL(fileURLWithPath: f))
        if let late { print("\(f): \(strict ? "" : "update available (still works): ")\(late)") }
        if p.isEmpty { print("\(f): follows the task manager API v1 (SDK \(PriorityKit.version))") } else { p.forEach { print("\(f): \($0)") } }
        if !p.isEmpty || (strict && late != nil) { bad = true }
    }
    exit(bad ? 1 : 0)
case "doctor":
    let r = PriorityKit.doctor(macs: macs)
    for f in r where !f.problems.isEmpty {
        f.problems.prefix(3).forEach { print("\(f.path): \($0)") }
        if f.problems.count > 3 { print("\(f.path): and \(f.problems.count - 3) more") }
    }
    let bad = r.filter { !$0.problems.isEmpty }.count
    print("doctor: \(r.count) files, \(r.count - bad) follow the spec, \(bad) break a rule (SDK \(PriorityKit.version))")
    exit(bad == 0 ? 0 : 1)
case "versions":
    for v in PriorityKit.versions(macs: macs) {
        print("\(v.app) (\(v.mac)): SDK \(v.sdk ?? "unknown")\(v.route.map { " by \($0)" } ?? ""), protocol \(v.protocolVersion.map(String.init) ?? "before 1.7"), seq \(v.seq.map(String.init) ?? "-")\(v.behind ? "  <- behind \(PriorityKit.version)" : "")")
    }
case "ping":
    guard args.count == 2 else { usage() }
    PriorityKit.ping(.foremostChanged(args[1])); print("pinged \(args[1])")
default: usage()
}
