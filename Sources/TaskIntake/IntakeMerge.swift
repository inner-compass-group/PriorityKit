import Foundation
#if canImport(ForemostTwoWay)
import ForemostTwoWay
import PriorityKit
#endif

/// One thing a new list means for your app.
public enum IntakeNews: Equatable, Sendable {
    /// Taken now: make your own item, then call `book.made(...)`.
    case new(IntakeRecord)
    /// Parts were added or replaced: bring your own item up to date. With `nextTurn` in `changed` a repeating task has come round again (SDK 1.18): its
    /// dates are the next turn's, and it is open (`finishedAt` is nil), so open your own item too.
    case newerParts(IntakeRecord, changed: Set<String>)
    /// This app has the only copy now.
    case onlyCopy(IntakeRecord)
    /// The user marked it Wrong App, or filed it for another app (`nowIn`). It is no longer in the book: take your own item away.
    case dropped(IntakeRecord, nowIn: String?)
    /// It left the list without being moved: finished or withdrawn there. It is still in the book, until you call `book.remove`. Look at
    /// `item.movedAt` and `onlyCopy` first: with either, the user once moved it here, so ask before you take it away.
    case left(IntakeRecord)
    /// The word in `changed` for a repeating task that has come round again.
    public static let nextTurn = "turn"
}

/// What was seen about a list besides its tasks. Empty when `IntakeReading` read it; for an app or a test with its own way to read.
public struct IntakeListNotes: Equatable, Sendable {
    /// By id: parts that are in the list and can't be read.
    public var unreadable: [String: Set<String>]
    /// Ids that name two different tasks in one list. They are left alone: neither taken nor changed.
    public var twoTasks: Set<String>
    /// False when the list says it holds another number of tasks than it does. Nothing is then taken to have left it.
    public var addsUp: Bool
    public init(unreadable: [String: Set<String>] = [:], twoTasks: Set<String> = [], addsUp: Bool = true) { self.unreadable = unreadable; self.twoTasks = twoTasks; self.addsUp = addsUp }
}

/// The book after a list was merged into it, and what that means for the app.
public struct IntakeMerge: Equatable, Sendable {
    public var book: IntakeBook, news: [IntakeNews] = []
    /// Counts for the result: refused now, left alone (two tasks with one id), and moved to this app on another device (not in this book).
    public var refused = 0, leftAlone = 0, movedElsewhere = 0

