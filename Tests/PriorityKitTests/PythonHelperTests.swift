#if os(macOS) || os(Linux)
import Foundation
import Testing

/// The script helper (python/foremost_feed.py) says the same as the Swift checker about the protocol number (F16). Its own tests
/// run here too, with their planted mistake, so one `swift test` covers the two languages together.
@Test(.timeLimit(.minutes(3))) func pythonHelper_saysTheSameAsTheSwiftChecker() throws {
    let kit = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let env = ProcessInfo.processInfo.environment
    let checker = env["FOREMOST_CHECK"] ?? kit.appendingPathComponent(".build/debug/foremost-check").path
    try #require(FileManager.default.isExecutableFile(atPath: checker), "foremost-check is not built, so nothing would be compared")
    let p = Process(), log = FileManager.default.temporaryDirectory.appendingPathComponent("python-helper-\(UUID().uuidString).txt")
    FileManager.default.createFile(atPath: log.path, contents: nil)
    defer { try? FileManager.default.removeItem(at: log) }
    let out = try FileHandle(forWritingTo: log)
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = ["python3", "-I", kit.appendingPathComponent("python/test_foremost_feed.py").path]
    p.environment = env.filter { !$0.key.hasPrefix("OFP_PLANT_") }.merging(["FOREMOST_CHECK": checker]) { $1 }
    p.standardOutput = out; p.standardError = out
    try p.run(); p.waitUntilExit(); try out.close()
    let said = try String(contentsOf: log, encoding: .utf8)
    #expect(p.terminationStatus == 0, Comment(rawValue: String(said.suffix(1500))))
    #expect(!said.contains("skipped"), "the comparison with the Swift checker ran")
    for plant in ["OFP_PLANT_WIRE_ANYPROTOCOL: caught"] { #expect(said.contains(plant), Comment(rawValue: plant)) }
}
#endif
