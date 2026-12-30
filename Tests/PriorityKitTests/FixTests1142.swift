import Foundation
import ForemostTwoWay
import Testing
@testable import PriorityKit

/// Fixes from the code review of Dec 25 2026 (SDK 1.15.0).
@Suite(.serialized) struct FixTests1142 {
    func folder() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("kit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
    }
    func put(_ text: String, _ root: URL, _ device: String, _ home: String, _ name: String) throws {
        let dir = root.appendingPathComponent(device).appendingPathComponent(home)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: dir.appendingPathComponent(name))
    }
    func at(_ d: Date) -> String { ISO8601DateFormatter().string(from: d) }
    var first: String { PriorityKit.homes[0] }
    /// Plant: OFP_PLANT_HANDOFFCLOCK=1.
    @Test func G9_aClockADayAheadNeverWinsAHandOff() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        for (device, when, id) in [("Fast", Date().addingTimeInterval(86_400), "stale"), ("Right", Date().addingTimeInterval(-60), "fresh")] {
            try put("{\"format\":\"\(PriorityKit.handOffFormat)\",\"app\":\"S\",\"written\":\"\(at(when))\",\"items\":[],\"removed\":[{\"id\":\"\(id)\"}]}", root, device, first, "For S.json")
        }
        #expect(PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true })?.removed == ["fresh"])
    }
    /// Plant: OFP_PLANT_NOFRACTIONS=1.
    @Test func G2_aDoneFileWithFractionsOfASecondIsRead() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        try put("{\"format\":\"\(PriorityKit.doneFormat)\",\"app\":\"S\",\"written\":\"2026-12-21T20:00:00.123Z\",\"items\":[{\"id\":\"a\",\"at\":\"2026-12-21T19:00:00.5Z\"}]}", root, "D", first, "Done for S.json")
        #expect(PriorityKit.readDoneList(app: "S", macs: root, isLocal: { _ in true })?.items.map(\.id) == ["a"])
    }
    /// Plant: OFP_PLANT_ONEFOLDER=1.
    @Test func D1_aDoneFileIsFoundUnderEitherFolderName() throws {
        for home in PriorityKit.homes {
            let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
            try put("{\"format\":\"\(PriorityKit.doneFormat)\",\"app\":\"S\",\"written\":\"2026-12-21T20:00:00Z\",\"items\":[{\"id\":\"a\",\"at\":\"2026-12-21T19:00:00Z\"}]}", root, "D", home, "Done for S.json")
            #expect(PriorityKit.readDoneList(app: "S", macs: root, isLocal: { _ in true })?.items.count == 1, "\(home)")
        }
        #expect(PriorityKit.homes == ["OmniFocus" + " Priority", "Task" + " Manager"])
    }
    /// Plant: OFP_PLANT_KEEPSTARTED=1.
    @Test func F1_aSaveThatFailsBeforeApplyingLeavesNothingBehind() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        let blocked = root.appendingPathComponent("a file"); try Data("x".utf8).write(to: blocked)
        let log = try PriorityKit.AppliedLog(url: blocked.appendingPathComponent("log.json"))
        #expect(throws: (any Error).self) { try log.keep("op", .init(op: "op", started: .now, ack: nil)) }
        #expect(log.unfinished.isEmpty)
    }
    /// Plant: OFP_PLANT_STARTEACH=1.
    @Test func theChosenFolderIsOpenedOnce() throws {
        let root = try folder(), name = "kit-\(UUID().uuidString)", d = try #require(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: root) }
        guard let data = try? root.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        d.set(data, forKey: PriorityKit.SharedFolder.key)
        let before = PriorityKit.SharedFolder.starts
        for _ in 0..<10 { #expect(PriorityKit.SharedFolder.url(d) != nil) }
        #expect(PriorityKit.SharedFolder.starts - before <= 2, "another test may open its own folder in between")
        PriorityKit.SharedFolder.clear(d); #expect(PriorityKit.SharedFolder.url(d) == nil)
    }
    /// Plant: OFP_PLANT_STRICTKINDS=1.
    @Test func A2_aKindFromANewerAppLeavesTheRestReadable() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        let when = at(Date())
        try put("{\"format\":\"priority-action-v1\",\"app\":\"S\",\"written\":\"\(when)\",\"count\":2,\"changes\":[{\"op\":\"1\",\"kind\":\"snooze\",\"id\":\"a\",\"at\":\"\(when)\",\"date\":\"\(when)\"},{\"op\":\"2\",\"kind\":\"teleport\",\"id\":\"a\",\"at\":\"\(when)\"}]}", root, "D", first, "Actions for S.json")
        let read = PriorityKit.readChanges(app: "S", macs: root, isLocal: { _ in true }), list = try #require(read)
        let acks = PriorityKit.answer(list.changes, answered: [], current: { _ in .init(rev: nil) }, apply: { _ in nil })
        #expect(acks.map(\.result) == [.applied, .rejected])
    }
    func newer(_ version: String, _ extra: String) -> Data {
        Data("{\"format\":\"priority-feed-v1\",\"app\":\"S\",\"written\":\"2026-12-21T20:00:00Z\",\"sdk\":{\"name\":\"PriorityKit\",\"version\":\"\(version)\"},\"items\":[{\"id\":\"a\",\"title\":\"T\",\"priority\":2}],\(extra)}".utf8)
    }
    /// Plant: OFP_PLANT_CLOSEDLISTS=1.
    @Test func G3_aWordFromANewerSDKIsNoError() {
        let new = "\"capabilities\":[\"feed\",\"actions\",\"plugins\"],\"acceptsActions\":[\"snooze\",\"teleport\"],\"removed\":[{\"id\":\"b\",\"at\":\"2026-12-21T19:00:00Z\",\"why\":\"merged\"}]"
        #expect(PriorityKit.conformance(feed: newer("99.0.0", new)).isEmpty)
        #expect(PriorityKit.conformance(feed: newer("1.10.0", new)).count == 3, "from an SDK that knew better, each is still a mistake")
    }
    /// Plant: OFP_PLANT_REMOVEDLOOSE=1.
    @Test func F17_removedEntriesAreOncePerIdAndNoOlderThanAMonth() {
        let r = "\"removed\":[{\"id\":\"b\",\"at\":\"2026-12-21T19:00:00Z\"},{\"id\":\"b\",\"at\":\"2026-12-21T19:00:00Z\"},{\"id\":\"c\",\"at\":\"2026-10-01T19:00:00Z\"}]"
        #expect(PriorityKit.conformance(feed: newer(PriorityKit.version, r)).filter { $0.hasPrefix("F17") }.count == 2)
    }
    @Test func F1_theFileNameMustMatchTheApp() {
        let d = newer(PriorityKit.version, "\"seq\":1"), wrong = URL(fileURLWithPath: "/tmp/Other priorities.json")
        #expect(PriorityKit.check(file: d, at: wrong, strict: true).problems.count == 1 && PriorityKit.check(file: d, at: wrong, strict: false).problems.isEmpty)
        #expect(PriorityKit.check(file: d, at: URL(fileURLWithPath: "/tmp/S priorities.json"), strict: true).problems.isEmpty)
        #expect(PriorityKit.check(file: d, at: URL(fileURLWithPath: "/tmp/scratch.json"), strict: true).problems.isEmpty)
    }
    /// Plant: OFP_PLANT_EMPTYPING=1.
    @Test func P1_aNameWithNoPlainLettersStillGetsItsOwnPing() {
        let a = PriorityKit.pingSafe("\u{65E5}\u{8A18}"), b = PriorityKit.pingSafe("\u{8A08}\u{753B}")
        #expect(a.count == 16 && b.count == 16 && a != b && PriorityKit.pingSafe("Sample App") == "SampleApp")
    }
    /// Each kind of shared file is known by its own rules. Plant: OFP_PLANT_DOCTORFEW=1.
    @Test func H1_H2_R1_theDoctorKnowsEveryKindOfFile() throws {
        let root = try folder(); defer { try? FileManager.default.removeItem(at: root) }
        let when = at(Date()), top = "\"app\":\"S\",\"written\":\"\(when)\""
        try put("{\"format\":\"omnifocus-handoff-v1\",\(top),\"count\":1,\"items\":[{\"id\":\"a\",\"name\":\"T\"}]}", root, "D", first, "For S.json")
        try put("{\"format\":\"foremost-ranked-v1\",\(top),\"items\":[{\"id\":\"a\",\"rank\":1,\"inTodayTop\":true}]}", root, "D", first, "Ranked for S.json")
        try put("{\"format\":\"priority-action-v1\",\(top),\"changes\":[]}", root, "D", first, "Actions for S.json")
        try put("{\"format\":\"omnifocus-taken-v2\",\"app\":\"S\",\"taken\":[{\"id\":\"a\",\"at\":\"\(when)\"}],\"sentCount\":1}", root, "D", "S", "omnifocus-taken.json")
        let all = PriorityKit.doctor(macs: root)
        #expect(all.count == 4 && all.allSatisfy { $0.problems.isEmpty }, "\(all.map { ($0.path as NSString).lastPathComponent + " " + $0.problems.joined() })")
        #expect(PriorityKit.conformance(file: Data("{\"format\":\"omnifocus-handoff-v1\",\(top),\"count\":2,\"items\":[{\"id\":\"\"}]}".utf8)).count == 2)
        #expect(PriorityKit.conformance(file: Data("{\"format\":\"omnifocus-taken-v2\",\"app\":\"S\",\"taken\":[\"a\",\"a\"],\"refused\":[{\"id\":\"b\"}]}".utf8)).count == 2)
        #expect(PriorityKit.conformance(file: Data("{\"format\":\"something-v9\"}".utf8)).first?.contains("unknown format") == true)
    }
}

/// An app on the public kit may have set its own folder name; 1.15.0 reads two known names and must still leave that app's alone
///. Plant: OFP_PLANT_OWNFOLDER=1.
@Test func aFolderNameTheAppSetIsTheOnlyOneRead() {
    let device = URL(fileURLWithPath: "/shared/Device")
    func names(_ mine: String?) -> [String] { PriorityKit.homes(in: device, named: mine).map(\.lastPathComponent) }
    #expect(names("My Tasks") == ["My Tasks"])
    #expect(names(nil).isEmpty)
    #expect(names(PriorityKit.homes[0]).count == 2 && names(PriorityKit.homes[1]).count == 2)
    #expect(PriorityKit.deviceSubfolder.map(PriorityKit.homes.contains) == true)
}
