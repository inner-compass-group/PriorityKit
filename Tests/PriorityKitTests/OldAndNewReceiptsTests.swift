import Foundation
import PriorityKit
import ForemostTwoWay
import Testing

/// Kit rule 3 for receipts: the fixed sample receipts in PriorityKit/Samples are what apps on
/// each kit version write. Here: they are well formed and made up, and this kit's writer still writes exactly the 1.15 one, word for word, so
/// the sample the task manager's reader is tested against is the truth. the task manager's side: Tests/ExportsTests/OldAndNewReceiptsTests.swift.
@Suite struct OldAndNewReceiptsTests {
    static let samples = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Samples")
    static let names = ["receipt-1.13.json", "receipt-1.14.json", "receipt-1.15.json", "receipt-1.16-planned.json"]
    func json(_ url: URL) throws -> [String: Any] {
        let any = try JSONSerialization.jsonObject(with: Data(contentsOf: url)), name = url.lastPathComponent
        return try #require(any as? [String: Any], "\(name) is not a JSON object")
    }
    func day(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        let plain = ISO8601DateFormatter(), fine = ISO8601DateFormatter(); fine.formatOptions.insert(.withFractionalSeconds)
        return plain.date(from: s) ?? fine.date(from: s)
    }

    @Test func theSampleReceiptsAreMadeUpAndWellFormed() throws {
        for n in Self.names {
            let j = try json(Self.samples.appendingPathComponent(n))
            #expect(j["format"] as? String == "omnifocus-taken-v2" && j["app"] as? String == "S", "\(n)")
            let taken = try #require(j["taken"] as? [[String: Any]], "\(n)")
            #expect(!taken.isEmpty && taken.allSatisfy { ($0["id"] as? String ?? "").hasPrefix("made-up-") && day($0["at"]) != nil }, "\(n)")
        }
    }

    /// The writer, given what the 1.15 sample says, writes the same words with the same values: no word more, none less.
    @Test func thisKitsWriterStillWritesTheSampleReceiptWordForWord() throws {
        let want = try json(Self.samples.appendingPathComponent("receipt-1.15.json"))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("receipt-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Mac A/S"); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let at = try #require(day("2026-12-29T17:00:10Z")), press = try #require(day("2026-12-29T16:59:00Z"))
        try PriorityKit.writeTaken(app: "S", taken: [.init(id: "made-up-1", at: at, done: false, link: URL(string: "sample://item/1"), movedAt: press), .init(id: "made-up-2", at: at)],
                                   sentCount: 2, keeps: [.due, .flagged, .links, .minutes, .note, .planned, .priority, .start, .tags], saved: true, to: folder)
        let got = try json(folder.appendingPathComponent("omnifocus-taken.json"))
        #expect(Set(got.keys) == Set(want.keys), "top words: \(got.keys.sorted()) against \(want.keys.sorted())")
        #expect(got["format"] as? String == want["format"] as? String && got["app"] as? String == "S" && got["sentCount"] as? Int == 2 && got["saved"] as? Bool == true)
        #expect(got["keeps"] as? [String] == want["keeps"] as? [String])
        let g = try #require(got["taken"] as? [[String: Any]]), w = try #require(want["taken"] as? [[String: Any]])
        #expect(g.count == w.count)
        for (a, b) in zip(g, w) {
            #expect(Set(a.keys) == Set(b.keys), "an entry's words: \(a.keys.sorted()) against \(b.keys.sorted())")
            #expect(a["id"] as? String == b["id"] as? String && a["done"] as? Bool == b["done"] as? Bool && a["link"] as? String == b["link"] as? String)
            #expect(day(a["at"]) == day(b["at"]) && day(a["movedAt"]) == day(b["movedAt"]))
        }
        #expect((got["sentBack"] as? [Any])?.isEmpty == true && (got["refused"] as? [Any])?.isEmpty == true)
    }
}