    /// Merges a hand-off list into a book. Pure: no disk, no clock. No list (nil) changes nothing at all (H10).
    /// `refuse`: says why your app won't take a new task (H1), or nil to take it. `asksFirst`: a new task waits for `IntakeBook.accept`.
    public static func merge(_ list: PriorityKit.HandOffList?, into book: IntakeBook, notes: IntakeListNotes = .init(), now: Date, asksFirst: Bool = false,
                             refuse: (PriorityKit.HandOffItem) -> String? = { _ in nil }) -> IntakeMerge {
        guard let list else { return IntakeMerge(book: Plant.noListClears.isOn ? IntakeBook() : book) }
        var out = IntakeMerge(book: book)
        // A list written before the last one read arrived late, or its folder was put back. It may still bring a new task or a newer press,
        // but nothing that is only missing from it has left. A list from a clock over an hour ahead sets no mark for the others (G9).
        let isOld = book.lastWritten.map { list.written < $0 } ?? false
        if !isOld, list.written <= now.addingTimeInterval(PriorityKit.clockSlack) { out.book.lastWritten = list.written }
        out.book.lastCount = list.count
        if Plant.decidesInTime.isOn { for i in out.book.records.indices where now.timeIntervalSince(out.book.records[i].takenAt) > 30 * 86_400 { out.book.records[i].undecided = false } }
        out.book.letGo.removeAll { now.timeIntervalSince($0.at) > 90 * 86_400 }
        var at = Dictionary(out.book.records.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var changed: [String: Set<String>] = [:], new = Set<String>()
        let movedNow = Set(list.moved.map(\.id))

        for item in list.items where !blank(item.id) {
            let id = item.id, bad = notes.unreadable[id] ?? []
            // A task sent whole is read from the list of the device where Move was pressed, which can be older than the newest list.
            let written = item.movedAt == nil ? list.written : min(list.pressedOn[id].flatMap { list.listWritten[$0] } ?? list.written, list.written)
            if notes.twoTasks.contains(id) { out.leftAlone += 1; continue }
            if let i = at[id] {
                let before = out.book.records[i].item.movedAt, isNewer = out.book.records[i].isNewer(item, now: now)
                let comesRound = out.book.records[i].hear(item, unreadable: bad, written: written, isNewer: isNewer, isMoved: movedNow.contains(id), now: now)
                var parts = out.book.records[i].take(item, unreadable: bad, isOld: isOld, nextTurn: comesRound, now: now)
                out.book.records[i].settle()
                if comesRound { parts.insert(IntakeNews.nextTurn) }
                // Which device pressed goes with the press held (H15). Learned later for the same press, it is filled in, never changed.
                if let held = out.book.records[i].item.movedAt, held == item.movedAt, before != held || out.book.records[i].pressedOn == nil { out.book.records[i].pressedOn = list.pressedOn[id] }
                if !parts.isEmpty { changed[id, default: []].formUnion(parts) }
                continue
            }
            // Marked Wrong App, and this press is not newer than the mark.
            if list.drops(id, movedAt: item.movedAt) { continue }
            let answer = (out.book.givenBack + out.book.refused).filter { $0.id == id }.max { $0.at < $1.at }
            if let answer, !(item.movedAt.map { $0 > answer.at } ?? false), !Plant.takesTwice.isOn { continue }
            if let gone = out.book.letGo.first(where: { $0.id == id }), list.written <= gone.at, !(item.movedAt.map { $0 > gone.at } ?? false) { continue }
            if let why = refuse(item) {
                out.book.givenBack.removeAll { $0.id == id }; out.book.refused.removeAll { $0.id == id }
                out.book.refused.append(IntakeAnswer(id: id, at: now, why: blank(why) ? "not for this app" : why, record: answer?.record)); out.refused += 1
                continue
            }
            var record = IntakeRecord(item: item, takenAt: now, unreadable: bad)
            record.undecided = asksFirst || Plant.asksAlways.isOn; record.pressedOn = item.movedAt == nil ? nil : list.pressedOn[id]
            _ = record.hear(item, unreadable: bad, written: written, isNewer: false, isMoved: movedNow.contains(id), now: now)
            // Taken before, given back, and moved here since: the app's own id and extras are still its own.
            if let was = answer?.record { record.ownID = was.ownID; record.ownLink = was.ownLink; record.extras = was.extras; record.later = was.later }
            out.book.givenBack.removeAll { $0.id == id }; out.book.refused.removeAll { $0.id == id }; out.book.letGo.removeAll { $0.id == id }
            at[id] = out.book.records.count; out.book.records.append(record); new.insert(id)
        }

        // Moved: ours is the only copy from now on, whatever any later list says (H10).
        var only = Set<String>()
        for m in list.moved {
            guard let i = at[m.id] else { out.movedElsewhere += 1; continue }
            if !out.book.records[i].onlyCopy { out.book.records[i].onlyCopy = true; only.insert(m.id) }
        }
        // Wrong App, or filed for another app that has it now (H4, H14). One moved here goes only when the device that pressed took that press back
        // (H15). In any doubt it stays, and the next round asks again.
        // SDK 1.19: the only copy goes too, on one mark alone: the device that pressed took this very press back (Undo after a clear, Put
        // Back), newer than any list that still names the task moved. The reader holds that mark out of `removed`, so its id is asked for here.
        var dropped: [(IntakeRecord, String?)] = [], markedAt: [String: Date] = [:]
        for id in Set(list.removed).union(list.releases.keys).sorted() {
            guard let i = at[id] else { continue }
            let r = out.book.records[i]
            let tookBack = r.item.movedAt.flatMap { r.onlyCopy ? list.released(id, movedAt: $0, pressedOn: r.pressedOn) : nil }
            guard list.removed.contains(id) || tookBack != nil || Plant.dropsMoved.isOn else { continue }
            let marked = tookBack?.at ?? list.removedAt[id]
            if !Plant.dropsMoved.isOn {
                let goes = Plant.anyMark.isOn ? !r.onlyCopy && list.drops(id, movedAt: r.item.movedAt) : list.drops(id, movedAt: r.item.movedAt, pressedOn: r.pressedOn, sawMoved: r.onlyCopy)
                guard goes else { continue }
                // The only copy goes on nothing but that one mark, as it stayed on every mark up to 1.18. One whose press this device never knew
                // has no press to take back, so a plain mark never takes it. One the user changed here stays too: the task put back there
                // does not hold what they wrote here. It is then in both places until they settle it, and nothing is lost.
                if r.onlyCopy, tookBack == nil, !Plant.onlyGoes.isOn { continue }
                if r.onlyCopy, !r.editedHere.isEmpty, !Plant.editedGoes.isOn { continue }
                // An older list's mark counts only when it was made after this copy was saved.
                if isOld, !(marked.map { $0 > r.savedAt } ?? false) { continue }
            }
            markedAt[id] = marked
            dropped.append((r, tookBack == nil ? list.nowIn[id] : tookBack?.nowIn))
        }
        if !dropped.isEmpty {
            let ids = Set(dropped.map(\.0.id)); out.book.records.removeAll { ids.contains($0.id) }
            for (r, to) in dropped { out.book.note(letGo: r.id, at: min(markedAt[r.id] ?? now, now), why: to == nil ? "wrong app" : "in another app") }
        }
        // Left the list. Kept in the book and told to the app, never taken away here. A list that covers only a part says nothing about the rest (H25).
        let whole = notes.addsUp && (!list.partial || Plant.partialLeaves.isOn)
        let offered = Set(list.items.map(\.id)), moved = movedNow
        var left = Set<String>()
        if !isOld {
            for i in out.book.records.indices {
                let id = out.book.records[i].id
                if offered.contains(id) { out.book.records[i].leftListAt = nil }
                else if whole { out.book.records[i].turns.stays = nil }
                if !offered.contains(id), whole, out.book.records[i].leftListAt == nil { out.book.records[i].leftListAt = now; if !moved.contains(id) { left.insert(id) } }
            }
        }
        if Plant.extrasLost.isOn { for i in out.book.records.indices { out.book.records[i].extras = [:] } }

        for r in out.book.records {
            if new.contains(r.id) { out.news.append(.new(r)) } else if let c = changed[r.id] { out.news.append(.newerParts(r, changed: c)) }
            if only.contains(r.id) { out.news.append(.onlyCopy(r)) }
            if left.contains(r.id) { out.news.append(.left(r)) }
        }
        out.news += dropped.map { .dropped($0.0, nowIn: $0.1) }
        return out
    }
}

extension IntakeRecord {
    /// Takes in what a list says about a task held already. Returns the parts that changed.
    ///   A newer press: every part it has, but never over one the user changed here. A part it lacks was taken away there when the sender says
    ///   what is set on the task itself (`own`, SDK 1.16), and goes here too; an older sender may not know the part, so then it stays as it was.
    ///   The same press, or neither moved: only parts this copy lacks or could not read before.
    ///   An older press, or a list with only the title: nothing.
    ///   The next turn of a repeating task (`hear`, SDK 1.18): as a newer press, and the press held stays.
    mutating func take(_ new: PriorityKit.HandOffItem, unreadable bad: Set<String>, isOld: Bool, nextTurn: Bool = false, now: Date) -> Set<String> {
        if Plant.titleWipes.isOn, new.movedAt == nil { let was = item; item = new; item.movedAt = was.movedAt; return exactly(was.parts.sorted(), item.parts.sorted()) ? [] : was.parts }
        let isNewer = isNewer(new, now: now), brings = isNewer || nextTurn
        let isSame = new.movedAt == item.movedAt && !isOld
        guard brings || isSame else { return [] }
        // The very same task again, as in nearly every round.
        if isSame, !nextTurn, unreadable == bad.union(new.unread), item == new { return [] }
        guard let mine = try? IntakeParts.flat(item), let theirs = try? IntakeParts.flat(new) else { return [] }
        let part = IntakeParts.part, badWords = bad.union(new.unread), badParts = Set(badWords.map(part)), edited = Set(editedHere.map(part)), before = unreadable, notRead = Set(unreadable.map(part))
        let have = IntakeParts.held(mine, unread: item.unread), comes = IntakeParts.held(theirs, unread: badWords), saysAll = brings && new.own != nil && !Plant.staleParts.isOn
        let mineBy = IntakeParts.groups(mine), theirsBy = IntakeParts.groups(theirs)
        var next = mineBy, changed = Set<String>(), gone = Set<String>()
        for p in IntakeParts.names(mine).union(IntakeParts.names(theirs)) where !edited.contains(p) {
            if comes.contains(p) { guard brings || !have.contains(p) || notRead.contains(p) else { continue } }
            else if badParts.contains(p) { guard !have.contains(p) else { continue } }  // its raw value is kept only where nothing better is held
            else if have.contains(p) || notRead.contains(p) {
                // A word only a later version knows is never taken away. Nor is the title.
                guard saysAll, p != "name", item.extra[p] == nil || notRead.contains(p) else { continue }
                gone.insert(p)
            }
            let g = theirsBy[p] ?? [:]
            if !exactly(g, mineBy[p] ?? [:]) { next[p] = g; if comes.contains(p) || gone.contains(p) { changed.insert(p) } }
        }
        if brings, new.own == nil { next[IntakeParts.own] = nil }
        let all = next.values.reduce(into: IntakeParts.Words()) { $0.merge($1) { _, new in new } }
        guard var made = try? IntakeParts.item(IntakeParts.nested(all)) else { return [] }
        made.movedAt = isNewer ? new.movedAt : item.movedAt
        // How a repeat runs belongs to the rule it came with.
        if gone.contains("repeats") || changed.contains("repeats") { came.remove(IntakeParts.repeatHow) }
        came.subtract(gone); came.formUnion(new.parts); came.formUnion(badParts)
        let holds = IntakeParts.held(all, unread: made.unread)
        // The same press whose part was read well before stays read.
        unreadable = unreadable.filter { !comes.contains(part($0)) && !gone.contains(part($0)) }.union(badWords.filter { !edited.contains(part($0)) && (brings || !holds.contains(part($0))) })
        item = made
        // The user moved an open task here after it was finished here: it is open again (`settle`).
        if isNewer { changed.insert(IntakeParts.press) }
        if !changed.isEmpty || before != unreadable { savedAt = max(savedAt, now) }
        return changed
    }
    /// The list brings a newer press of Move than the one held.
    func isNewer(_ new: PriorityKit.HandOffItem, now: Date) -> Bool {
        switch (new.movedAt, item.movedAt) {
        case (nil, _): false
        case (_?, nil): true
        case (let a?, let b?): Plant.oldPress.isOn ? a != b : Self.press(a, beats: b, now: now)
        }
    }
    /// The later press wins, but one from a clock more than an hour ahead loses to any that can be believed (G9).
    static func press(_ a: Date, beats b: Date, now: Date) -> Bool {
        let limit = now.addingTimeInterval(PriorityKit.clockSlack)
        return (a > limit) != (b > limit) ? a <= limit : a > b
    }
}
