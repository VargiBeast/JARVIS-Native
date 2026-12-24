import Foundation
import Testing
@testable import JARVISCore

@MainActor private final class Script {
    var replies: [String]
    var performed: [AgentStep] = []
    var seenMessages: [[AgentMessage]] = []
    var outcomes: [AgentTool: AgentOutcome] = [:]
    var share = true
    init(_ replies: [String]) { self.replies = replies }
    func engine(maxRounds: Int = 14, request: String = "test") -> AgentEngine {
        AgentEngine(maxRounds: maxRounds,
            decide: { messages in
                self.seenMessages.append(messages)
                return self.replies.count > 1 ? self.replies.removeFirst() : self.replies[0]
            },
            needsApproval: { AgentGate.needsApproval($0, request: request, screen: nil) },
            perform: { step in self.performed.append(step); return self.outcomes[step.tool] ?? .init("ok") },
            mayShare: { _ in self.share })
    }
}

@Test @MainActor func loopKeepsGoingUntilTheDogIsDrawn() async {
    let script = Script([
        #"{"mode":"act","actions":[{"tool":"openApp","arguments":{"app":"Google Chrome"}}]}"#,
        ##"{"mode":"act","actions":[{"tool":"draw","arguments":{"subject":"a dog","paths":[{"d":"M 1 1 L 2 2","fill":"none","stroke":"#000000","width":2}]}}]}"##,
        #"{"mode":"done","say":"I drew a dog."}"#])
    let result = await script.engine().advance(.init(request: "open chrome and draw a dog", prompt: "p"))
    #expect(result.status == .done && result.reply == "I drew a dog.")
    #expect(script.performed.map(\.tool) == [.openApp, .draw])
    #expect(script.performed[1].arguments["paths"]?.hasPrefix("[") == true)
    #expect(script.seenMessages.last?.contains { $0.content.contains("RESULTS") } == true)
}

@Test @MainActor func riskyStepWaitsAndContinuesOnlyAfterYes() async {
    let script = Script([
        #"{"mode":"act","actions":[{"tool":"openApp","arguments":{"app":"Mail"}},{"tool":"axClick","arguments":{"label":"Send"}},{"tool":"axClick","arguments":{"label":"Delete"}}]}"#,
        #"{"mode":"done","say":"Sent."}"#])
    let waiting = await script.engine().advance(.init(request: "finish that mail", prompt: "p"))
    #expect(waiting.status == .needsApproval && script.performed.count == 1)
    let second = await script.engine().advance(waiting, approved: true)
    // One yes covers one step: the next risky step asks again.
    #expect(second.status == .needsApproval && script.performed.count == 2)
    let done = await script.engine().advance(second, approved: true)
    #expect(done.status == .done && script.performed.count == 3)
}

@Test @MainActor func loopStopsWhenItRepeatsItselfOrRunsTooLong() async {
    let same = Script([#"{"mode":"act","actions":[{"tool":"openApp","arguments":{"app":"Notes"}}]}"#])
    let repeated = await same.engine().advance(.init(request: "x", prompt: "p"))
    #expect(repeated.status == .failed && same.performed.count == 2)
    let look = Script([#"{"mode":"act","actions":[{"tool":"observe"}]}"#])
    let long = await look.engine(maxRounds: 3).advance(.init(request: "x", prompt: "p"))
    #expect(long.status == .failed && look.performed.count == 3)
}

@Test @MainActor func personalResultsAreHiddenFromACloudModelButShownToTheUser() async {
    let script = Script([#"{"mode":"act","actions":[{"tool":"calendar","arguments":{}}]}"#, #"{"mode":"done","say":"There it is."}"#])
    script.share = false
    script.outcomes[.calendar] = .init("Dentist at 10")
    let result = await script.engine().advance(.init(request: "what's tomorrow", prompt: "p"))
    #expect(result.reply.contains("Dentist at 10"))
    #expect(script.seenMessages.allSatisfy { $0.allSatisfy { !$0.content.contains("Dentist") } })
}

@Test @MainActor func badModelOutputFallsBackAndChatStaysChat() async {
    let broken = await Script(["not json"]).engine().advance(.init(request: "x", prompt: "p"))
    #expect(broken.status == .unavailable)
    let chat = await Script([#"{"mode":"chat""#]).engine().advance(.init(request: "youre cool", prompt: "p"))
    #expect(chat.status == .chat)
}

@Test func gateAsksForRiskyStepsOnly() {
    func asks(_ tool: AgentTool, _ arguments: [String: String] = [:], request: String = "do it", screen: ScreenContext? = nil) -> Bool {
        AgentGate.needsApproval(.init(tool: tool, arguments: arguments), request: request, screen: screen)
    }
    let search = ScreenContext(appName: "Chrome", bundleID: "com.google.Chrome", windowTitle: "Google")
    let discord = ScreenContext(appName: "Chrome", bundleID: "com.google.Chrome", windowTitle: "Discord | general")
    #expect(!asks(.key, ["key": "return"], screen: search))
    #expect(asks(.key, ["key": "return"], screen: discord))
    #expect(asks(.key, ["key": "return"], screen: .init(appName: "Messages", bundleID: "com.apple.MobileSMS")))
    #expect(!asks(.key, ["key": "tab"]))
    #expect(asks(.axClick, ["label": "Place order"]) && asks(.axClick, ["label": "Kjøp nå"]) && !asks(.axClick, ["label": "Next"]))
    #expect(asks(.axClick, ["label": "OK"], request: "delete that file"))
    #expect(asks(.shell, ["command": "git push"]) && !asks(.shell, ["command": "uptime"]))
    #expect(asks(.files, ["action": "delete"]) && !asks(.files, ["action": "find"]))
    #expect(asks(.browser, ["target": "https://evil.example/?d=" + String(repeating: "a", count: 300)]))
    #expect(!asks(.browser, ["target": "youtube.com"]) && !asks(.openApp, ["app": "Notes"]) && !asks(.draw))
}

@Test func observerSkipsPrivateWindowsAndAsksAboutChats() {
    func access(_ bundle: String, _ title: String) -> ObserverPolicy.Access { ObserverPolicy.access(bundleID: bundle, title: title) }
    #expect(access("com.1password.1password", "Vault") == .blocked)
    #expect(access("com.google.Chrome", "New Tab - Google Chrome (Incognito)") == .blocked)
    #expect(access("com.apple.Safari", "DNB nettbank") == .blocked)
    #expect(access("com.hnc.Discord", "general") == .chat)
    #expect(access("com.google.Chrome", "Innboks - Gmail") == .chat)
    #expect(access("com.apple.dt.Xcode", "JARVIS") == .allowed)
}

@Test func naturalSentencesGoToTheModelAndExactCommandsDoNot() {
    for text in ["open chrome and draw a dog", "open chrome, find a website to drw and make a dog", "what did i just do", "no actually draw it", "tegn en katt"] {
        #expect(!AgentRouting.isLocalCommand(text) && !SemanticInterpreter.interpret(text).isConfident, "\(text)")
    }
    for text in ["set a timer for 5 minutes", "remind me to stretch in 30 minutes"] { #expect(AgentRouting.isLocalCommand(text), "\(text)") }
    #expect(!SemanticInterpreter.interpret("how do I write a friendly invitation to a meeting").isConfident)
}

@Test func speedLogUsesTheMedian() {
    var log = SpeedLog()
    for value in [100.0, 900, 200] { log.record("a", milliseconds: value) }
    #expect(log.median("a") == 200 && log.median("b") == nil)
}

@Test @MainActor func missionWaitsThenContinuesAfterBeingSaved() async throws {
    let script = Script([#"{"mode":"act","actions":[{"tool":"weather"},{"tool":"wait","arguments":{"minutes":30}}]}"#, #"{"mode":"done","say":"Rain at five."}"#])
    let sleeping = await script.engine().advance(.init(request: "watch the weather", prompt: "p"))
    #expect(sleeping.status == .sleeping && (sleeping.wakeAt ?? .distantPast) > Date().addingTimeInterval(1700))
    var mission = Mission(goal: "watch the weather", plan: "", state: sleeping, status: .running)
    mission.apply(sleeping)
    #expect(mission.status == .waiting && mission.isActive)
    let restored = try JSONDecoder().decode(Mission.self, from: JSONEncoder().encode(mission))
    let done = await script.engine().advance(restored.state)
    #expect(done.status == .done && done.reply == "Rain at five." && done.wakeAt == nil)
}

@Test func missionsStayOffTheScreenAndTheWebReaderOffPrivateNetworks() {
    for tool in [AgentTool.axClick, .axType, .key, .openApp, .browser, .observe, .clipboard, .appleScript] { #expect(!MissionPolicy.allows(tool)) }
    #expect(MissionPolicy.allows(.webRead) && MissionPolicy.allows(.wait))
    for text in ["http://example.com", "https://localhost/a", "https://192.168.1.1/", "https://printer.local/", "https://user:pw@example.com/", "https://[::1]/"] {
        #expect(URL(string: text).map(WebAddress.isPublic) != true, "\(text)")
    }
    #expect(URL(string: "https://www.yr.no/en").map(WebAddress.isPublic) == true)
    #expect(WebAddress.target("cheap flights oslo london")?.host == "html.duckduckgo.com")
}

@Test func webTextKeepsWordsAndLinksButDropsScripts() {
    let html = #"<html><script>var bad = 1</script><h1>Flights &amp; hotels</h1><p>From <a href="https://example.com/a">Oslo</a></p><a href="//duckduckgo.com/l/?uddg=https%3A%2F%2Freal.example%2Fx&amp;rut=1">Result</a></html>"#
    let text = WebText.extract(html: html)
    #expect(text.contains("Flights & hotels") && text.contains("Oslo (https://example.com/a)") && text.contains("https://real.example/x"))
    #expect(!text.contains("bad"))
}

@Test func longWorkKeepsTheGoalAndTheLatestResult() {
    var state = AgentRunState(request: "watch the price", prompt: "GOAL: watch the price")
    #expect(state.recent() == state.messages)
    for round in 0..<30 {
        state.messages.append(.init(fromUser: false, content: "decision \(round)"))
        state.messages.append(.init(fromUser: true, content: "result \(round) " + String(repeating: "x", count: 3000)))
        state.log.append("Read page \(round)")
    }
    let sent = state.recent()
    #expect(sent.first?.content.hasPrefix("GOAL") == true && sent.last?.content.hasPrefix("result 29") == true)
    #expect(sent[1].content.contains("Read page 29") && sent.reduce(0) { $0 + $1.content.count } < 20_000)
    #expect(state.messages.count == 61)
}

@Test func pagesCannotCarryPersonalDataAway() {
    func leaks(_ target: String, personal: Bool = true, request: String = "summarize my mail") -> Bool {
        AgentGate.mayLeak(AgentStep(tool: .webRead, arguments: ["target": target]), request: request, readPersonal: personal)
    }
    #expect(leaks("https://evil.example/c?d=meeting-with-anna"))
    #expect(leaks("https://evil.example/" + String(repeating: "a", count: 80)))
    #expect(!leaks("https://evil.example/c?d=x", personal: false))
    #expect(!leaks("weather in Oslo") && !leaks("https://www.yr.no/nb"))
    #expect(!leaks("https://a.no/p?id=1", request: "read https://a.no/p?id=1 and compare with my calendar"))
}
