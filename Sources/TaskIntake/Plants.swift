import Foundation

/// Planted mistakes, to prove the tests catch them. All are off unless the program starts with OFP_PLANT_INTAKE_<NAME> set. Read once.
enum Plant: String, CaseIterable {
    case saysSaved = "SAYSSAVED", emptyBook = "EMPTYBOOK", titleWipes = "TITLEWIPES", oldPress = "OLDPRESS", dropsMoved = "DROPSMOVED", noListClears = "NOLISTCLEARS"
    case keepsAll = "KEEPSALL", takesTwice = "TAKESTWICE", backAfterMove = "BACKAFTERMOVE", extrasLost = "EXTRASLOST", halfSave = "HALFSAVE", unknownLost = "UNKNOWNLOST"
    case newPartsLost = "NEWPARTSLOST", noStepNames = "NOSTEPNAMES", staleParts = "STALEPARTS", namesUndecided = "NAMESUNDECIDED", noWait = "NOWAIT"
    case asksAlways = "ASKSALWAYS", decidesInTime = "DECIDESINTIME", unsureIsYes = "UNSUREISYES", silentCounts = "SILENTCOUNTS", anyMark = "ANYMARK", partialLeaves = "PARTIALLEAVES"
    /// SDK 1.18, a repeating task that comes round again.
    case doneByID = "DONEBYID", oldListOpens = "OLDLISTOPENS", anyDateOpens = "ANYDATEOPENS", devicesDisagree = "DEVICESDISAGREE"
    /// SDK 1.19, attached files.
    case filesPromised = "FILESPROMISED", takesFilesAlways = "TAKESFILESALWAYS", oldProof = "OLDPROOF"
    /// SDK 1.19, the only copy and a press taken back.
    case onlyGoes = "ONLYGOES", editedGoes = "EDITEDGOES"
    private static let set: Set<Plant> = {
        let env = ProcessInfo.processInfo.environment
        return Set(allCases.filter { env["OFP_PLANT_INTAKE_" + $0.rawValue] != nil })
    }()
    var isOn: Bool { Self.set.contains(self) }
}
