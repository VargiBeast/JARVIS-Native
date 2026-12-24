import Foundation
import Testing
@testable import JARVISCore
@testable import JARVISServices

private let oslo: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Oslo")!; return c }()
/// Thursday 24 December 2026.
private func moment(_ hour: Int, _ minute: Int = 0, day: Int = 24) -> Date { oslo.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))! }

@Test func stopWorksInEveryWording() {
    for text in ["stop", "Stop!", "stopp", "Stopp!", "avbryt", "stop jarvis", "hey jarvis stop", "stop it", "nødstopp", "stopp nå", "Stop, stop!", "please stop", "cancel"] { #expect(StopSpeech.isStop(text), "\(text)") }
    for text in ["stop the music", "don't stop", "bus stop", "cancel my meeting", "stop talking", ""] { #expect(!StopSpeech.isStop(text), "\(text)") }
    #expect(StopSpeech.isQuiet("vær stille") && StopSpeech.isQuiet("be quiet, please") && !StopSpeech.isQuiet("a quiet place"))
}

@Test func yesAndNoAreUnderstoodAsPeopleSayThem() {
    for text in ["yes please", "Yes, do it", "sure", "ja takk", "Ja, gjør det", "kjør på", "ok", "ok jarvis"] { #expect(ConfirmationSpeech.isYes(text), "\(text)") }
    for text in ["no thanks", "nei takk", "Nei!", "never mind", "ikke gjør det", "nah", "avbryt"] { #expect(ConfirmationSpeech.isNo(text) && !ConfirmationSpeech.isYes(text), "\(text)") }
    for text in ["yes but not that one", "ja men vent", "do it tomorrow", "sure is cold today"] { #expect(!ConfirmationSpeech.isYes(text), "\(text)") }
}

@Test func timersUnderstandWordsAndSums() {
    let cases: [(String, Int)] = [("set a timer for five minutes", 300), ("timer 10 min", 600), ("set a timer for 1 hour and 30 minutes", 5400), ("sett en timer på en halvtime", 1800),
        ("start en timer på fem minutter", 300), ("5-minute timer", 300), ("set a 1 hour 5 minute timer", 3900), ("sett på en timer på 1 time og 20 minutter", 4800),
        ("set a timer for half an hour please", 1800), ("hey jarvis, set a timer for 90 seconds", 90), ("sett en timer på et kvarter", 900), ("give me a twenty minute timer", 1200)]
    for (text, seconds) in cases { #expect(TimerRequest.seconds(in: text) == seconds, "\(text): \(String(describing: TimerRequest.seconds(in: text)))") }
    for text in ["set a timer", "how do timers work", "set a timer for 0 minutes", "set a timer for 40 hours", "timer for the eggs"] { #expect(TimerRequest.seconds(in: text) == nil, "\(text)") }
    #expect(TimerRequest.isCancel("stopp timeren") && TimerRequest.isCancel("cancel the timer please") && !TimerRequest.isCancel("cancel the meeting"))
    #expect(TimerRequest.isQuestion("how long is left on the timer?") && TimerRequest.isQuestion("hvor lenge er det igjen på timeren") && !TimerRequest.isQuestion("hvor mye er 3 timer i minutter"))
    #expect(SpokenDuration.text(3905) == "1 hour 5 minutes 5 seconds" && SpokenDuration.text(60) == "1 minute")
}

@Test func remindersTakeAClockAndADay() {
    func due(_ text: String, now: Date = moment(14)) -> (Date, String)? { ReminderRequest.parse(text, now: now, calendar: oslo).map { (now.addingTimeInterval(Double($0.seconds)), $0.task) } }
    let cases: [(String, Date, String)] = [
        ("remind me at 5 to call mom", moment(17), "call mom"),
        ("remind me at 5pm to call mom", moment(17), "call mom"),
        ("Remind me to call Mom at 17:30", moment(17, 30), "call Mom"),
        ("remind me to call mom tomorrow at 9", moment(9, day: 25), "call mom"),
        ("remind me tomorrow at 5 to feed the cat", moment(17, day: 25), "feed the cat"),
        ("remind me tomorrow to feed the cat", moment(9, day: 25), "feed the cat"),
        ("remind me tonight at 8 to take out the trash", moment(20), "take out the trash"),
        ("minn meg på å ringe mamma klokka 17", moment(17), "ringe mamma"),
        ("minn meg på å ringe mamma i morgen kl. 09:15", moment(9, 15, day: 25), "ringe mamma"),
        ("minn meg klokka halv fem på å hente pakken", moment(16, 30), "hente pakken"),
        ("minn meg på fredag klokka 10 på å trene", moment(10, day: 25), "trene"),
        ("set a reminder to stretch in half an hour", moment(14, 30), "stretch"),
        ("remind me to check the oven in an hour and a half", moment(15, 30), "check the oven"),
        ("remind me on monday at noon to pay rent", moment(12, day: 28), "pay rent")]
    for (text, date, task) in cases {
        let found = due(text)
        #expect(found?.0 == date && found?.1 == task, "\(text): \(String(describing: found))")
    }
    // Late at night "at 8" is the next morning, and nobody means five in the morning without saying so.
    #expect(due("remind me at 8 to wake Ada", now: moment(23, 49))?.0 == moment(8, day: 25))
    #expect(due("remind me at 5 to go", now: moment(23, 49))?.0 == moment(17, day: 25))
    for text in ["remind me to call mom", "remind me at 25:00 to x", "remind me how this works", "what did you remind me about", "remind me today at 09:00 to run"] { #expect(due(text) == nil, "\(text)") }
    #expect(ReminderRequest.seconds(at: "2026-12-25 09:00", now: moment(14), calendar: oslo) == 19 * 3600)
    #expect(ReminderRequest.seconds(at: "13:00", now: moment(14), calendar: oslo) == 23 * 3600 && ReminderRequest.seconds(at: "2026-12-01 09:00", now: moment(14), calendar: oslo) == nil)
}

@Test func mentioningAThingIsNotAskingForIt() {
    for text in ["write an email to mom", "skriv en epost til mamma", "what is a meeting agenda", "book a meeting tomorrow", "lag et møte i morgen", "schedule a meeting at 3", "what is mailchimp",
                 "don't open Safari", "how do I open Safari", "ikke åpne Safari", "why does the weather change", "clear my clipboard", "hvilken temperatur koker vann ved",
                 "watch mean girls", "how do I improve my skills", "what skills should I learn", "how do I stop watching tiktok"] {
        let turn = SemanticInterpreter.interpret(text)
        #expect(!turn.isConfident, "\(text): \(turn.steps.map(\.tool.rawValue))")
    }
    for text in ["check my email", "vis innboksen", "what's on my calendar tomorrow", "hey open Chrome", "kan du åpne Safari takk", "please open Notes", "watch me", "list my skills", "hva har du lært", "will it rain tomorrow"] {
        #expect(SemanticInterpreter.interpret(text).isConfident, "\(text)")
    }
    #expect(SemanticInterpreter.interpret("kan du åpne Safari takk").steps.first?.arguments["app"] == "safari")
}

@Test func ownThingsAreNeverSearchedOnGoogle() {
    for text in ["search my email for the dentist", "search through my notes for wifi", "look up my meeting", "search for my photos"] { #expect(DesktopGoalPlan.direct(text) == nil, "\(text)") }
    #expect(DesktopGoalPlan.direct("search google for cats")?.steps.first?.target == "cats")
    #expect(DesktopGoalPlan.direct("search the web for red shoes")?.steps.first?.target == "red shoes")
    // An answer, not a page of results.
    #expect(!AgentRouting.isLocalCommand("look up who won the world cup") && RequestBrief.read("look up who won the world cup")?.kind == .lookUp)
    #expect(AgentRouting.isLocalCommand("search for red shoes"))
}

@Test func notesAreNotMadeFromQuestions() {
    #expect(PersonalWorkIntent.parse("remember when we went to Oslo") == nil && PersonalWorkIntent.parse("remember what I said yesterday?") == nil)
    #expect(PersonalWorkIntent.parse("hey jarvis, remember that the wifi is on the fridge") == .remember("the wifi is on the fridge"))
    #expect(PersonalWorkIntent.parse("husk at nøkkelen ligger under matta") == .remember("nøkkelen ligger under matta"))
    #expect(PersonalWorkIntent.parse("vis påminnelsene mine") == .tasks)
}

@Test func weatherQuestionsKnowThePlaceAndTheDay() {
    func read(_ text: String) -> WeatherQuery { WeatherQuery.read(text, now: moment(14), calendar: oslo) }
    let cases: [(String, String?, WeatherQuery.Span)] = [
        ("what's the weather", nil, .now), ("weather in Oslo", "Oslo", .now), ("hvordan er været i Oslo i morgen?", "Oslo", .day(1)), ("what's the weather for tomorrow in New York", "New York", .day(1)),
        ("hvordan blir været på fredag i Bergen", "Bergen", .day(1)), ("will it rain tomorrow", nil, .day(1)), ("weather this week in Tromsø", "Tromsø", .week), ("weather this weekend", nil, .day(2)), ("hvordan er været i dag", nil, .day(0)),
        ("weather in Paris today", "Paris", .day(0))]
    for (text, place, span) in cases { let found = read(text); #expect(found.place == place && found.span == span, "\(text): \(found)") }
    #expect(WeatherQuery.home(in: "my city is Oslo") == "Oslo" && WeatherQuery.home(in: "Jeg bor i Bergen.") == "Bergen" && WeatherQuery.home(in: "I live in a house") == nil)
}

private let forecast = Data(#"{"current":{"temperature_2m":-3.4,"relative_humidity_2m":81,"apparent_temperature":-8.1,"wind_speed_10m":4.2,"weather_code":73},"daily":{"time":["2026-12-24","2026-12-25","2026-12-26"],"weather_code":[73,3,null],"temperature_2m_max":[-1.2,2.4,null],"temperature_2m_min":[-6.0,-2.5,null],"precipitation_probability_max":[90,20,null]}}"#.utf8)

@Test func weatherCardsSayWhatWasAsked() throws {
    let place = WeatherService.Place(name: "Oslo", latitude: 59.9, longitude: 10.7)
    let now = try WeatherService.card(forecast, place: place, span: .now)
    #expect(now.speech == "In Oslo it's -3 °C and snow. It feels like -8 °C. Today: -6 to -1 °C, 90% chance of rain or snow.", "\(now.speech)")
    #expect(now.valid && now.entries.map(\.title) == ["Today", "Tomorrow"])
    let tomorrow = try WeatherService.card(forecast, place: place, span: .day(1))
    #expect(tomorrow.speech.hasPrefix("Tomorrow in Oslo: cloudy, ") && tomorrow.speech.contains("20%") && tomorrow.valid, "\(tomorrow.speech)")
    #expect(throws: (any Error).self) { try WeatherService.card(forecast, place: place, span: .day(6)) }
    #expect(try WeatherService.card(forecast, place: place, span: .week).valid)
    #expect(try WeatherService.decodePlace(Data(#"{"generationtime_ms":0.5}"#.utf8)) == nil)
}

/// Asks the real service. Only runs where the network is part of the test.
@Test(.enabled(if: ProcessInfo.processInfo.environment["JARVIS_LIVE_TESTS"] == "1")) func theRealWeatherServiceStillAnswersLikeThis() async throws {
    let place = try await WeatherService.find("Oslo")
    #expect(place.name.hasPrefix("Oslo") && abs(place.latitude - 59.9) < 0.3)
    for span in [WeatherQuery.Span.now, .day(1), .day(6), .week] {
        let card = try await WeatherService.report(place, span: span)
        print("live weather:", card.speech)
        #expect(card.valid && !card.entries.isEmpty)
    }
}

@Test func geminiErrorsSayWhatHelpsAndWaitOnlyWhenItDoes() {
    func body(_ text: String) -> Data { Data(text.utf8) }
    #expect(GeminiProvider.problem(status: 400, body: body(#"{"error":{"message":"API key not valid. Please pass a valid API key."}}"#)).text.contains("does not accept your API key"))
    let minute = GeminiProvider.problem(status: 429, body: body(#"[{"error":{"details":[{"violations":[{"quotaId":"GenerateRequestsPerMinutePerProjectPerModel"}]},{"retryDelay":"7s"}]}}]"#))
    #expect(minute.pause == 7 && GeminiProvider.pause(after: 429, asked: minute.pause, attempt: 1) == 7.3)
    let day = GeminiProvider.problem(status: 429, body: body(#"{"error":{"details":[{"violations":[{"quotaId":"GenerateRequestsPerDayPerProjectPerModel"}]},{"retryDelay":"7s"}]}}"#))
    #expect(day.text.contains("quota is used up") && GeminiProvider.pause(after: 429, asked: day.pause, attempt: 1) == nil)
    #expect(GeminiProvider.pause(after: 503, asked: nil, attempt: 1) != nil && GeminiProvider.pause(after: 503, asked: nil, attempt: 3) == nil)
    #expect(GeminiProvider.pause(after: 429, asked: 60, attempt: 1) == nil && GeminiProvider.pause(after: 403, asked: nil, attempt: 1) == nil)
    #expect(!GeminiProvider.problem(status: 500, body: Data()).text.isEmpty)
}

@Test @MainActor func aFailedStepIsNotReportedAsDone() async {
    var replies = [#"{"mode":"act","say":"","actions":[{"tool":"openApp","arguments":{"app":"Nope"}}]}"#, #"{"mode":"done","say":"All done!"}"#, #"{"mode":"stuck","say":"Nope is not installed."}"#]
    let engine = AgentEngine(decide: { _ in replies.removeFirst() }, needsApproval: { _ in false }, perform: { _ in .init("I could not find an installed app named Nope.", succeeded: false) }, mayShare: { _ in true })
    let result = await engine.advance(.init(request: "get nope ready", prompt: "p"))
    #expect(result.status == .failed && result.reply == "Nope is not installed.")
}

@Test func appsAreFoundByTheirEverydayNames() {
    let apps = [InstalledAppRecord(name: "Visual Studio Code", bundleID: "com.microsoft.VSCode"), .init(name: "Notes", bundleID: "com.apple.Notes"), .init(name: "Google Chrome", bundleID: "com.google.Chrome")]
    #expect(InstalledApps.resolve("vscode", in: apps)?.name == "Visual Studio Code" && InstalledApps.resolve("notater", in: apps)?.name == "Notes" && InstalledApps.resolve("chrome", in: apps)?.name == "Google Chrome")
    #expect(InstalledApps.resolve("excel", in: apps) == nil)
}
