// swift-tools-version: 6.0
// The PriorityKit SDK (module ForemostSDK; the same code is also importable as PriorityKit, its first name, so apps that copied it
// keep building). How any app hands its to-dos to the task manager and hears back what was done there.
// No dependencies, so any app can add it by path or git.
import PackageDescription
import Foundation

// Apps that copy Package.swift and Sources without Tests: the test target is declared only where its folder is (1.12.2).
let hasTests = FileManager.default.fileExists(atPath: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Tests/PriorityKitTests").path)
let hasIntakeTests = FileManager.default.fileExists(atPath: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Tests/TaskIntakeTests").path)

let package = Package(
    name: "PriorityKit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    // Split so an app adds only what it needs:
    // PriorityKit is the core (feed, done file, calendar requests, the rules and their checks); ForemostLinks and ForemostTwoWay are
    // optional; ForemostSDK brings all three.
    products: [.library(name: "ForemostSDK", targets: ["ForemostSDK"]), .library(name: "PriorityKit", targets: ["PriorityKit"]),
               .library(name: "ForemostLinks", targets: ["ForemostLinks"]), .library(name: "ForemostTwoWay", targets: ["ForemostTwoWay"]),
               // Optional: the steps between reading the hand-off list and writing the receipt, and the checks an app runs on its own store.
               .library(name: "TaskIntake", targets: ["TaskIntake"]), .library(name: "TaskIntakeChecks", targets: ["TaskIntakeChecks"]),
               .executable(name: "foremost-check", targets: ["foremost-check"]), .executable(name: "priorityctl", targets: ["priorityctl"]),
               .executable(name: "sample-source", targets: ["sample-source"]), .executable(name: "sample-reader", targets: ["sample-reader"])],
    targets: [
        .target(name: "PriorityKit"),
        .target(name: "ForemostLinks", dependencies: ["PriorityKit"]),
        .target(name: "ForemostTwoWay", dependencies: ["PriorityKit"]),
        .target(name: "TaskIntake", dependencies: ["PriorityKit", "ForemostTwoWay"]),
        .target(name: "TaskIntakeChecks", dependencies: ["TaskIntake", "PriorityKit", "ForemostTwoWay"]),
        .target(name: "ForemostSDK", dependencies: ["PriorityKit", "ForemostLinks", "ForemostTwoWay"]),
        .executableTarget(name: "foremost-check", dependencies: ["PriorityKit"]),
        .executableTarget(name: "priorityctl", dependencies: ["PriorityKit", "ForemostTwoWay"]),
        .executableTarget(name: "sample-source", dependencies: ["ForemostSDK"]),
        .executableTarget(name: "sample-reader", dependencies: ["PriorityKit"]),
    ] + (hasTests ? [.testTarget(name: "PriorityKitTests", dependencies: ["PriorityKit", "ForemostLinks", "ForemostTwoWay"])] : [])
      + (hasIntakeTests ? [.testTarget(name: "TaskIntakeTests", dependencies: ["TaskIntake", "TaskIntakeChecks", "PriorityKit", "ForemostTwoWay"])] : [])
)
