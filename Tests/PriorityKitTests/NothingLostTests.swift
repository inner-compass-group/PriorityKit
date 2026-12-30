import Foundation
import PriorityKit
import ForemostTwoWay
import Testing

/// H21 and H22, kit 1.16. the user, Dec 29 2026: "I don't wanna lose any data that comes from OmniFocus." On Dec 30 he listed the 18 parts of an
/// action from OmniFocus's own inspector. Made-up tasks only.
@Suite struct NothingLostTests {
    /// The parts by his names. For a carried one: the words it is sent in with a made-up value each, and the words an app says in `keeps`
    /// (none for the title, which every task has). For one that stays: why. A part with neither fails the test below.
    enum Goes { case carried(words: [String: String], keeps: [String]), stays(String), nowhere }
    static let noon = #""2027-01-05T19:00:00Z""#
    static let parts: [(name: String, goes: Goes)] = [
        ("Title", .carried(words: ["name": #""Made-up""#], keeps: [])),
        ("Project", .carried(words: ["project": #""Samples""#, "folders": #"["Made-up"]"#], keeps: ["project", "folders"])),
        ("Tags", .carried(words: ["tags": #"["sample"]"#], keeps: ["tags"])),
        ("Defer", .carried(words: ["start": noon], keeps: ["start"])),
        ("Planned", .carried(words: ["planned": noon], keeps: ["planned"])),
        ("Due", .carried(words: ["due": noon], keeps: ["due"])),
        ("Repeat", .carried(words: ["repeats": #""FREQ=WEEKLY""#, "repeatFrom": #""done""#, "repeatAnchor": #""due""#, "repeatCatchUp": "true"], keeps: ["repeats", "repeatHow"])),
        ("Duration", .carried(words: ["minutes": "45"], keeps: ["minutes"])),
        ("Status", .carried(words: ["doneAt": noon, "droppedAt": noon], keeps: ["steps"])),
        ("Flag", .carried(words: ["flagged": "true"], keeps: ["flagged"])),
        ("Notifications", .carried(words: ["reminders": #"[{"minutesFromDue":-30}]"#], keeps: ["reminders"])),
        ("Completed", .carried(words: ["doneAt": noon], keeps: ["steps"])),
        ("Dropped", .carried(words: ["droppedAt": noon], keeps: ["steps"])),
        ("Added", .carried(words: ["added": noon], keeps: ["added"])),
        ("Changed", .carried(words: ["changed": noon], keeps: ["changed"])),
        ("Note", .carried(words: ["note": #""Made-up note""#, "links": #"["https://example.com"]"#], keeps: ["note", "links"])),
        ("Attachments", .stays("attachment is true, and the whole task stays in OmniFocus")),
        ("Subactions", .carried(words: ["steps": #"[{"id":"made-up-2","name":"Step"}]"#, "place": "0", "inOrder": "true", "doneWithSteps": "true"], keeps: ["steps", "doneWithSteps"])),
    ]
    /// His list, as he gave it, kept apart from the table above so a part taken out of the table is missed.
    static let his = ["Title", "Project", "Tags", "Defer", "Planned", "Due", "Repeat", "Duration", "Status", "Flag", "Notifications", "Completed", "Dropped",
                      "Added", "Changed", "Note", "Attachments", "Subactions"]

    func item(_ words: [String: String]) throws -> PriorityKit.HandOffItem {
        let all = ["id": #""made-up-1""#, "name": #""One""#].merging(words) { _, b in b }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode(PriorityKit.HandOffItem.self, from: Data("{\(all.map { "\"\($0)\":\($1)" }.joined(separator: ","))}".utf8))
    }

    @Test(arguments: his) func H22_iDontWannaLoseAnyDataThatComesFromOmniFocus(_ name: String) throws {
        let goes = Self.parts.first { $0.name == name }?.goes ?? .nowhere
        let spec = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SPEC.md"), encoding: .utf8)
        let row = spec.split(separator: "\n").first { $0.hasPrefix("| \(name) | ") }.map(String.init) ?? ""
        switch goes {
        case .carried(let words, let keeps):
            let read = try item(words), e = JSONEncoder(); e.dateEncodingStrategy = .iso8601
            let back = try #require(try JSONSerialization.jsonObject(with: e.encode(read)) as? [String: Any])
            for w in words.keys.sorted() {
                #expect(back[w] != nil, "\(name): the reader drops \(w)")
                #expect(row.contains("`\(w)`"), "\(name): SPEC H22 does not name \(w)")
            }
            #expect(read.unread.isEmpty, "\(name)")
            #expect(row.contains("| Carried |"), "\(name)")
            for k in keeps { #expect(PriorityKit.HandOffField(rawValue: k) != nil, "\(name): no app can say it keeps \(k)") }
        case .stays(let why):
            #expect(!why.isEmpty && row.contains("| Stays |"), "\(name)")
            #expect(try item(["attachment": "true"]).attachment == true, "the app is told that something stayed behind")
        case .nowhere:
            Issue.record("\(name) is neither carried nor named as staying in OmniFocus")
        }
    }
    @Test func H22_theListIsHisEighteen() { #expect(Self.his.count == 18 && Set(Self.parts.map(\.name)) == Set(Self.his)) }

    @Test func H21_whenHeMadeItArrivesAsSent() throws {
        let i = try item(["added": #""2026-11-02T15:15:00Z""#])
        #expect(i.added == ISO8601DateFormatter().date(from: "2026-11-02T15:15:00Z") && i.changed == nil && i.due == nil && i.unread.isEmpty)
    }
    @Test func H21_whenHeLastChangedItArrivesAsSent() throws {
        let i = try item(["changed": #""2027-01-07T21:40:00Z""#])
        #expect(i.changed == ISO8601DateFormatter().date(from: "2027-01-07T21:40:00Z") && i.added == nil && i.unread.isEmpty)
    }
    @Test func H21_oneThatCantBeReadIsNamedNotGuessed() throws {
        #expect(try item(["added": #""last spring""#, "changed": "7"]).unread == ["added", "changed"])
    }
}
