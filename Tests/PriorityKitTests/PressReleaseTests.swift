import Foundation
import PriorityKit
import ForemostTwoWay
import Testing

/// H15, kit 1.16: only the device where Move was pressed can release that press. The loss it removes, for every app the same (the Master
/// Coordinator for the user, Dec 29 2026): "Mac A presses Move, A's songs arrive on B but A's list has not, Wrong App is pressed on B", and the
/// only copy went. "A copy that stays too long is fine; a lost one never is." Made-up tasks; times are hours from now.
@Suite struct PressReleaseTests {
    let now = Date()
    func iso(_ hours: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(hours * 3600)) }
    func at(_ hours: Double) -> Date { ISO8601DateFormatter().date(from: iso(hours))! }
    let plain = #"{"id":"a","name":"A"}"#
    func whole(_ press: Double) -> String { #"{"id":"a","name":"A","note":"made up","movedAt":"\#(iso(press))"}"# }
    func mark(_ hours: Double, tookBack: Double? = nil, nowIn: String? = nil) -> String {
        #","removed":[{"id":"a","at":"\#(iso(hours))","why":"wrong app"\#(tookBack.map { #","tookBack":"\#(iso($0))""# } ?? "")\#(nowIn.map { #","nowIn":"\#($0)""# } ?? "")}]"#
    }
    let newKit = #","kit":"1.16.0""#
    /// What a read finds when each device's list is: (device, written, items, the rest).
    func read(_ lists: [(String, Double, String, String)]) throws -> PriorityKit.HandOffList {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("press-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: root) }
        for (device, written, items, more) in lists {
            let f = root.appendingPathComponent(device).appendingPathComponent("Task Manager/For S.json")
            try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(#"{"format":"omnifocus-handoff-v1","app":"S","written":"\#(iso(written))","items":[\#(items)]\#(more)}"#.utf8).write(to: f)
        }
        let list = PriorityKit.readHandOff(app: "S", macs: root, isLocal: { _ in true })
        return try #require(list, "the lists were refused")
    }

    /// The order that lost a task: the copy (pressed on Mac A, 10 hours ago) reached this device before Mac A's list did.
    @Test func H15_onlyTheMacThatPressedReleasesAPress() throws {
        let press = at(-10)
        // In hand: Mac A's list from before the press, and Mac B's with the Wrong App mark.
        let silent = try read([("Mac A", -11, plain, ""), ("Mac B", -5, "", mark(-5))])
        #expect(silent.removed == ["a"] && silent.drops("a", movedAt: press), "kit 1.15 let the only copy go here")
        #expect(!silent.drops("a", movedAt: press, pressedOn: "Mac A"), "Mac A has not written since the press: this may be the only copy")
        #expect(!silent.drops("a", movedAt: press, pressedOn: nil), "nobody knows who pressed: it stays")
        #expect(!silent.drops("a", movedAt: press, pressedOn: "Mac C"), "the Mac that pressed has no list here: it stays")
        // Mac A wrote after the press but before the mark: it has not answered the mark yet.
        let early = try read([("Mac A", -7, plain, ""), ("Mac B", -5, "", mark(-5))])
        #expect(!early.drops("a", movedAt: press, pressedOn: "Mac A"))
        // Mac A, on a kit before 1.16, wrote after the mark and holds neither the press nor the move: it took the task back.
        let spoke = try read([("Mac A", -4, plain, ""), ("Mac B", -5, "", mark(-5))])
        #expect(spoke.drops("a", movedAt: press, pressedOn: "Mac A"))
        #expect(!spoke.drops("a", movedAt: press, pressedOn: nil) && !spoke.drops("a", movedAt: press, pressedOn: "Mac C"))
    }

    /// A sender on kit 1.16 says which press it took back, and nothing else releases its presses.
    @Test func aSenderOnTheNewKitReleasesOnlyByNamingThePress() throws {
        let press = at(-10)
        let quiet = try read([("Mac A", -4, plain, newKit), ("Mac B", -5, "", mark(-5))])
        #expect(quiet.saysTookBack == ["Mac A"] && !quiet.drops("a", movedAt: press, pressedOn: "Mac A"), "a new sender that took it back would have said so")
        let said = try read([("Mac A", -4, "", newKit + mark(-4.5, tookBack: -10)), ("Mac B", -5, "", mark(-5))])
        #expect(said.drops("a", movedAt: press, pressedOn: "Mac A") && said.drops("a", movedAt: press, pressedOn: nil))
        let other = try read([("Mac A", -4, "", newKit + mark(-4.5, tookBack: -9)), ("Mac B", -5, "", mark(-5))])
        #expect(!other.drops("a", movedAt: press, pressedOn: "Mac A"), "it took back another press, not the one this copy holds")
        // Mac B names the press, but Mac A pressed it: only Mac A can release it.
        let wrongMac = try read([("Mac A", -4, plain, newKit), ("Mac B", -5, "", mark(-5, tookBack: -10))])
        #expect(!wrongMac.drops("a", movedAt: press, pressedOn: "Mac A"))
    }

    /// A task the task manager cleared (named in `moved`) is only in the app: no Wrong App mark takes it, whatever the lists say later.
    @Test func aTaskOnceNamedMovedNeverGoesOnAMark() throws {
        let press = at(-10)
        let spoke = try read([("Mac A", -4, plain, ""), ("Mac B", -5, "", mark(-5))])
        #expect(spoke.drops("a", movedAt: press, pressedOn: "Mac A") && !spoke.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true))
    }

    /// A list that still holds a press speaks for the task however old the press is.
    @Test func aListThatStillHoldsThePressKeepsTheCopy() throws {
        let press = at(-40 * 24)
        let held = try read([("Mac A", -4, whole(-40 * 24), ""), ("Mac B", -5, "", mark(-5))])
        #expect(held.removed == ["a"], "the reader holds a mark back only for 30 days from the press")
        #expect(held.drops("a", movedAt: press) && !held.drops("a", movedAt: press, pressedOn: "Mac A"))
    }

    /// The lists name a moved task for 60 days. Past 50 days from the press, a list without it proves nothing.
    @Test func aListFromLongAfterThePressProvesNothing() throws {
        let lists = try read([("Mac A", -4, plain, ""), ("Mac B", -5, "", mark(-5))])
        #expect(lists.drops("a", movedAt: at(-45 * 24), pressedOn: "Mac A"))
        #expect(!lists.drops("a", movedAt: at(-55 * 24), pressedOn: "Mac A"))
    }

    /// Two Macs each pressed Move for one task: the reader hands over the newest press and names the Mac whose press that is.
    @Test func theReaderSaysWhichMacPressedMatchedByTime() throws {
        let l = try read([("Mac A", -9, whole(-10), ""), ("Mac B", -7, whole(-8), "")])
        #expect(l.items.first?.movedAt == at(-8) && l.pressedOn == ["a": "Mac B"])
        #expect(l.presses == ["a": ["Mac A": at(-10), "Mac B": at(-8)]] && l.listWritten == ["Mac A": at(-9), "Mac B": at(-7)])
    }

    /// A copy that was never moved whole is only a title: OmniFocus has the task, so any mark takes it, as before.
    @Test func aTitleCopyStillGoesOnAnyMark() throws {
        let silent = try read([("Mac A", -11, plain, ""), ("Mac B", -5, "", mark(-5))])
        #expect(silent.drops("a", movedAt: nil, pressedOn: nil) && !silent.drops("b", movedAt: nil, pressedOn: nil))
    }
    /// SDK 1.19, owed to the task manager build 440: Move, the task is cleared, then Undo (or Put Back). The task is open in the task manager
    /// again, so the app's copy must go, or it is in two places. The device that pressed says so with a mark that names the press.
    /// Plants: OFP_PLANT_OLDRELEASE, ANYRELEASE, ANYDEVICE, MOVEDGOES, HELDGOES.
    func moved(_ hours: Double) -> String { #","moved":[{"id":"a","at":"\#(iso(hours))"}]"# }
    @Test func H15_aTakeBackOfThisVeryPressWinsOverAnOlderMove() throws {
        let press = at(-10)
        // Mac A pressed, cleared (its list named the task moved), and then took the press back. Its newest list no longer names the move.
        let undone = try read([("Mac A", -4, plain, newKit + mark(-4.5, tookBack: -10))])
        #expect(undone.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true), "the copy saw `moved`, and the device that pressed took that press back")
        #expect(undone.drops("a", movedAt: press, pressedOn: nil, sawMoved: true), "who pressed is not known: the mark names the press")
        #expect(undone.releasedAt("a", movedAt: press, pressedOn: "Mac A") == at(-4.5))
        // Mac B's older list still names the task moved: older than the mark, so it says nothing new.
        let stale = try read([("Mac A", -4, plain, newKit + mark(-4.5, tookBack: -10)), ("Mac B", -6, "", newKit + moved(-8))])
        #expect(stale.moved.map(\.id) == ["a"] && stale.movedSaid == ["a": at(-6)] && !stale.removed.contains("a"), "the reader still holds the mark out of `removed`")
        #expect(stale.drops("a", movedAt: press, pressedOn: "Mac A") && stale.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true))
        #expect(!stale.drops("a", movedAt: press), "the older call never takes a task a list names moved")
    }
    @Test func H15_aTakeBackDoesNotWinOverALaterMoveOrAnotherPress() throws {
        let press = at(-10)
        // A list written after the mark names the task moved: that may be a later clear, and this may be the only copy.
        let later = try read([("Mac A", -4, plain, newKit + mark(-4.5, tookBack: -10)), ("Mac B", -3, "", newKit + moved(-8))])
        #expect(!later.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true) && later.releasedAt("a", movedAt: press, pressedOn: "Mac A") == nil)
        // The move itself is dated after the mark, in a list that gives no time of its own to go by.
        var built = try read([("Mac A", -4, plain, newKit + mark(-4.5, tookBack: -10))])
        built.moved = [.init(id: "a", at: at(-4))]
        #expect(!built.drops("a", movedAt: press, pressedOn: "Mac A"))
        // It took back another press, not the one this copy holds.
        let other = try read([("Mac A", -4, plain, newKit + mark(-4.5, tookBack: -9))])
        #expect(!other.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true))
        // Another device names the press: only the one that pressed can release it.
        let wrongMac = try read([("Mac A", -4, plain, newKit), ("Mac B", -4.5, "", newKit + mark(-4.5, tookBack: -10))])
        #expect(!wrongMac.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true))
        // A list still sends the task whole: it speaks for it.
        let held = try read([("Mac A", -4, plain, newKit + mark(-4.5, tookBack: -10)), ("Mac B", -6, whole(-10), newKit)])
        #expect(!held.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true))
        // An older sender, or a plain Wrong App mark: no `tookBack`, so a task once named moved stays, as before.
        let plainMark = try read([("Mac A", -4, plain, mark(-4.5))])
        #expect(plainMark.drops("a", movedAt: press, pressedOn: "Mac A") && !plainMark.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true))
        let newPlain = try read([("Mac A", -4, plain, newKit + mark(-4.5))])
        #expect(!newPlain.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true))
    }
    /// Move seeds 61 and 299: Move and a clear on one device; before the other has heard, the task
    /// is filed there for another app. It ends open in the task manager and held by both apps. The device that pressed sees it open again
    /// and names the press it took back, on the mark that says where the task is now. Plant: OFP_PLANT_REFILEUNSAID.
    @Test func H15_filedForAnotherApp_thePressTakenBackLetsTheFirstAppsCopyGo() throws {
        let press = at(-10)
        let filed = try read([("Mac A", -4, "", newKit + mark(-4.5, tookBack: -10, nowIn: "Other App")), ("Mac B", -6, "", newKit + moved(-8))])
        #expect(filed.released("a", movedAt: press, pressedOn: "Mac A") == .init(device: "Mac A", at: at(-4.5), tookBack: press, nowIn: "Other App"))
        #expect(filed.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true), "the device that pressed took the press back: the copy goes, and the other app has the task")
        #expect(!filed.drops("a", movedAt: press), "the older call is as it was: a task filed elsewhere never goes by it")
        // Filed for another app with no press named: worked out, not pressed, so it never takes a moved task (H14).
        let worked = try read([("Mac A", -4, "", newKit + mark(-4.5, nowIn: "Other App")), ("Mac B", -6, "", newKit + moved(-8))])
        #expect(worked.releases["a"] == nil && !worked.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true))
        // The other device names the press: it did not press it.
        let far = try read([("Mac A", -4, "", newKit), ("Mac B", -4.5, "", newKit + mark(-4.5, tookBack: -10, nowIn: "Other App"))])
        #expect(!far.drops("a", movedAt: press, pressedOn: "Mac A", sawMoved: true))
    }
}
