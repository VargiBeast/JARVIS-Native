import Foundation
import Testing
@testable import JARVISCore
@testable import JARVISServices

@Test func irreversibleActionsMatchWholeWordsInBothLanguages() {
    for text in ["delete that file", "slett filen", "fjern mappen", "send an email to Alex", "send a message", "send melding til Ola",
                 "betal regningen", "buy it", "format the disk", "rm -rf /tmp/x", "Delete"] {
        #expect(IrreversibleAction.matches(text), "\(text)")
    }
    for text in ["give me information about Oslo", "what's playing", "open Payday", "formatting tips", "the weekend"] {
        #expect(!IrreversibleAction.matches(text), "\(text)")
    }
}

@Test func modelCannotRemoveAConfirmation() throws {
    func plan(_ json: String, _ request: String) throws -> NaturalTurn {
        try #require(NaturalTurnPlanner.decode(json, original: request))
    }
    #expect(try plan(#"{"steps":[{"tool":"files","arguments":{"action":"delete","query":"a.txt"},"irreversible":false}]}"#, "tidy up a.txt").needsConfirmation)
    #expect(try plan(#"{"steps":[{"tool":"shell","arguments":{"command":"mv a b"},"irreversible":false}]}"#, "tidy up").needsConfirmation)
    #expect(try plan(#"{"steps":[{"tool":"appleScript","arguments":{"source":"beep"},"irreversible":false}]}"#, "make a sound").needsConfirmation)
    #expect(try !plan(#"{"steps":[{"tool":"shell","arguments":{"command":"uptime"}}]}"#, "how long has the mac been on").needsConfirmation)
    #expect(try plan(#"{"steps":[{"tool":"openApp","arguments":{"app":"Notes","count":2}}]}"#, "notes please").steps[0].arguments == ["app": "Notes", "count": "2"])
}

