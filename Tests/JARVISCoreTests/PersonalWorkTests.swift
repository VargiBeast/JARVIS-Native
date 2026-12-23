import Foundation
import Testing
import JARVISCore
import JARVISServices

@Test func personalCommandsBoundIntentAndPreserveText() {
    #expect(PersonalWorkIntent.parse("Jarvis, remember that I prefer Notes") == .remember("I prefer Notes"))
    #expect(PersonalWorkIntent.parse("save routine work: open Calendar then open Notes") == .saveRoutine("work", " open Calendar then open Notes"))
    #expect(PersonalWorkIntent.parse("remind me in 15 minutes to Check the Mac") == .reminder(900, "Check the Mac"))
    #expect(PersonalWorkIntent.parse("remind me in 9999 days to test") == nil)
    #expect(PersonalWorkIntent.parse("prepare everything for my meeting tomorrow") == .meetingBrief)
    #expect(PersonalWorkIntent.parse("find that email I received yesterday and draft a response") != nil)
    #expect(PersonalWorkIntent.parse("watch this task") == .watchCurrent)
    #expect(PersonalWorkIntent.parse("send my email") == nil)
}

@Test func routineRevalidatesEveryClauseBeforeExecution() {
    #expect(WorkRoutine(name: "Work", command: "open Calendar then open Notes")?.name == "work")
    #expect(WorkRoutine(name: "work", command: "open Calendar then send an email") == nil)
    #expect(WorkRoutine(name: "../../work", command: "open Calendar then open Notes") == nil)
    #expect(WorkRoutine(name: "work", command: "open Terminal then execute a script") == nil)
    #expect(DesktopGoalPlan.directSequence("open google then open Notes")?.steps.count == 2)
    #expect(DesktopGoalPlan.directSequence("open google then delete files") == nil)
}

@Test func persistentTaskPolicyKeepsReadyAndCancelledStates() throws {
    let now = Date(timeIntervalSince1970: 4000)
    var reminder = PersonalJob(kind: .reminder, title: "Check mail", due: now.addingTimeInterval(60), now: now)
    reminder.evaluate(now: now, fileExists: true)
    #expect(reminder.state == .pending)
    reminder.evaluate(now: now.addingTimeInterval(60), fileExists: false)
    #expect(reminder.state == .ready)
    let restored = try JSONDecoder().decode(PersonalJob.self, from: JSONEncoder().encode(reminder))
    #expect(restored == reminder)
    reminder.state = .cancelled
    reminder.evaluate(now: now.addingTimeInterval(90), fileExists: true)
    #expect(reminder.state == .cancelled)
    var watch = PersonalJob(kind: .download, title: "report.pdf", due: now.addingTimeInterval(600), now: now)
    watch.evaluate(now: now.addingTimeInterval(10), fileExists: true)
    #expect(watch.state == .ready)
    #expect(!PersonalJob.safeFilename("../report.pdf"))
    #expect(!PersonalJob.safeFilename("/tmp/private.txt"))
    #expect(!PersonalJob.safeFilename(".hidden"))
}

@Test func priorityMailRequiresActualLabelUnreadAndFreshness() {
    let now = Date(timeIntervalSince1970: 100_000)
    let current = WorkspaceRow(id: "a", title: "Plan", subtitle: "Alex", detail: "body", unread: true, date: now, important: true)
    let read = WorkspaceRow(id: "b", title: "Plan", subtitle: "Alex", detail: "body", date: now, important: true)
    let old = WorkspaceRow(id: "c", title: "Plan", subtitle: "Alex", detail: "body", unread: true, date: now.addingTimeInterval(-90000), important: true)
    let normal = WorkspaceRow(id: "d", title: "Plan", subtitle: "Alex", detail: "body", unread: true, date: now)
    #expect(PersonalMailPolicy.priority([current,read,old,normal], now: now) == [current])
    #expect(PersonalMailPolicy.matching([current], query: "the email from Alex", now: now) == [current])
    #expect(PersonalMailPolicy.matching([current,read], query: "the email from Alex", now: now).count == 2)
}

@Test func downloadsPreviewMovesOnlyUnchangedRegularFilesAndNeverOverwrites() async throws {
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: folder) }
    let pdf = folder.appendingPathComponent("report.pdf")
    let image = folder.appendingPathComponent("photo.png")
    try Data("original".utf8).write(to: pdf)
    try Data("image".utf8).write(to: image)
    try Data("installer".utf8).write(to: folder.appendingPathComponent("app.dmg"))
    try fm.createSymbolicLink(at: folder.appendingPathComponent("shortcut.pdf"), withDestinationURL: pdf)
    let plan = try await PersonalDownloads.preview(folder: folder)
    #expect(plan.items.map(\.name) == ["photo.png", "report.pdf"])
    let photoExists = try await PersonalDownloads.containsFile(folder: folder, name: "photo.png")
    let missingExists = try await PersonalDownloads.containsFile(folder: folder, name: "missing.pdf")
    let linkExists = try await PersonalDownloads.containsFile(folder: folder, name: "shortcut.pdf")
    #expect(photoExists)
    #expect(!missingExists)
    #expect(!linkExists)
    try Data("new version, not reviewed".utf8).write(to: pdf)
    let result = try await PersonalDownloads.apply(plan)
    #expect(result.contains(where: { $0.contains("Skipped changed file: report.pdf") }))
    #expect(fm.fileExists(atPath: pdf.path))
    #expect(!fm.fileExists(atPath: image.path))
    #expect(fm.fileExists(atPath: folder.appendingPathComponent("app.dmg").path))
    #expect(DownloadsGrouping.category("unfinished.download") == nil)
}

@Test func newProactivePreferencesDefaultOffAndRetainOldSettings() throws {
    let value = try JSONDecoder().decode(AmbientPreferences.self, from: Data(#"{"wakeEnabled":true,"proactiveCalendar":true}"#.utf8))
    #expect(value.wakeEnabled)
    #expect(value.proactiveCalendar)
    #expect(!value.proactiveMail)
}
