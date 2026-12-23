import Foundation
import Testing
@testable import JARVISCore

private let prefixes = ["", "hey ", "jarvis ", "uh ", "øh ", "please ", "kan du ", "could you ", "can you "]
private let suffixes = ["", " please", " takk", "?"]

private func variants(_ stems: [String]) -> [String] {
    stems.flatMap { stem in prefixes.flatMap { prefix in suffixes.map { prefix + stem + $0 } } }
}

@Test func speechNormalizerStripsFillersAndRepairsSelfCorrection() {
    #expect(SpeechNormalizer.normalize("uh open Safari, no, Chrome").lowercased().contains("chrome"))
    #expect(!SpeechNormalizer.normalize("uh open Safari, no, Chrome").lowercased().contains("safari"))
    #expect(SpeechNormalizer.normalize("øh hva skjer i morra").contains("morra"))
    #expect(SpeechNormalizer.repairSelfCorrection("åpne Safari, nei, Chrome").lowercased().contains("chrome"))
}

@Test func norwegianAndEnglishCalendarQuestionsResolveToCalendar() {
    let stems = [
        "Har jeg noe i morgen?",
        "hva skjer i morra",
        "am I free tomorrow morning",
        "er jeg ledig i morgen formiddag",
        "what's on my calendar tomorrow",
        "har jeg noen avtaler i morgen",
        "do I have anything tomorrow",
        "hva skjer i morgen tidlig",
        "anything on tomorrow",
        "er jeg opptatt i morgen",
        "show tomorrow's meetings",
        "har jeg møte i morgen"
    ]
    let phrases = variants(stems)
    #expect(phrases.count >= 200)
    for phrase in phrases {
        let turn = SemanticInterpreter.interpret(phrase)
        #expect(turn.steps.contains { $0.tool == .calendar }, "Expected calendar for: \(phrase)")
        #expect(turn.clarification == nil)
    }
}

@Test func mixedLanguageAndMailWeatherBatteryPhrasesRouteByMeaning() {
    let cases: [(String, AgentTool)] = [
        ("sjekk mailen min", .mail),
        ("any unread email?", .mail),
        ("vis innboksen", .mail),
        ("how's the weather", .weather),
        ("hvordan er været", .weather),
        ("what's playing", .music),
        ("hvor mye batteri har telefonen", .phoneBattery),
        ("how is my mac doing", .system),
        ("what's on my screen", .observe),
        ("hva er på skjermen", .observe)
    ]
    for (phrase, tool) in cases {
        #expect(SemanticInterpreter.interpret(phrase).steps.contains { $0.tool == tool }, "\(phrase)")
    }
}

@Test func openAppUnderstandsNorwegianEnglishAndSelfCorrection() {
    #expect(SemanticInterpreter.interpret("open Chrome").steps.first?.arguments["app"] == "chrome")
    #expect(SemanticInterpreter.interpret("åpne Safari").steps.first?.arguments["app"] == "safari")
    #expect(SemanticInterpreter.interpret("open Safari, no, Chrome").steps.contains { $0.tool == .openApp && ($0.arguments["app"] ?? "").contains("chrome") })
    #expect(SemanticInterpreter.interpret("åpne Notes").steps.contains { $0.tool == .openApp })
}

@Test func conversationReferencesAskWhenAmbiguousAndResolveWhenFocused() {
    let empty = SemanticInterpreter.interpret("open it")
    #expect(empty.clarification != nil)
    var focus = ConversationFocus(lastApp: "chrome", candidates: ["Chrome", "Safari"])
    let resolved = SemanticInterpreter.interpret("open it", focus: focus)
    #expect(resolved.steps.first?.arguments["app"] == "chrome")
    let other = SemanticInterpreter.interpret("the other one", focus: focus)
    #expect(other.steps.first?.arguments["app"] == "Safari" || other.clarification != nil)
    focus.lastDatePhrase = "tomorrow"
    let thursday = SemanticInterpreter.interpret("do the same for Thursday", focus: ConversationFocus(lastDatePhrase: "december", lastSkill: "invoice"))
    #expect(thursday.steps.contains { $0.tool == AgentTool.skillReplay } || thursday.isChat == false)
}

@Test func multipleIntentsInOneUtteranceAreKept() {
    let turn = SemanticInterpreter.interpret("open Chrome and tell me if I have anything tomorrow")
    #expect(turn.steps.contains { $0.tool == .openApp })
    #expect(turn.steps.contains { $0.tool == .calendar })
}

@Test func irreversibleActionsAreFlaggedAndSpokenYesWorks() {
    let turn = SemanticInterpreter.interpret("delete that file")
    #expect(turn.needsConfirmation)
    #expect(ConfirmationSpeech.isYes("ja"))
    #expect(ConfirmationSpeech.isYes("yes"))
    #expect(ConfirmationSpeech.isNo("nei"))
}

@Test func teachModeAndSkillManagementAreRecognizedFromFreeSpeech() {
    #expect(SemanticInterpreter.interpret("watch what I do").steps.first?.tool == .teachStart)
    #expect(SemanticInterpreter.interpret("se hva jeg gjør").steps.first?.tool == .teachStart)
    #expect(SemanticInterpreter.interpret("list my skills").steps.first?.tool == .skillList)
    #expect(SemanticInterpreter.interpret("fix the invoice for December").steps.contains { $0.tool == .skillReplay })
}

@Test func calendarQueryUnderstandsNorwegianTomorrow() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let query = CalendarQuery.resolve("Har jeg noe i morgen?", now: now)
    #expect(query.start > Calendar.current.startOfDay(for: now))
}

@Test func learnedSkillAdaptsMonthParameters() {
    let skill = LearnedSkill(name: "File invoice", summary: "Download and file", steps: [
        .init(intent: "rename", filePath: "/tmp/invoice-november.pdf")
    ])
    let adapted = skill.adapted(request: "fix the invoice for December")
    #expect(adapted.steps[0].filePath?.lowercased().contains("december") == true)
}

@Test func evalSuiteContainsHundredsOfParaphrases() {
    let calendar = variants([
        "Har jeg noe i morgen?", "hva skjer i morra", "am I free tomorrow morning",
        "er jeg ledig i morgen", "what's on tomorrow", "do I have meetings tomorrow"
    ])
    let mail = variants(["check my email", "sjekk epost", "any new mail", "vis innboksen"])
    let apps = variants(["open Chrome", "åpne Safari", "launch Notes", "start Terminal"])
    #expect(calendar.count + mail.count + apps.count >= 300)
    for phrase in mail {
        #expect(SemanticInterpreter.interpret(phrase).steps.contains { $0.tool == .mail })
    }
    for phrase in apps {
        #expect(SemanticInterpreter.interpret(phrase).steps.contains { $0.tool == .openApp })
    }
}
