import Foundation
// A flat copy has no PriorityKit module to import.
#if canImport(PriorityKit)
import PriorityKit
#endif

/// Optional part of the PriorityKit SDK (product ForemostTwoWay). Two-way by design. SPEC.md part 6.
/// Files stay the truth; a ping only says "read it now", so a missed ping costs a few minutes, never data.
public extension PriorityKit {
    static let handOffFormat = "omnifocus-handoff-v1", takenFormat = "omnifocus-taken-v2", pingVersion = "foremost-ping-v1"

    /// A task the task manager hands to your app to keep (SPEC H1): you take it, or give it back with a reason.
    struct HandOffItem: Codable, Equatable, Sendable {
        public var id: String, name: String, project: String, folders: [String], tags: [String], why: String, tagged: Bool
        /// H7 (SDK 1.14): the task's due date, estimate in minutes and start date, when OmniFocus has them. Use them instead of guessing.
        public var due: Date?, minutes: Int?, start: Date?
        /// H8 (SDK 1.15): the whole task, when the user moves it. The note as written, web addresses in the title or note, and the task's own OmniFocus link.
        public var note: String?, links: [String]?, omnifocus: String?
        /// H8: his flag, and 1 (first) to 5. `priorityFrom` says "title" (the {1} to {5} he typed) or "ranking".
        public var flagged: Bool?, priority: Int?, priorityFrom: String?
        /// H8: OmniFocus's repeat rule, as an iCalendar rule ("FREQ=WEEKLY"). `attachment`: a picture or file is in OmniFocus; it comes along only as H30 to H32 say.
        public var repeats: String?, attachment: Bool?
        /// H19 (SDK 1.16): how the repeat in `repeats` runs, as OmniFocus 4.7 keeps it. Each is nil when the task does not repeat or the
        /// sender did not say. `repeatFrom`: the next one is counted from the dates on the task (`dates`) or from the day it was finished
        /// (`done`). `repeatAnchor`: which date the rule moves and the others follow. `repeatCatchUp`: true skips the turns already past,
        /// false gives every missed one. Planted faults: OFP_PLANT_NOREPEATFROM, OFP_PLANT_NOREPEATANCHOR, OFP_PLANT_NOREPEATCATCHUP,
        /// OFP_PLANT_REPEATHOWALONE.
        public var repeatFrom: RepeatFrom?, repeatAnchor: RepeatAnchor?, repeatCatchUp: Bool?
        /// H20 (SDK 1.16): the tasks inside this task, each a whole item with its own parts and its own steps, in the user's order (the
        /// reader sorts by `place`, so a list its writer sorted by id still comes in order). nil when it has none. A step never moves
        /// alone: its own `movedAt` means nothing. One step that can't be read, a step named twice or a tree over 8 deep makes `steps`
        /// unread on the task itself (H16), so a parent is never answered as whole with a step missing. `place`: where this step stands
        /// among its sisters, from 0. `inOrder`: its steps are done one after the other, the next waits for the one before. `doneAt`,
        /// `droppedAt`: a step already finished or dropped, kept for the record and never shown as open. Planted faults:
        /// OFP_PLANT_NOSTEPS, OFP_PLANT_STEPSANYORDER, OFP_PLANT_HALFSTEPS, OFP_PLANT_STEPSTWICE, OFP_PLANT_NOSTEPIDS.
        public var steps: [HandOffItem]?
        public var place: Int?, inOrder: Bool?, doneAt: Date?, droppedAt: Date?
        /// Every step under this task, at any depth, by id: what a receipt must name before the task may be cleared (H20).
        public var allStepIds: [String] { (steps ?? []).flatMap { [$0.id] + $0.allStepIds } }
        static let deepest = 8
        var depth: Int { 1 + ((steps ?? []).map(\.depth).max() ?? 0) }
        public enum RepeatFrom: String, Codable, Sendable, CaseIterable { case dates, done }
        public enum RepeatAnchor: String, Codable, Sendable, CaseIterable { case start, due, planned }
        /// H8: the day he planned to do it. Its own
        /// date: never a due date, never a start date. Planted fault: OFP_PLANT_NOHANDOFFPLANNED.
        public var planned: Date?
        /// H8: when the user pressed Move. If you hold the task already with an older `at`, save these parts too and give it a new `at`.
        public var movedAt: Date?
        /// H17: the reminders he set by hand on this
        /// task, in his order; `floating`: its dates follow the time zone he is in (true) or stay at one instant (false), as OmniFocus has it;
        /// `doneWithSteps`: it finishes by itself when its last step is done. Each is sent only when OmniFocus has it, and a task that has
        /// one goes only to an app that keeps it. Planted faults: OFP_PLANT_NOREMINDERS, OFP_PLANT_NOFLOATING, OFP_PLANT_NODONEWITHSTEPS.
        public var reminders: [Reminder]?
        public var floating: Bool?
        public var doneWithSteps: Bool?
        /// H21: when the task was made in OmniFocus and when it was last changed
        /// there. Facts about the past: save them as sent, never the day it was moved, and never work a due date out from them.
        /// Planted faults: OFP_PLANT_NOADDED, OFP_PLANT_NOCHANGED.
        public var added: Date?, changed: Date?
        /// One reminder: at a time, or so many minutes from the due date (below zero is before it), never both. `repeatSeconds`: it rings
        /// again this often until he answers; left out, it rings once.
        public struct Reminder: Codable, Equatable, Sendable {
            public var at: Date?
            public var minutesFromDue: Int?
            public var repeatSeconds: Int?
            /// H25: from one of the task's dates, as OmniFocus itself gives it, when the writer does not know the unit. Show that there is one;
            /// never ring it. A task with one is not whole. Planted fault: OFP_PLANT_OFFSETWHOLE. `offsetFrom`: "due", "start" or "planned".
            public var offset: Double?, offsetFrom: String?
            /// H25: when it rings next, whether he snoozed it, and whether it follows the time zone he is in.
            public var next: Date?, snoozed: Bool?, floating: Bool?
            public var extra: [String: JSONValue] = [:]
            enum CodingKeys: String, CodingKey, CaseIterable { case at, minutesFromDue, repeatSeconds, offset, offsetFrom, next, snoozed, floating }
            public init(offset: Double, offsetFrom: String?, repeatSeconds: Int? = nil) { self.offset = offset; self.offsetFrom = offsetFrom; self.repeatSeconds = repeatSeconds }
            public func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encodeIfPresent(at, forKey: .at); try c.encodeIfPresent(minutesFromDue, forKey: .minutesFromDue); try c.encodeIfPresent(repeatSeconds, forKey: .repeatSeconds)
                try c.encodeIfPresent(offset, forKey: .offset); try c.encodeIfPresent(offsetFrom, forKey: .offsetFrom)
                try c.encodeIfPresent(next, forKey: .next); try c.encodeIfPresent(snoozed, forKey: .snoozed); try c.encodeIfPresent(floating, forKey: .floating)
                try PriorityKit.write(extra, to: encoder)
            }
            public init(at: Date, repeatSeconds: Int? = nil) { self.at = at; self.repeatSeconds = repeatSeconds }
            public init(minutesFromDue: Int, repeatSeconds: Int? = nil) { self.minutesFromDue = minutesFromDue; self.repeatSeconds = repeatSeconds }
            public init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                at = try c.decodeIfPresent(Date.self, forKey: .at)
                minutesFromDue = try c.decodeIfPresent(Int.self, forKey: .minutesFromDue)
                repeatSeconds = try c.decodeIfPresent(Int.self, forKey: .repeatSeconds)
                offset = try c.decodeIfPresent(Double.self, forKey: .offset); offsetFrom = try c.decodeIfPresent(String.self, forKey: .offsetFrom)
                next = try c.decodeIfPresent(Date.self, forKey: .next); snoozed = try c.decodeIfPresent(Bool.self, forKey: .snoozed)
                floating = try c.decodeIfPresent(Bool.self, forKey: .floating)
                extra = try PriorityKit.others(than: CodingKeys.allCases.map(\.rawValue), in: decoder)
                // One that is neither or both can't be rung as he set it: the whole word is unread (H16), never half a reminder.
                guard [at != nil, minutesFromDue != nil, offset != nil].filter({ $0 }).count == 1 else {
                    throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "a reminder is at a time or from the due date, one of the two"))
                }
            }
        }
        /// H16 (SDK 1.16), whole or not at all: the words of this item that were in the list but
        /// could not be read (a date in a form this kit does not know, a priority that is not 1 to 5, something of the wrong kind), sorted. Such
        /// a part reads as missing and the task still comes, but it is not whole: never answer its press. `Taken(item)` leaves `movedAt` out
        /// for you and names the words in your receipt, so the task stays in OmniFocus and the task manager can say why. Read here, never written
        /// in a list. A word left out or null is not unread. Planted fault: OFP_PLANT_UNREADUNSAID.
        public var unread: [String] = []
        /// H25: what is set on the task ITSELF. `due`, `start`, `planned`
        /// and `flagged` above are what counts, wherever it comes from. `own` there and a word missing in it: it comes from the project or the
        /// task around it. No `own`: the sender did not say. Planted fault: OFP_PLANT_NOOWN.
        public var own: Own?
        /// H25: why a word is missing, by word ("own.due" for one inside `own`): "unsupported" (this OmniFocus has no such field, nothing is
        /// lost), "failed" (OmniFocus could not give it) or "leftOut" (held back on purpose). A word missing here and above: OmniFocus holds
        /// nothing there. After "failed", "leftOut" or a reason not known the word is in `unread` too, so the task is not whole (H16).
        /// Planted faults: OFP_PLANT_NONOTGIVEN, OFP_PLANT_FAILEDWHOLE.
        public var notGiven: [String: String] = [:]
        /// H25: his tags with their ids and the tags they stand under, so two with one name are told apart. `tags` keeps the names.
        public var tagRefs: [TagRef]?
        public var projectId: String?
        /// H25: in the inbox, itself or by the task around it; and where an inbox task is meant to go, not yet filed there.
        public var inbox: Bool?, tentative: Place?
        /// H25: what OmniFocus works out of the task (available, blocked, next and so on), in its own word. To show, never to store as his.
        public var availability: String?
        /// H25: the repeat as OmniFocus says it, word for word. To show; `repeatFrom`, `repeatAnchor` and `repeatCatchUp` are what to run.
        public var repeatSource: [String: JSONValue]?
        /// H25: files in the task, by name and kind. The task stays in OmniFocus until each was copied and checked (H30 to H32). `linkedFiles`: addresses of files on his disk.
        public var files: [FileRef]?, linkedFiles: [String]?
        /// H23 (SDK 1.16): every word of this item that is not in a property above, as it stood in the file: a word this kit does not know
        /// yet, and the raw value of a word it could not read. Written back as it came, so a copy you save loses nothing and a newer kit
        /// reads it later. Planted faults: OFP_PLANT_NOEXTRA, OFP_PLANT_EXTRAUNWRITTEN.
        public var extra: [String: JSONValue] = [:]
        /// H23: the length as OmniFocus has it, 0 included. `minutes` is empty for 0, which is no estimate: show this one, plan with `minutes`.
        public var minutesAsSet: Int? { if let minutes { return minutes }; if case .int(let n)? = extra["minutes"] { return n }; return nil }
        /// H16: moved whole, and every part it has was read.
        public var whole: Bool { movedAt != nil && unread.isEmpty }
        enum CodingKeys: String, CodingKey, CaseIterable {
            case id, name, project, folders, tags, why, tagged, due, minutes, start, note, links, omnifocus, flagged, priority, priorityFrom, repeats, attachment, planned, movedAt
            case reminders, floating, doneWithSteps
            case repeatFrom, repeatAnchor, repeatCatchUp
            case steps, place, inOrder, doneAt, droppedAt
            case added, changed
            case own, notGiven, tagRefs, projectId, inbox, tentative, availability, repeatSource, files, linkedFiles
        }
        public init(id: String, name: String, project: String = "", folders: [String] = [], tags: [String] = [], why: String = "", tagged: Bool = false) {
            self.id = id; self.name = name; self.project = project; self.folders = folders; self.tags = tags; self.why = why; self.tagged = tagged
        }
        /// H7: with the task's due date, minutes and start (each nil when OmniFocus has none).
        public init(id: String, name: String, project: String = "", folders: [String] = [], tags: [String] = [], why: String = "", tagged: Bool = false,
                    due: Date?, minutes: Int?, start: Date?) {
            self.init(id: id, name: name, project: project, folders: folders, tags: tags, why: why, tagged: tagged)
            self.due = due; self.minutes = minutes; self.start = start
        }
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id); try PriorityKit.named(id, c)
            // H16: a word that is there and can't be read is named, never passed over in silence. Left out or null is simply missing.
            let env = ProcessInfo.processInfo.environment
            // Far deeper than the limit: stop before the reading itself runs out of room. The task above names `steps` as unread (H20). Planted fault: OFP_PLANT_DEEPREAD.
            if env["OFP_PLANT_DEEPREAD"] == nil, decoder.codingPath.filter({ $0.stringValue == CodingKeys.steps.stringValue }).count > Self.deepest + 1 {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "steps inside steps, over \(Self.deepest) deep"))
            }
            var bad: [String] = []
            func part<V: Decodable>(_ k: CodingKeys, _ kind: V.Type = V.self) -> V? {
                do { return try c.decodeIfPresent(V.self, forKey: k) } catch { bad.append(k.stringValue); return nil }
            }
            func when(_ k: CodingKeys) -> Date? { do { return try PriorityKit.dayOrTime(c, k) } catch { bad.append(k.stringValue); return nil } }
            // No name reads as an empty one: leaving the item out would tell an app that holds it that it was withdrawn. Planted fault: OFP_PLANT_NAMELESSLOST.
            name = env["OFP_PLANT_NAMELESSLOST"] == nil ? part(.name) ?? "" : try c.decode(String.self, forKey: .name)
            // The sender always writes a title, an empty one too: none at all was lost on the way (H16). Planted fault: OFP_PLANT_NONAMEWHOLE.
            if env["OFP_PLANT_NONAMEWHOLE"] == nil, !bad.contains("name"), try c.decodeIfPresent(String.self, forKey: .name) == nil { bad.append("name") }
            project = part(.project) ?? ""; folders = part(.folders) ?? []
            tags = part(.tags) ?? []; why = part(.why) ?? ""
            tagged = part(.tagged) ?? false
            // Planted fault for H7_aHandOffCarriesItsDatesAndLength: a reader that drops them.
            if env["OFP_PLANT_NOHANDOFFDATES"] == nil {
                due = when(.due); minutes = part(.minutes)
                // No task takes 0 minutes or less: that is no estimate. Planted fault: OFP_PLANT_ZEROMINUTES.
                if let m = minutes, m < 1, env["OFP_PLANT_ZEROMINUTES"] == nil { minutes = nil }
                start = when(.start)
            }
            // H8. Something of the wrong kind is left out, and the task still comes through. Planted faults: OFP_PLANT_NOHANDOFFNOTE, OFP_PLANT_NOHANDOFFLINKS, OFP_PLANT_ANYPRIORITY.
            if env["OFP_PLANT_NOHANDOFFNOTE"] == nil { note = part(.note) }
            if env["OFP_PLANT_NOHANDOFFLINKS"] == nil { links = part(.links); omnifocus = part(.omnifocus) }
            flagged = part(.flagged); priority = part(.priority)
            if let p = priority, !(1...5).contains(p), env["OFP_PLANT_ANYPRIORITY"] == nil { priority = nil; bad.append("priority") }
            priorityFrom = priority == nil ? nil : part(.priorityFrom)
            repeats = part(.repeats); attachment = part(.attachment)
            movedAt = part(.movedAt)
            if env["OFP_PLANT_NOHANDOFFPLANNED"] == nil { planned = when(.planned) }
            if env["OFP_PLANT_NOREMINDERS"] == nil { reminders = part(.reminders) }
            if env["OFP_PLANT_NOFLOATING"] == nil { floating = part(.floating) }
            if env["OFP_PLANT_NODONEWITHSTEPS"] == nil { doneWithSteps = part(.doneWithSteps) }
            if env["OFP_PLANT_NOADDED"] == nil { added = part(.added) }
            if env["OFP_PLANT_NOCHANGED"] == nil { changed = part(.changed) }
            if env["OFP_PLANT_NOOWN"] == nil { own = part(.own) }
            tagRefs = part(.tagRefs); projectId = part(.projectId); inbox = part(.inbox); tentative = part(.tentative); availability = part(.availability)
            repeatSource = part(.repeatSource); files = part(.files); linkedFiles = part(.linkedFiles)
            if env["OFP_PLANT_NONOTGIVEN"] == nil { notGiven = part(.notGiven) ?? [:] }
            if env["OFP_PLANT_FAILEDWHOLE"] == nil { bad += notGiven.filter { $0.value != Self.unsupported }.keys }
            if reminders?.contains(where: { $0.offset != nil }) == true, env["OFP_PLANT_OFFSETWHOLE"] == nil { bad.append("reminders") }
            // How a repeat runs means nothing without the repeat itself: the three words are read only beside `repeats` (H19).
            if repeats != nil || env["OFP_PLANT_REPEATHOWALONE"] != nil {
                if env["OFP_PLANT_NOREPEATFROM"] == nil { repeatFrom = part(.repeatFrom) }
                if env["OFP_PLANT_NOREPEATANCHOR"] == nil { repeatAnchor = part(.repeatAnchor) }
                if env["OFP_PLANT_NOREPEATCATCHUP"] == nil { repeatCatchUp = part(.repeatCatchUp) }
            }
            // The rule is missing, and how it runs is there: the rule was lost on the way (H19). Planted fault: OFP_PLANT_LONEREPEATWHOLE.
            else if env["OFP_PLANT_LONEREPEATWHOLE"] == nil, !bad.contains("repeats"),
                    [CodingKeys.repeatFrom, .repeatAnchor, .repeatCatchUp].contains(where: { c.contains($0) && (try? c.decodeNil(forKey: $0)) == false }) { bad.append("repeats") }
            place = part(.place); inOrder = part(.inOrder); doneAt = part(.doneAt); droppedAt = part(.droppedAt)
            if env["OFP_PLANT_NOSTEPS"] == nil, var inside: [HandOffItem] = part(.steps), !inside.isEmpty {
                // In his order, whatever order the writer listed them in; steps with no place keep the writer's order after the placed ones.
                if env["OFP_PLANT_STEPSANYORDER"] == nil {
                    inside = inside.enumerated().sorted { ($0.element.place ?? Int.max, $0.offset) < ($1.element.place ?? Int.max, $1.offset) }.map(\.element)
                }
                for i in inside.indices { inside[i].movedAt = nil }
                steps = inside
                let ids = allStepIds
                let twice = (Set(ids).count != ids.count || ids.contains(id)) && env["OFP_PLANT_STEPSTWICE"] == nil
                let half = inside.contains { !$0.unread.isEmpty } && env["OFP_PLANT_HALFSTEPS"] == nil
                if twice || half || depth > Self.deepest + 1 { bad.append("steps") }
            }
            if env["OFP_PLANT_UNREADUNSAID"] == nil { unread = Array(Set(bad)).sorted() }
            if env["OFP_PLANT_NOEXTRA"] == nil {
                let any = try decoder.container(keyedBy: AnyWord.self)
                let known = Set(CodingKeys.allCases.map(\.rawValue))
                for k in any.allKeys {
                    let raw = !known.contains(k.stringValue) || (bad.contains(k.stringValue) && !(k.stringValue == "steps" && steps != nil) && !(k.stringValue == "reminders" && reminders != nil)) || (k.stringValue == "minutes" && minutes == nil)
                        || (priority == nil && k.stringValue == "priorityFrom")
                        || (repeats == nil && ["repeatFrom", "repeatAnchor", "repeatCatchUp"].contains(k.stringValue))
                    if raw, let v = try? any.decode(JSONValue.self, forKey: k), known.contains(k.stringValue) ? v != .null : true { extra[k.stringValue] = v }
                }
            }
        }
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(id, forKey: .id); try c.encode(name, forKey: .name); try c.encode(project, forKey: .project); try c.encode(folders, forKey: .folders)
            try c.encode(tags, forKey: .tags); try c.encode(why, forKey: .why); try c.encode(tagged, forKey: .tagged)
            try c.encodeIfPresent(due, forKey: .due); try c.encodeIfPresent(minutes, forKey: .minutes); try c.encodeIfPresent(start, forKey: .start)
            try c.encodeIfPresent(note, forKey: .note); try c.encodeIfPresent(links, forKey: .links); try c.encodeIfPresent(omnifocus, forKey: .omnifocus)
            try c.encodeIfPresent(flagged, forKey: .flagged); try c.encodeIfPresent(priority, forKey: .priority); try c.encodeIfPresent(priorityFrom, forKey: .priorityFrom)
            try c.encodeIfPresent(repeats, forKey: .repeats); try c.encodeIfPresent(attachment, forKey: .attachment)
            try c.encodeIfPresent(planned, forKey: .planned); try c.encodeIfPresent(movedAt, forKey: .movedAt)
            try c.encodeIfPresent(reminders, forKey: .reminders); try c.encodeIfPresent(floating, forKey: .floating); try c.encodeIfPresent(doneWithSteps, forKey: .doneWithSteps)
            try c.encodeIfPresent(repeatFrom, forKey: .repeatFrom); try c.encodeIfPresent(repeatAnchor, forKey: .repeatAnchor); try c.encodeIfPresent(repeatCatchUp, forKey: .repeatCatchUp)
            try c.encodeIfPresent(steps, forKey: .steps); try c.encodeIfPresent(place, forKey: .place); try c.encodeIfPresent(inOrder, forKey: .inOrder)
            try c.encodeIfPresent(doneAt, forKey: .doneAt); try c.encodeIfPresent(droppedAt, forKey: .droppedAt)
            try c.encodeIfPresent(added, forKey: .added); try c.encodeIfPresent(changed, forKey: .changed)
            try c.encodeIfPresent(own, forKey: .own); if !notGiven.isEmpty { try c.encode(notGiven, forKey: .notGiven) }
            try c.encodeIfPresent(tagRefs, forKey: .tagRefs); try c.encodeIfPresent(projectId, forKey: .projectId); try c.encodeIfPresent(inbox, forKey: .inbox)
            try c.encodeIfPresent(tentative, forKey: .tentative); try c.encodeIfPresent(availability, forKey: .availability); try c.encodeIfPresent(repeatSource, forKey: .repeatSource)
            try c.encodeIfPresent(files, forKey: .files); try c.encodeIfPresent(linkedFiles, forKey: .linkedFiles)
            guard ProcessInfo.processInfo.environment["OFP_PLANT_EXTRAUNWRITTEN"] == nil else { return }
            // Last, so the raw value of a word that could not be read stands where an empty stand-in was written.
            try PriorityKit.write(extra, to: encoder)
        }
    }
    /// H9 (SDK 1.15): what an app keeps of a handed task, said in its receipt (`keeps`). the task manager moves a task only to an app that keeps
    /// everything that task has; say only what is saved and shown in your app.
    /// SDK 1.16 adds reminders, floating and doneWithSteps (H17), repeatHow (H19), steps (H20), added, changed, project and folders (H21), inbox and linkedFiles (H25). `project`
    /// covers `project` and `projectId`, and `folders` every folder in order; a date or the flag covers its word in `own`; `tags` covers `tagRefs`; `inbox` covers `tentative`. If your code switches over every case, give it a `default`.
    enum HandOffField: String, Codable, CaseIterable, Sendable { case note, links, flagged, priority, due, start, planned, minutes, repeats, tags, reminders, floating, doneWithSteps, repeatHow, steps, added, changed, project, folders, inbox, linkedFiles }
    struct HandOffList: Equatable, Sendable {
        /// When the task manager wrote it, and how many it says it holds (echo it back as `sentCount`, H3).
        public var written: Date, count: Int, items: [HandOffItem]
        /// Ids the user said are in the wrong app (H4), or filed for another app that has them now (H14): drop your copy.
        public var removed: [String]
        /// H14 (SDK 1.15): for the ids in `removed` that another app has now, that app's name, so yours can say where it went.
        public var nowIn: [String: String] = [:]
        /// SDK 1.15: when each of `removed` was marked (H4).
        public var removedAt: [String: Date] = [:]
        /// SDK 1.15: whether your copy goes. `movedAt`: the press saved with your copy (H13), nil for one never moved whole. A mark older than it, or one
        /// that only says another app has the task, never takes a task moved to you, even when every list has lost sight of the move (a folder
        /// put back to an earlier day): yours may be the only copy (H4, H14). Planted fault: OFP_PLANT_DROPSANY.
        public func drops(_ id: String, movedAt: Date?) -> Bool {
            guard removed.contains(id) else { return false }
            guard let movedAt, ProcessInfo.processInfo.environment["OFP_PLANT_DROPSANY"] == nil else { return true }
            return nowIn[id] == nil && (removedAt[id] ?? .distantPast) > movedAt
        }
        /// H10 (SDK 1.15): ids that left OmniFocus because the user moved them to your app. Your copy is now the only one: keep it, and put it in
        /// your feed once it is no longer in `items`. An id that leaves `items` and is not named here was finished or withdrawn.
        public var moved: [Moved] = []
        public struct Moved: Codable, Equatable, Sendable { public var id: String, at: Date; public init(id: String, at: Date) { self.id = id; self.at = at } }
        /// H15 (SDK 1.16): the device whose list holds the press of Move that each item here carries (`movedAt`), matched by the press's time, since
        /// two devices can each press the same task. It is the folder the list was read in. Save it with your copy, beside `movedAt`.
        public var pressedOn: [String: String] = [:]
        /// H25 (SDK 1.16): the newest list was written after a read that failed partway or covered less than usual: a task it does not name is
        /// not finished and not withdrawn. Planted fault: OFP_PLANT_PARTIALUNSAID. `source`: OmniFocus's version and what was read, to show.
        public var partial = false, source: [String: JSONValue] = [:]
        /// H15: every press of Move in hand, by task, then by the device whose list holds it ("" for a list that names no device).
        public var presses: [String: [String: Date]] = [:]
        /// H15: when each device's list in hand was written (the newest of its copies), and the devices whose the task manager writes `tookBack`.
        public var listWritten: [String: Date] = [:], saysTookBack: Set<String> = []
        /// SDK 1.19: for each task a list in hand names in `moved`, when the newest such list was written. A take-back older than it proves nothing.
        public var movedSaid: [String: Date] = [:]
        /// H15: one Wrong App mark in hand: the device whose list holds it, when, and the press it takes back (`tookBack`), if it says.
        public struct Release: Equatable, Sendable {
            public var device: String?
            public var at: Date
            public var tookBack: Date?
            /// SDK 1.19: the app that has the task now, when the mark says so (H14). Such a mark is kept here only when it names a press.
            public var nowIn: String?
            public init(device: String?, at: Date, tookBack: Date?, nowIn: String? = nil) { self.device = device; self.at = at; self.tookBack = tookBack; self.nowIn = nowIn }
        }
        public var releases: [String: [Release]] = [:]
        /// The lists name a moved task for 60 days (H10). Up to 50 days from the press a list without it means taken back; after that, nothing.
        public static let listsForget: TimeInterval = 50 * 86_400
        /// H15 (SDK 1.16): whether your copy goes, for every app the same. Only the device where Move was pressed can release that press
        ///. `device`: the
        /// `pressedOn` you saved with your copy, nil if you never knew. `sawMoved`: you have seen this task named in `moved`, in any list, ever.
        /// A copy never moved whole (`movedAt` nil) goes on any mark, as before: OmniFocus still has the task. A moved copy goes only
        /// 1. on a mark whose `tookBack` is this very press (from that device, when you know it), or
        /// 2. for a device older than 1.16, which writes no `tookBack`: when its own list is in hand, written after the press and at or after the
        ///    mark, within 50 days of the press, and no list holds the press or the move. Then it took the task back and OmniFocus has it.
        /// Device not known, its list not here, a list still holding a press, or a task once named `moved`: it stays, and the next read asks again.
        /// SDK 1.19: a task once named `moved` was cleared, and then the user took that back (Undo, Put Back): the task is open in the task
        /// manager again. So a mark that names this very press (rule 1) also takes a copy that saw `moved`, when the mark is newer than every
        /// list in hand that still names the task moved. A list that names it moved at or after the mark may be a later clear: the copy stays.
        /// A mark with no `tookBack` never takes such a copy, as before. See `releasedAt`.
        /// Planted faults: OFP_PLANT_MOVEDGOES, HELDGOES, ANYRELEASE, ANYDEVICE, SILENTGOES, NEWSENDEROLDRULE, OLDLISTSPEAKS, LISTSREMEMBER, OLDRELEASE, REFILEUNSAID.
        public func drops(_ id: String, movedAt: Date?, pressedOn device: String?, sawMoved: Bool = false) -> Bool {
            let env = ProcessInfo.processInfo.environment
            if let movedAt, sawMoved || moved.contains(where: { $0.id == id }) {
                // The reader holds a mark for a moved task out of `removed` (H4), so this is asked of the marks themselves.
                if env["OFP_PLANT_MOVEDGOES"] != nil { return drops(id, movedAt: movedAt) }
                if presses[id] != nil, env["OFP_PLANT_HELDGOES"] == nil { return false }
                return releasedAt(id, movedAt: movedAt, pressedOn: device) != nil
            }
            guard drops(id, movedAt: movedAt) else { return false }
            guard let movedAt else { return true }
            if presses[id] != nil, env["OFP_PLANT_HELDGOES"] == nil { return false }
            func same(_ t: Date) -> Bool { abs(t.timeIntervalSince(movedAt)) < 1 || env["OFP_PLANT_ANYRELEASE"] != nil }
            if (releases[id] ?? []).contains(where: { m in (m.tookBack.map(same) ?? false) && (device == nil || m.device == device || env["OFP_PLANT_ANYDEVICE"] != nil) }) { return true }
            guard let device, let wrote = listWritten[device] else { return env["OFP_PLANT_SILENTGOES"] != nil }
            if saysTookBack.contains(device), env["OFP_PLANT_NEWSENDEROLDRULE"] == nil { return false }
            let mark = removedAt[id] ?? .distantFuture
            guard wrote > movedAt, wrote >= mark || env["OFP_PLANT_OLDLISTSPEAKS"] != nil else { return false }
            return wrote.timeIntervalSince(movedAt) < Self.listsForget || env["OFP_PLANT_LISTSREMEMBER"] != nil
        }
        /// SDK 1.19 (H15): when the device that pressed took this very press back, for a task some list named `moved`; nil when it did not, or
        /// when a list in hand names the task moved at or after that mark. `device`: the `pressedOn` saved with the copy; not known, any
        /// device's mark for this press counts, as in rule 1. Whole seconds, as the files are.
        public func releasedAt(_ id: String, movedAt: Date, pressedOn device: String?) -> Date? { released(id, movedAt: movedAt, pressedOn: device)?.at }
        /// The mark behind `releasedAt`: the newest one, with the app that has the task now when it was filed for another (`nowIn`).
        public func released(_ id: String, movedAt: Date, pressedOn device: String?) -> Release? {
            let env = ProcessInfo.processInfo.environment
            func same(_ t: Date) -> Bool { abs(t.timeIntervalSince(movedAt)) < 1 || env["OFP_PLANT_ANYRELEASE"] != nil }
            let marks = (releases[id] ?? []).filter { m in (m.tookBack.map(same) ?? false) && m.at >= movedAt && (device == nil || m.device == device || env["OFP_PLANT_ANYDEVICE"] != nil) }
            guard let newest = marks.max(by: { ($0.at, $0.nowIn ?? "") < ($1.at, $1.nowIn ?? "") }) else { return nil }
            let named = ([movedSaid[id]] + moved.filter { $0.id == id }.map { Optional($0.at) }).compactMap { $0 }.max()
            if let named, named >= newest.at, env["OFP_PLANT_OLDRELEASE"] == nil { return nil }
            return newest
        }
    }
    /// One task your app took (H2).
    struct Taken: Equatable, Sendable {
        public var id: String, at: Date
        /// SDK 1.13.0: true once your app has finished the task, so the task manager can show it done (HandOff status). Defaults to false,
        /// the only value 1.12.2 and earlier could write.
        public var done: Bool
        /// SDK 1.15 (H12): the item in your app, by your own address ("yourapp://item/3"), the same as `link` on its row in your feed, so ICG
        /// Foremost knows the two are one task whatever it is called. An address of any other kind is left out.
        public var link: URL?
        /// SDK 1.15 (H13): the `movedAt` of the whole task you have saved, kept with your copy, so the task manager knows which press of Move this
        /// answers. Never one read from the list just now: your copy may be from before that press, with only the title.
        public var movedAt: Date?
        /// SDK 1.16 (H16): the words of the item that could not be read (`HandOffItem.unread`), so the task manager can say why the task stays.
        public var unread: [String] = []
        /// SDK 1.16 (H20): the id of every step you saved with this task, at any depth. `Taken(item)` names every step of the item you
        /// pass, so pass the item you saved. the task manager clears a task only when each step it sent is named here.
        public var steps: [String] = []
        /// SDK 1.19 (H32): the attached files that were checked in your folder.
        public internal(set) var files: [CheckedFile] = []
        public init(id: String, at: Date, done: Bool = false) { self.id = id; self.at = at; self.done = done }
        /// SDK 1.15: with the item's own address (H12) and the press it answers (H13). The first form is kept as it was, so 1.14 code compiles unchanged.
        public init(id: String, at: Date, done: Bool = false, link: URL?, movedAt: Date? = nil) { self.id = id; self.at = at; self.done = done; self.link = link; self.movedAt = movedAt }
        /// SDK 1.15: for an item you saved just now, whole. It answers that item's press (H13), and `at` is never older than its `movedAt`, so a move counts even when this device's clock is
        /// behind the one where Move was pressed (H10). Planted fault: OFP_PLANT_SLOWCLOCK.
        public init(_ item: HandOffItem, at: Date = .now, done: Bool = false, link: URL? = nil) {
            // H16: a task with a part that could not be read is not whole, so its press is not answered. Planted fault: OFP_PLANT_HALFWHOLE.
            let env = ProcessInfo.processInfo.environment
            self.init(id: item.id, at: env["OFP_PLANT_SLOWCLOCK"] == nil ? max(at, item.movedAt ?? at) : at, done: done, link: link,
                      movedAt: item.unread.isEmpty || env["OFP_PLANT_HALFWHOLE"] != nil ? item.movedAt : nil)
            unread = item.unread
            if env["OFP_PLANT_NOSTEPIDS"] == nil { steps = item.allStepIds }
            // H32: it has files, or a task inside it has, and nothing proves they are here: the task is not whole yet. Planted fault: OFP_PLANT_FILESUNPROVEN.
            if item.files?.isEmpty == false || item.stepWithFiles != nil, env["OFP_PLANT_FILESUNPROVEN"] == nil { movedAt = nil; unread = Set(unread + ["files"]).sorted() }
        }
        /// SDK 1.19 (H32): with the proof from `copyFiles` or `checkFiles`. Proof of another task, press or set of files counts for nothing.
        public init(_ item: HandOffItem, files proof: FilesChecked, at: Date = .now, done: Bool = false, link: URL? = nil) {
            self.init(item, at: at, done: done, link: link)
            guard proof.proves(item) || ProcessInfo.processInfo.environment["OFP_PLANT_ANYPROOF"] != nil else { return }
            files = proof.files; unread = item.unread; movedAt = item.unread.isEmpty ? item.movedAt : nil
        }
    }
    /// One task your app gives back or refuses, with why (H5).
    struct GivenBack: Equatable, Sendable {
        public var id: String, at: Date, why: String
        public init(id: String, at: Date, why: String) { self.id = id; self.at = at; self.why = why }
    }

    /// An id of blanks names nothing, like a missing one (H8): writeTaken would refuse the whole receipt for it. Planted fault: OFP_PLANT_BLANKID.
    internal static func named<K: CodingKey>(_ id: String, _ c: KeyedDecodingContainer<K>) throws {
        guard id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, ProcessInfo.processInfo.environment["OFP_PLANT_BLANKID"] == nil else { return }
        throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "a blank id (H8)"))
    }
    /// The newest "For <App>.json" under <shared folder>/Task Manager/ (or straight in a picked folder), with the same limits as readDone (G4).
    /// nil says nothing about any task: drop nothing, keep what you hold, read again later (H10). It is nil too when any device's list that could
    /// matter is there but can't be read now (half written, empty, not downloaded): it may be the newest, or name a task moved to you.
    /// One not changed for 60 days no longer holds the others up. Planted fault: OFP_PLANT_HALFLIST.
    static func readHandOff(app: String, macs: URL, isLocal: @escaping @Sendable (URL) -> Bool = PriorityKit.isLocal, seconds: Double = 10) -> HandOffList? {
        limited(seconds) { scanHandOff(app: app, macs: macs, isLocal: isLocal).list }.flatMap { $0 }
    }
    /// The reader behind `readHandOff` and `handOffState`: the list, or which file holds the answer back and why.
    internal static func scanHandOff(app: String, macs: URL, isLocal: (URL) -> Bool) -> (list: HandOffList?, held: (file: URL, why: HandOffState.Why)?, found: Bool) {
        do {
            struct Removed: Decodable {
                var id: String, at: Date?, nowIn: String?, tookBack: Date?
                enum CodingKeys: String, CodingKey { case id, at, nowIn, tookBack }
                init(from decoder: Decoder) throws { let c = try decoder.container(keyedBy: CodingKeys.self); id = try c.decode(String.self, forKey: .id); try PriorityKit.named(id, c); at = try? c.decodeIfPresent(Date.self, forKey: .at)
                    tookBack = try? c.decodeIfPresent(Date.self, forKey: .tookBack)
                    nowIn = (try? c.decodeIfPresent(String.self, forKey: .nowIn)).flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } }
            }
            // A mark with no id names nothing and is passed over; a move or an item with no id could be any task, so that list can't be trusted (H8).
            struct Mark: Decodable { var it: Removed?; init(from decoder: Decoder) throws { it = try? Removed(from: decoder); if it == nil, ProcessInfo.processInfo.environment["OFP_PLANT_ONEBADMARK"] != nil { throw CocoaError(.coderInvalidValue) } } }
            // The writer's kit version, read loosely: a word of the wrong kind there never makes the list unreadable.
            struct Loose: Decodable { var s: String?; init(from decoder: Decoder) throws { s = try? decoder.singleValueContainer().decode(String.self) } }
            // Anything there but a plain false counts as partial: when in doubt, a missing task means nothing.
            struct LooseYes: Decodable { var yes: Bool; init(from decoder: Decoder) throws { yes = (try? decoder.singleValueContainer().decode(Bool.self)) ?? true } }
            struct File: Decodable { var format: String; var app: String; var written: Date; var count: Int?; var items: [HandOffItem]?; var removed: [Mark]?; var moved: [Removed]?; var kit: Loose?; var partial: LooseYes?; var source: [String: JSONValue]?
                var marks: [Removed] { (removed ?? []).compactMap(\.it) } }
            struct Kind: Decodable { var format: String; var app: String }
            let d = PriorityKit.decoder()
            let fm = FileManager.default
            let files = PriorityKit.copies(of: "For \(app).json", macs: macs)
            var best: (File, URL)?, unread: Date?, held: (file: URL, why: HandOffState.Why)?
            func hold(_ f: URL, _ why: HandOffState.Why) { let at = changed(f); if held == nil || at > unread ?? .distantPast { held = (f, why) }; unread = max(unread ?? .distantPast, at) }
            let env = ProcessInfo.processInfo.environment, now = Date()
            func changed(_ f: URL) -> Date {
                let v = try? f.resourceValues(forKeys: [.contentModificationDateKey, .attributeModificationDateKey])
                return PriorityKit.lastChange(v?.contentModificationDate, here: v?.attributeModificationDate, now: now)
            }
            // From every device's list, not only the newest: one that never heard of the move may have written last (H10). Planted fault: OFP_PLANT_MOVEDNEWEST.
            var moved: [String: Date] = [:]
            var movedSaid: [String: Date] = [:]
            // The same for Wrong App (H4): each device keeps its own marks, so a newer list from another still offers the task (Device2 for Sample App,
            // Dec 28 2026). 30 days, so a retired device's old list doesn't hold a mark for good. Planted faults: OFP_PLANT_REMOVEDNEWEST, OFP_PLANT_REMOVEDFOREVER.
            var wrong: [String: Date] = [:]
            // Filed for another app that has it now (H14), and the whole tasks he pressed Move for, by every device's list (H4).
            var refiled: [String: (at: Date, app: String)] = [:], pressed: [String: HandOffItem] = [:], from: [String: (Date, URL)] = [:]
            // SDK 1.16, break tests 7 and 8: the later press; one from a clock over an hour ahead only when there is no other (G9); for one press in two lists, the
            // newer list, never the first folder found. Planted faults: OFP_PLANT_FIRSTFOLDER, OFP_PLANT_FASTPRESS.
            func later(_ i: HandOffItem, _ list: (Date, URL)) -> Bool {
                guard let at = i.movedAt else { return false }
                guard let old = pressed[i.id]?.movedAt, let its = from[i.id] else { return true }
                let limit = now.addingTimeInterval(PriorityKit.clockSlack)
                if (at > limit) != (old > limit), env["OFP_PLANT_FASTPRESS"] == nil { return old > limit }
                if at != old { return at > old }
                return env["OFP_PLANT_FIRSTFOLDER"] == nil && PriorityKit.believed((written: list.0, url: list.1), over: (written: its.0, url: its.1), now: now)
            }
            // H15: who pressed, who wrote when, and every Wrong App mark with the device that holds it.
            var presses: [String: [String: Date]] = [:], listWritten: [String: Date] = [:], saysTookBack: Set<String> = [], releases: [String: [HandOffList.Release]] = [:]
            let top = macs.standardizedFileURL.pathComponents
            let forever = ProcessInfo.processInfo.environment["OFP_PLANT_REMOVEDFOREVER"] != nil
            for f in files {
                guard isLocal(f) else {
                    // Not here yet: ask for it, and wait for it.
                    try? fm.startDownloadingUbiquitousItem(at: f)
                    hold(f, .downloading); continue
                }
                let data = try? Data(contentsOf: f)
                // Another app's list, or another kind of file, is not ours. A newer hand-off format is ours and can't be read.
                if let k = data.flatMap({ try? d.decode(Kind.self, from: $0) }), k.app != app || (k.format != handOffFormat && !k.format.hasPrefix("omnifocus-handoff-")) { continue }
                // No `items` at all is not an empty list: every task would read as withdrawn. Planted fault: OFP_PLANT_NOITEMS.
                guard let file = data.flatMap({ try? d.decode(File.self, from: $0) }), file.format == handOffFormat, file.items != nil || env["OFP_PLANT_NOITEMS"] != nil else {
                    if env["OFP_PLANT_HALFLIST"] == nil { hold(f, data == nil ? .noAccess : newerFormat(data) ? .newerFormat : .cutShort) }
                    continue
                }
                if let why = short(file.items ?? [], count: file.count) { hold(f, why); continue }
                // H15: the device is the folder the list was read in, never a word in the file. A list straight in the shared folder names none.
                let deep = f.standardizedFileURL.pathComponents, device: String? = deep.count >= top.count + 3 ? deep[top.count] : nil
                if let device {
                    listWritten[device] = max(listWritten[device] ?? file.written, file.written)
                    if PriorityKit.kitAtLeast(file.kit?.s, 1, 16) { saysTookBack.insert(device) }
                }
                // A move with an odd time still names your only copy: the list's own time stands in.
                for m in file.moved ?? [] { let at = m.at ?? file.written; moved[m.id] = max(moved[m.id] ?? .distantPast, at) }
                for m in file.moved ?? [] { movedSaid[m.id] = max(movedSaid[m.id] ?? file.written, file.written) }
                // A mark from a clock more than an hour ahead is not believed (G9).
                for r in file.marks {
                    let at = r.at ?? file.written
                    guard at < now.addingTimeInterval(PriorityKit.clockSlack), forever || now.timeIntervalSince(at) < 30 * 86_400 else { continue }
                    if let to = r.nowIn {
                        if at > refiled[r.id]?.at ?? .distantPast { refiled[r.id] = (at, to) }
                        // SDK 1.19: filed for another app, and this device names the press it took back (the task is open there again): a
                        // release like any other. Without a press named it stays what H14 says, worked out and never a release.
                        if r.tookBack != nil, env["OFP_PLANT_REFILEUNSAID"] == nil { releases[r.id, default: []].append(.init(device: device, at: at, tookBack: r.tookBack, nowIn: to)) }
                    } else {
                        wrong[r.id] = max(wrong[r.id] ?? .distantPast, at)
                        releases[r.id, default: []].append(.init(device: device, at: at, tookBack: r.tookBack))
                    }
                }
                for i in file.items ?? [] {
                    guard let at = i.movedAt else { continue }
                    presses[i.id, default: [:]][device ?? ""] = max(presses[i.id]?[device ?? ""] ?? at, at)
                    if later(i, (file.written, f)) { pressed[i.id] = i; from[i.id] = (file.written, f) }
                }
                if best.map({ PriorityKit.believed((file.written, f), over: ($0.0.written, $0.1), now: now) }) ?? true { best = (file, f) }
            }
            // Planted fault: OFP_PLANT_OLDCLOUD waits only for one newer than the best.
            if let u = unread, let b = best, u > b.0.written || (u > now.addingTimeInterval(-60 * 86_400) && env["OFP_PLANT_OLDCLOUD"] == nil) { return (nil, held, true) }
            if ProcessInfo.processInfo.environment["OFP_PLANT_MOVEDNEWEST"] != nil { moved = Dictionary((best?.0.moved ?? []).map { ($0.id, $0.at ?? .distantPast) }, uniquingKeysWith: { a, _ in a }) }
            let all = ProcessInfo.processInfo.environment["OFP_PLANT_NOMOVEDLIST"] == nil ? moved.sorted { $0.key < $1.key }.map { HandOffList.Moved(id: $0.key, at: $0.value) } : []
            let list: HandOffList? = best.map {
                // The newest list's own marks stand however old, but no mark takes a moved task: yours may be the only copy (H4, H10; Device2's random
                // orders, Dec 29 2026). A device that sends a task whole speaks for it until it takes that back, clears it, or 30 days pass: until then
                // it may be clearing it this minute, so a mark from another device waits for it, and the whole task is read from its list, whatever the
                // newest list knows. `count` stays the newest list's own, to echo as it is (H3). Planted faults: OFP_PLANT_REMOVEDMOVED,
                // OFP_PLANT_OWNMARK (the list's own mark takes a moved task), OFP_PLANT_OLDMARK (the press is looked for only in the newest list),
                // OFP_PLANT_LISTEDTWICE (a task twice, or marked and still offered).
                let written = $0.0.written, here = $0.0.items ?? [], marks = $0.0.marks, offered = Set(here.map(\.id))
                var sent: [String: Date] = env["OFP_PLANT_OLDMARK"] == nil ? pressed.compactMapValues(\.movedAt) : [:]
                if env["OFP_PLANT_OLDMARK"] != nil { for i in here { if let at = i.movedAt { sent[i.id] = at } } }
                func kept(_ id: String, _ at: Date) -> Bool {
                    env["OFP_PLANT_REMOVEDMOVED"] == nil && (moved[id] != nil || (sent[id].map { $0 >= at || now.timeIntervalSince($0) < 30 * 86_400 } ?? false))
                }
                // H14: that another app has it is worked out, not pressed, so it never takes a task he pressed Move for, nor one a later list offers
                // you again. Planted faults: OFP_PLANT_REFILEWINS, OFP_PLANT_REFILESTAYS.
                func stays(_ id: String, _ at: Date) -> Bool {
                    (env["OFP_PLANT_REFILEWINS"] == nil && (moved[id] != nil || sent[id] != nil)) || (offered.contains(id) && at < written && env["OFP_PLANT_REFILESTAYS"] == nil)
                }
                let own = marks.filter { m in m.nowIn != nil ? !stays(m.id, m.at ?? written) : env["OFP_PLANT_OWNMARK"] != nil || !kept(m.id, m.at ?? written) }.map(\.id)
                let newestOnly = env["OFP_PLANT_REMOVEDNEWEST"] != nil
                let gone = newestOnly ? [] : Set(wrong.filter { !kept($0.key, $0.value) }.keys).union(refiled.filter { !stays($0.key, $0.value.at) }.keys).subtracting(own).sorted()
                var seen = Set(own + gone); if env["OFP_PLANT_LISTEDTWICE"] != nil { seen = [] }
                let whole = env["OFP_PLANT_OLDMARK"] != nil ? [:] : pressed.filter { moved[$0.key] == nil && now.timeIntervalSince($0.value.movedAt ?? .distantPast) < 30 * 86_400 }
                let back = whole.values.filter { !offered.contains($0.id) }.sorted { $0.id < $1.id }
                let items = (here.map { whole[$0.id] ?? $0 } + back).filter { env["OFP_PLANT_LISTEDTWICE"] != nil ? !gone.contains($0.id) : seen.insert($0.id).inserted }
                let out = Set(own + gone), names = Dictionary(marks.compactMap { m in m.nowIn.map { (m.id, $0) } }, uniquingKeysWith: { a, _ in a }).merging(refiled.mapValues(\.app)) { a, _ in a }
                let when = Dictionary(marks.map { ($0.id, $0.at ?? written) }, uniquingKeysWith: max).merging(wrong, uniquingKeysWith: max).merging(refiled.mapValues(\.at)) { a, _ in a }
                // H15: the device whose press each item carries, by the press's time. Planted fault: OFP_PLANT_PRESSEDONANY (any device that pressed).
                var on: [String: String] = [:]
                for i in items {
                    guard let at = i.movedAt, let by = presses[i.id]?.filter({ !$0.key.isEmpty }) else { continue }
                    on[i.id] = (env["OFP_PLANT_PRESSEDONANY"] == nil ? by.filter { abs($0.value.timeIntervalSince(at)) < 1 } : by).keys.sorted().first
                }
                var out1 = HandOffList(written: written, count: $0.0.count ?? here.count, items: items, removed: own + gone,
                                   nowIn: names.filter { out.contains($0.key) && wrong[$0.key] == nil }, removedAt: when.filter { out.contains($0.key) }, moved: all,
                                   pressedOn: on, presses: presses, listWritten: listWritten, saysTookBack: saysTookBack, releases: releases)
                if env["OFP_PLANT_PARTIALUNSAID"] == nil { out1.partial = $0.0.partial?.yes ?? false }
                out1.source = $0.0.source ?? [:]
                out1.movedSaid = movedSaid
                return out1
            }
            return (list, held, !files.isEmpty)
        }
    }

    /// H18 (SDK 1.16): a stamp of every copy of your list as it is on disk now, made from the bytes. If you skip reading when nothing
    /// changed, compare this, never a file's modified time alone: two lists written in one second have one time and different words
    ///. A copy that is not on this device yet is stamped
    /// by its time, so the stamp changes again when it arrives. Planted fault: OFP_PLANT_STAMPBYTIME.
    static func handOffStamp(app: String, macs: URL, isLocal: (URL) -> Bool = PriorityKit.isLocal) -> String {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ bytes: [UInt8]) { for b in bytes { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01b3 } }
        let byTime = ProcessInfo.processInfo.environment["OFP_PLANT_STAMPBYTIME"] != nil
        for f in PriorityKit.copies(of: "For \(app).json", macs: macs).sorted(by: { $0.path < $1.path }) {
            mix(Array(f.path.utf8)); mix([0])
            if !byTime, isLocal(f), let d = try? Data(contentsOf: f) { mix([1]); mix(Array(d)) } else {
                let t = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0
                mix([2]); mix(Array(String(Int(t)).utf8))
            }
            mix([255])
        }
        return String(h, radix: 16)
    }

    /// True for a writer's kit version of at least this ("1.16.0", "2.0"); anything else, or none, is older.
    static func kitAtLeast(_ s: String?, _ major: Int, _ minor: Int) -> Bool {
        let n = (s ?? "").split(separator: ".").prefix(2).compactMap { Int($0) }
        return n.count == 2 && (n[0] > major || (n[0] == major && n[1] >= minor))
    }

    /// Your receipt, "omnifocus-taken.json" in your app's folder (H2, H3): what you took, what you give back and what you refused, and the
    /// count you read, so both sides can match. Written whole, in place, never over a missing folder.
    /// saved (H11): every task in `taken` is on disk now, and stays in your app when it leaves the list as moved. Planted fault: OFP_PLANT_NOSAVED.
    /// `at` in `taken` is written in whole seconds, rounded up, so it is never older than the `movedAt` it answers (H10). An id both taken and given back,
    /// or refused, is written only as given back: you don't hold it. Planted faults: OFP_PLANT_ATCUT, OFP_PLANT_TAKENANDBACK.
    /// undecided, notHeld (H33): how many tasks of the list are not in `taken` because the user has not decided, or your own file does not hold them now.
    /// takesFiles (H34): true only when your app copies attached files and proves them (`copyFiles`, `Taken(item, files:)`).
    static func writeTaken(app: String, taken: [Taken], givenBack: [GivenBack] = [], refused: [GivenBack] = [], sentCount: Int?, keeps: [HandOffField]? = nil, saved: Bool = false,
                           undecided: Int? = nil, notHeld: Int? = nil, takesFiles: Bool = false, to folder: URL, seconds: Double = 10) throws {
        struct Entry: Encodable { var id: String; var at: Date; var done: Bool; var link: String?; var movedAt: Date?; var unread: [String]?; var steps: [String]?; var files: [CheckedFile]? }
        struct Back: Encodable { var id: String; var at: Date; var why: String }
        struct File: Encodable { var format: String; var app: String; var taken: [Entry]; var sentCount: Int?; var sentBack: [Back]; var refused: [Back]; var keeps: [String]?; var saved: Bool?; var undecided: Int?; var notHeld: Int?; var takesFiles: Bool? }
        try safeName(app)
        // H6: ten apps wrote this beside their feed, in <shared folder>/, where the task manager never reads it and
        // every app's receipt overwrote the others'. the task manager reads it only in <shared folder>/<App>/, so any other folder is refused.
        if folder.standardizedFileURL.lastPathComponent != app, ProcessInfo.processInfo.environment["OFP_PLANT_ANYFOLDER"] == nil {
            throw KitError.invalid(["H6: write the receipt in your app's own folder, <shared folder>/\(app)/, not \(folder.path); nothing reads it there"])
        }
        var ids = Set<String>(), bad: [String] = []
        for t in taken where !ids.insert(t.id).inserted { bad.append("H2: \(t.id) taken twice") }
        if (taken.map(\.id) + givenBack.map(\.id) + refused.map(\.id)).contains(where: { $0.trimmingCharacters(in: .whitespaces).isEmpty }) { bad.append("H2: an entry has no id") }
        for g in givenBack + refused where g.why.trimmingCharacters(in: .whitespaces).isEmpty { bad.append("H5: \(g.id) needs a reason") }
        if let n = sentCount, n < 0 { bad.append("H3: sentCount must not be below 0") }
        if (undecided ?? 0) < 0 || (notHeld ?? 0) < 0 { bad.append("H33: undecided and notHeld must not be below 0") }
        guard bad.isEmpty else { throw KitError.invalid(bad) }
        let env = ProcessInfo.processInfo.environment, back = env["OFP_PLANT_TAKENANDBACK"] == nil ? Set((givenBack + refused).map(\.id)) : []
        // Less than a thousandth over is a whole second a Double could not hold exactly.
        func up(_ d: Date) -> Date { env["OFP_PLANT_ATCUT"] == nil ? Date(timeIntervalSince1970: (d.timeIntervalSince1970 - 0.001).rounded(.up)) : d }
        // Only an app's own address (H12). Planted fault: OFP_PLANT_ANYTAKENLINK.
        func own(_ u: URL) -> String? {
            guard let s = u.scheme?.lowercased(), u.host != nil else { return nil }
            return ["http", "https", "file", "javascript", "data", "ftp", "smb", "afp"].contains(s) && env["OFP_PLANT_ANYTAKENLINK"] == nil ? nil : u.absoluteString
        }
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try e.encode(File(format: takenFormat, app: app, taken: taken.filter { !back.contains($0.id) }.map { Entry(id: $0.id, at: up($0.at), done: $0.done, link: $0.link.flatMap(own),
                                         // H13: the press this copy answers, as it was read. Planted fault: OFP_PLANT_NOPRESS.
                                         movedAt: env["OFP_PLANT_NOPRESS"] == nil ? $0.movedAt.map { Date(timeIntervalSince1970: $0.timeIntervalSince1970.rounded()) } : nil,
                                         unread: $0.unread.isEmpty ? nil : $0.unread, steps: $0.steps.isEmpty ? nil : $0.steps, files: $0.files.isEmpty ? nil : $0.files) }, sentCount: sentCount,
                                     sentBack: givenBack.map { Back(id: $0.id, at: $0.at, why: $0.why) }, refused: refused.map { Back(id: $0.id, at: $0.at, why: $0.why) },
                                     keeps: keeps.map { Set($0).map(\.rawValue).sorted() },
                                     saved: saved && ProcessInfo.processInfo.environment["OFP_PLANT_NOSAVED"] == nil ? true : nil, undecided: undecided, notHeld: notHeld, takesFiles: takesFiles ? true : nil))
        let file = folder.appendingPathComponent("omnifocus-taken.json")
        let result: Result<Void, Error>? = limited(seconds, on: queue(for: file)) {
            Result {
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else { throw KitError.noFolder(folder.path) }
                try PriorityKit.replace(file, with: data)
            }
        }
        guard let result else { throw KitError.timedOut(folder.path) }
        try result.get()
    }

    // MARK: pings (P1 to P3): "read it now", with no data, across apps and the sandbox (Darwin notifications, no permission needed).

    enum Ping: Equatable, Sendable {
        /// Your app → the task manager: your feed, receipt or calendar requests changed.
        case appChanged(String)
        /// the task manager → your app: your Done file or hand-off list changed.
        case foremostChanged(String)
        public var name: String {
            switch self {
            case .appChanged(let app): return "com.icgforemost.app-changed." + PriorityKit.pingSafe(app)
            case .foremostChanged(let app): return "com.icgforemost.foremost-changed." + PriorityKit.pingSafe(app)
            }
        }
    }
    /// Letters and digits only, so every app spells the same name the same way ("Sample App" → "SampleApp").
    /// A name with none of those gets 16 characters worked out from it, so two such apps never share one (1.15.0). Planted fault: OFP_PLANT_EMPTYPING.
    static func pingSafe(_ app: String) -> String {
        let plain = String(app.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }.map(Character.init))
        guard plain.isEmpty, ProcessInfo.processInfo.environment["OFP_PLANT_EMPTYPING"] == nil else { return plain }
        return String(PriorityKit.checksum(ids: [app]).prefix(16))
    }

    /// Call after writing your feed, receipt or calendar requests (P1).
    static func ping(_ p: Ping) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(p.name as CFString), nil, nil, true)
    }
    /// Calls `handler` (on the main queue) each time `p` is posted by any app, until the returned token is released (P2).
    /// Also read on launch and every 20 minutes anyway (P3): a ping can be missed while your app is closed.
    /// The callback never touches the Listener itself, only a number looked up under a lock, so a Listener freed while a ping is
    /// arriving can't be used after it is gone.
    final class Listener: @unchecked Sendable {
        public let name: String
        let key: Int
        nonisolated(unsafe) static var handlers: [Int: @Sendable () -> Void] = [:]
        nonisolated(unsafe) static var next = 1
        static let lock = NSLock()
        init(_ name: String, _ handler: @escaping @Sendable () -> Void) {
            self.name = name
            key = Self.lock.withLock { let k = Self.next; Self.next += 1; Self.handlers[k] = handler; return k }
            CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), UnsafeRawPointer(bitPattern: key), { _, observer, _, _, _ in
                guard let observer else { return }
                let k = Int(bitPattern: observer)
                guard let h = Listener.lock.withLock({ Listener.handlers[k] }) else { return }
                DispatchQueue.main.async { h() }
            }, name as CFString, nil, .deliverImmediately)
        }
        deinit {
            CFNotificationCenterRemoveObserver(CFNotificationCenterGetDarwinNotifyCenter(), UnsafeRawPointer(bitPattern: key), CFNotificationName(name as CFString), nil)
            _ = Self.lock.withLock { Self.handlers.removeValue(forKey: key) }
        }
    }
    /// Hears a ping until the Listener is released (P2).
    static func listen(_ p: Ping, _ handler: @escaping @Sendable () -> Void) -> Listener { Listener(p.name, handler) }
}
