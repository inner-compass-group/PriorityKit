import Foundation
import Testing
@testable import ForemostTwoWay
@testable import PriorityKit

/// Problems another AI's review of SDK 1.16 found on Dec 30 2026, each proved here first.
@Suite struct SecondReviewTests {
    func read(_ s: String) throws -> PriorityKit.HandOffItem { try PriorityKit.decoder().decode(PriorityKit.HandOffItem.self, from: Data(s.utf8)) }

    /// A task whose title is not in the list is not whole. An empty title that is there is only empty. Planted fault: OFP_PLANT_NONAMEWHOLE.
    @Test func H16_aTaskWithNoTitleInTheListIsNotWhole() throws {
        for no in [#"{"id": "a", "movedAt": "2026-12-30T15:00:00Z"}"#, #"{"id": "a", "name": null, "movedAt": "2026-12-30T15:00:00Z"}"#] {
            let i = try read(no); #expect(i.unread == ["name"] && !i.whole && PriorityKit.Taken(i).movedAt == nil)
        }
        #expect(try read(#"{"id": "a", "name": "", "movedAt": "2026-12-30T15:00:00Z"}"#).whole)
    }
    /// How a repeat runs, with no rule beside it: the rule was lost on the way. Planted fault: OFP_PLANT_LONEREPEATWHOLE.
    @Test func H19_howARepeatRunsWithNoRuleIsNotWhole() throws {
        let i = try read(#"{"id": "a", "name": "A", "repeatFrom": "done", "repeatCatchUp": true, "movedAt": "2026-12-30T15:00:00Z"}"#)
        #expect(i.unread == ["repeats"] && !i.whole && i.repeatFrom == nil && i.extra["repeatFrom"] == .text("done"))
        #expect(try read(#"{"id": "a", "name": "A", "repeatFrom": null, "movedAt": "2026-12-30T15:00:00Z"}"#).whole)
    }
    /// A number too long for a plain one, in a word from a later version, keeps every digit. Planted fault: OFP_PLANT_LONGNUMBERCUT.
    @Test func H23_aLongNumberKeepsEveryDigit() throws {
        for n in ["9223372036854775809", "18446744073709551615", "12345678901234567.891", "-9223372036854775809", "0.1", "1e300", "7", "12.5"] {
            let i = try read(#"{"id": "a", "name": "A", "later": {"n": [\#(n)]}}"#)
            let out = String(decoding: try JSONEncoder().encode(i), as: UTF8.self)
            #expect(out.contains("[\(n)]") || n == "1e300" && out.contains("[1e+300]"), "\(n) in \(out)")
        }
    }
    /// Tasks inside tasks far deeper than any person makes them: no crash, and the press is not answered. Planted fault: OFP_PLANT_DEEPREAD.
    @Test(arguments: [9, 10, 60, 250, 2_000]) func H20_aVeryDeepTaskNeverStopsTheApp(_ deep: Int) async throws {
        var s = #"{"id": "s0", "name": "S"}"#
        if deep < 2_000 { for n in 1...deep { s = #"{"id": "s\#(n)", "name": "S", "steps": [\#(s)]}"# } }
        else { s = String(repeating: #"{"id": "x", "name": "S", "steps": ["#, count: deep) + s + String(repeating: "]}", count: deep) }
        let text = s
        // On a queue, as the reader does it: its thread has the smallest stack.
        let i = PriorityKit.limited(20, on: DispatchQueue(label: "deep")) { try? self.read(text) }
        try #require(i != nil, "it came back in time")
        if let i = i! { #expect(i.unread.contains("steps") || deep == 0) }
    }
}