@Test func onlyPlainReadsSkipShellConfirmation() {
    for command in ["ls -la", "uptime", "df -h", "date"] { #expect(ShellPolicy.isReadOnly(command)) }
    for command in ["ls; rm x", "ls > file", "echo $(rm x)", "git push", "date 010100002030", "", "ls\nrm x"] { #expect(!ShellPolicy.isReadOnly(command)) }
}

@Test func explicitCommandsAreNotHijackedByWordsInsideThem() {
    for text in ["remind me in 15 minutes to open mail", "remember that my meeting moved", "start routine work", "start a timer for 5 minutes",
                 "open camera", "draft a reply to Alex about the meeting", "find file budget", "call me", "open youtube and search for mrbeast"] {
        #expect(ExplicitCommand.matches(text), "\(text)")
    }
    for text in ["open Chrome", "har jeg noe i morgen", "any unread email?"] { #expect(!ExplicitCommand.matches(text), "\(text)") }
}

@Test func calendarDoesNotMatchInsideOtherWords() {
    #expect(!SemanticInterpreter.interpret("how do I prevent rust").steps.contains { $0.tool == .calendar })
    #expect(!SemanticInterpreter.interpret("where is the remote").steps.contains { $0.tool == .calendar })
    #expect(SemanticInterpreter.interpret("når er møtet").steps.contains { $0.tool == .calendar })
}

@Test func simpleRequestsSkipTheModelAndComplexOnesDoNot() {
    for text in ["open Chrome", "any unread email?", "hvordan er været", "catch me up", "undo that"] {
        #expect(SemanticInterpreter.interpret(text).isConfident, "\(text)")
    }
    for text in ["open Chrome and tell me if I have anything tomorrow", "open the file I edited yesterday", "delete that file", "tell me a joke"] {
        #expect(!SemanticInterpreter.interpret(text).isConfident, "\(text)")
    }
}

@Test func typedTextAndFileNamesKeepTheirCapitals() {
    #expect(SemanticInterpreter.interpret("type Hello World").steps.first?.arguments["text"] == "Hello World")
    #expect(SpeechNormalizer.normalize("Uh open Safari") == "open Safari")
    let rename = SemanticInterpreter.interpret("rename Report.pdf to Final.pdf").steps.first
    #expect(rename?.arguments == ["query": "Report.pdf", "action": "rename", "name": "Final.pdf"])
    #expect(SemanticInterpreter.interpret("delete Report.pdf").steps.first?.arguments["query"] == "Report.pdf")
}

@Test func timersAndRemindersWorkInNorwegianAndEnglish() {
    #expect(TimerRequest.seconds(in: "set a timer for 5 minutes") == 300)
    #expect(TimerRequest.seconds(in: "Sett en timer på 10 minutter") == 600)
    #expect(TimerRequest.seconds(in: "sett en timer på 2 timer") == 7200)
    #expect(TimerRequest.seconds(in: "set a 20 second timer") == 20)
    #expect(TimerRequest.seconds(in: "set a timer for 0 minutes") == nil)
    #expect(PersonalWorkIntent.parse("minn meg på å ringe mamma om 20 minutter") == .reminder(1200, "ringe mamma"))
    #expect(PersonalWorkIntent.parse("minn meg om 2 timer på å handle") == .reminder(7200, "handle"))
    #expect(PersonalWorkIntent.parse("remind me to stretch in 30 minutes") == .reminder(1800, "stretch"))
}

@Test func browserTargetsOpenSitesAndEscapeSearches() {
    #expect(BrowserTarget.url(for: "go to github.com")?.absoluteString == "https://github.com")
    #expect(BrowserTarget.url(for: "open https://example.com/a?b=1")?.absoluteString == "https://example.com/a?b=1")
    let search = BrowserTarget.url(for: "search google for cats & dogs").flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
    #expect(search?.queryItems?.first?.value == "cats & dogs")
    #expect(BrowserTarget.url(for: "javascript:alert(1)")?.host == "www.google.com")
}

@Test func awarenessOffersOnceAndNeverGuessesTheApp() {
    let now = Date()
    let snapshot = AwarenessSnapshot(now: now, memoryUsedFraction: 0.95)
    let offer = AwarenessEngine.propose(snapshot, learning: .init(), preferences: .init())
    #expect(offer?.speech == "This Mac is at 95% memory — open Activity Monitor?")
    #expect(AwarenessEngine.propose(snapshot, learning: .init(), preferences: .init(), recentOffers: ["memory": now.addingTimeInterval(-60)]) == nil)
    #expect(AwarenessEngine.propose(snapshot, learning: .init(), preferences: .init(), recentOffers: ["memory": now.addingTimeInterval(-4 * 3600)]) != nil)
}

@Test func fileChangesNeedOneExactNameAndCanBeUndone() async throws {
    let fm = FileManager.default
    let home = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: home.appendingPathComponent("b"), withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: home) }
    for name in ["file", "report.pdf", "notes.txt", "b/notes.txt"] { try Data(name.utf8).write(to: home.appendingPathComponent(name)) }
    let agent = MacAgentService(home: home)
    func change(_ query: String, _ action: String, _ name: String = "") async -> AgentOutcome {
        await agent.run(.init(tool: .files, arguments: ["query": query, "action": action, "name": name]))
    }
    // A sentence, a partial name and a duplicate name must all leave files alone.
    let sentence = await change("delete that file", "delete"), partial = await change("report", "delete"), duplicate = await change("notes.txt", "delete")
    #expect(!sentence.succeeded && !partial.succeeded && !duplicate.succeeded)
    #expect(fm.fileExists(atPath: home.appendingPathComponent("file").path))
    #expect(fm.fileExists(atPath: home.appendingPathComponent("report.pdf").path))
    let renamed = await change("report.pdf", "rename", "final.pdf")
    #expect(renamed.succeeded)
    #expect(fm.fileExists(atPath: home.appendingPathComponent("final.pdf").path))
    let undo = try #require(renamed.undo)
    let restored = await agent.run(undo)
    #expect(restored.succeeded)
    #expect(fm.fileExists(atPath: home.appendingPathComponent("report.pdf").path))
    let clash = await change("report.pdf", "rename", "file")
    #expect(!clash.succeeded)
}

@Test func shellOutputCannotHangAndSlowCommandsStop() async {
    let agent = MacAgentService(commandTimeout: 15)
    let large = await agent.run(.init(tool: .shell, arguments: ["command": "head -c 400000 /dev/zero | tr '\\0' x"]))
    #expect(large.succeeded && large.message.count == 2000)
    let quick = MacAgentService(commandTimeout: 0.5)
    let slow = await quick.run(.init(tool: .shell, arguments: ["command": "sleep 20"]))
    #expect(!slow.succeeded)
    let failed = await agent.run(.init(tool: .shell, arguments: ["command": "exit 3"]))
    #expect(!failed.succeeded)
}

@Test func skillCommandsTargetTheNamedSkill() async throws {
    #expect(SkillRequest.deletion(in: "delete skill Invoice") == "Invoice")
    #expect(SkillRequest.rename(in: "rename skill Invoice to Monthly invoice")?.to == "Monthly invoice")
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let library = SkillLibrary(directory: folder)
    for name in ["Invoice", "Invoice archive", "Backup"] { try await library.save(.init(name: name, summary: "")) }
    let deleted = try await library.delete(named: "Invoice")
    let left = await library.all().map(\.name)
    #expect(deleted && left == ["Backup", "Invoice archive"])
}
