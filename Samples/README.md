# Fixed sample files (kit rule 3: old and new read each other both ways)

Each file is a receipt (`omnifocus-taken.json`) as an app on that kit version writes it, with made-up tasks. Never change one; add the next
version's. Two test suites read them: the kit's (`Tests/PriorityKitTests/OldAndNewReceiptsTests.swift`: the writer still writes the 1.15 shape)
and the task manager's (`Tests/ExportsTests/OldAndNewReceiptsTests.swift`: its reader reads every one and acts on nothing it does not know).
Sample lists are in `Tests/PriorityKitTests/OldAndNewFilesTests.swift`. "planned" means the version is not released: its words may still change.
