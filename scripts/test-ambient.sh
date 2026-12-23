#!/usr/bin/env bash
# The pure contracts are intentionally portable; Apple device crypto/UI are tested on macOS.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cat > "$work/main.swift" <<'SWIFT'
import Foundation
var passed = 0
@MainActor func check(_ name: String, _ result: Bool) {
    guard result else { fatalError("FAIL: " + name) }
    passed += 1
    print("PASS: " + name)
}
var clap = ClapDetector(sensitivity: 1)
_ = clap.ingest(peak: 0.8, rms: 0.1, at: 0)
check("first clap does not activate", !clap.ingest(peak: 0.015, rms: 0.004, at: 0.03))
_ = clap.ingest(peak: 0.8, rms: 0.1, at: 0.35)
check("double-clap activates", clap.ingest(peak: 0.015, rms: 0.004, at: 0.38))
_ = clap.ingest(peak: 0.8, rms: 0.1, at: 0.6)
check("cooldown prevents activation", !clap.ingest(peak: 0.015, rms: 0.004, at: 0.63))
var noisy = ClapDetector(sensitivity: 1)
var triggered = false
for i in 0..<200 { triggered = noisy.ingest(peak: 0.8, rms: 0.4, at: Double(i) * 0.02) || triggered }
check("sustained noise rejected", !triggered)
check("multi-topic read-only request", AmbientIntent.topics(for: "How much battery does my phone have and tell me my recent emails?") == [.phoneBattery, .mail])
check("calendar phrasing", AmbientIntent.topics(for: "What's on my calendar today?") == [.calendar])
check("consequential requests not intercepted", AmbientIntent.topics(for: "Delete my recent emails").isEmpty)
let now = Date()
let battery = PhoneBatterySnapshot(deviceID: UUID(), deviceName: "Phone", percent: 87, charging: false, observedAt: now)
let card = battery.presentation(at: now)
check("battery and voice use same snapshot", card.valid && card.speech.contains("87 percent") && card.metrics.first?.value == "87%")
check("stale battery expires", battery.presentation(at: now.addingTimeInterval(46)).unavailable)
check("invalid values rejected", !HUDPresentation(topic: .system, speech: "Bad", metrics: [.init("CPU", "120%", fraction: 1.2)]).valid)
let valid = HUDPresentation(topic: .system, speech: "CPU 12 percent", metrics: [.init("CPU", "12%", fraction: 0.12), .init("RAM", "70%", fraction: 0.7)])
let proposal = try JSONDecoder().decode(HUDLayoutProposal.self, from: Data(#"{"layout":"focus","emphasizedMetric":"RAM"}"#.utf8))
check("model layout preserves measured data and speech", valid.applying(proposal).metrics.first?.label == "RAM" && valid.applying(proposal).speech == valid.speech)
let invalid = try JSONDecoder().decode(HUDLayoutProposal.self, from: Data(#"{"layout":"focus","emphasizedMetric":"unknown"}"#.utf8))
check("unknown model metric rejected", valid.applying(invalid) == valid)
let quiet = QuietHours(start: 22, end: 7)
check("quiet hours across midnight", quiet.contains(hour: 23) && quiet.contains(hour: 5) && !quiet.contains(hour: 12))
let apps = [InstalledAppRecord(name: "Google Chrome", bundleID: "com.google.Chrome"), .init(name: "Safari", bundleID: "com.apple.Safari")]
check("installed metadata aliases", InstalledApps.resolve("canvas.apps.chrome", in: apps)?.bundleID == "com.google.Chrome")
check("default browser resolution", InstalledApps.resolve("my browser", in: apps, defaultBrowser: "com.apple.Safari")?.name == "Safari")
check("no inferred compound app action", InstalledApps.resolve("Chrome and send email", in: apps) == nil)
let t0 = Date(timeIntervalSince1970: 100)
let first = ConversationMessage(role: .user, content: "Hello", createdAt: t0)
let second = ConversationMessage(role: .assistant, content: "Hello!", createdAt: t0.addingTimeInterval(2))
let conversation = Conversation(messages: [first, second])
let contextual = SessionToolTurn(conversationID: conversation.id, createdAt: t0.addingTimeInterval(1), request: "Show my inbox", response: "Private details", state: .complete, cards: [card])
let unrelated = SessionToolTurn(conversationID: UUID(), request: "Different conversation")
check("unified history orders chat and private tools", UnifiedTranscriptItem.merge(conversation: conversation, toolTurns: [unrelated, contextual]).map(\.id) == [first.id, contextual.id, second.id])
check("tool data is never inserted into persisted chat", conversation.messages.count == 2 && !conversation.messages.contains { $0.content.contains("Private details") })
check("no cross-conversation context", UnifiedTranscriptItem.merge(conversation: Conversation(), toolTurns: [contextual]).isEmpty)
check("no active conversation means no context", UnifiedTranscriptItem.merge(conversation: nil, toolTurns: [contextual]).isEmpty)
let facts = HUDSourceFact.collect([card, valid])
let layoutA = Data(#"{"title":"Devices and system","root":{"kind":"row","children":[{"kind":"ring","ref":"s0.m0"},{"kind":"bars","refs":["s1.m0","s1.m1"]}]}}"#.utf8)
let layoutB = Data(#"{"title":"Device detail","root":{"kind":"stack","children":[{"kind":"metric","ref":"s0.m0"},{"kind":"disclosure","title":"More","children":[{"kind":"table","refs":["s0.m1","s1.m0"]}]}]}}"#.utf8)
let designA = HUDDesign.decode(layoutA, facts: facts, sourceBound: true)
let designB = HUDDesign.decode(layoutB, facts: facts, sourceBound: true)
check("different AI layouts use the same source facts", designA != nil && designB != nil && designA != designB && facts.first(where: { $0.id == "s0.m0" })?.value == "87%")
check("unknown reference rejected", HUDDesign.decode(Data(#"{"title":"Battery","root":{"kind":"ring","ref":"s0.m99"}}"#.utf8), facts: facts, sourceBound: true) == nil)
check("model cannot invent connected measurements", HUDDesign.decode(Data(#"{"title":"Battery","root":{"kind":"metric","text":"100%"}}"#.utf8), facts: facts, sourceBound: true) == nil)
check("unknown action field rejected", HUDDesign.decode(Data(#"{"title":"Test","root":{"kind":"text","ref":"s0.m0","action":"run shell"}}"#.utf8), facts: facts, sourceBound: true) == nil)
check("executable component rejected", HUDDesign.decode(Data(#"{"title":"Test","root":{"kind":"script","text":"run command"}}"#.utf8), facts: [], sourceBound: false) == nil)
check("source-only charts cannot invent trends", HUDDesign.decode(Data(#"{"title":"Trend","root":{"kind":"line","refs":["s1.m0","s1.m1"]}}"#.utf8), facts: facts, sourceBound: true) == nil)
let general = HUDDesign.decode(Data(#"{"title":"Rocket stages","summary":"A three-step process.","root":{"kind":"flow","children":[{"kind":"text","title":"Fuel","text":"Stored energy"},{"kind":"text","title":"Combustion","text":"Hot gas"},{"kind":"text","title":"Thrust","text":"Acceleration"}]}}"#.utf8), facts: [], sourceBound: false)
check("general custom panel needs no existing tool topic", general != nil)
check("general chart validates actual numeric geometry", HUDDesign.decode(Data(#"{"title":"Example chart","summary":"Illustrative values.","root":{"kind":"bars","points":[{"label":"A","value":2},{"label":"B","value":5}]}}"#.utf8), facts: [], sourceBound: false) != nil)
check("invalid plot range rejected", HUDDesign.decode(Data(#"{"title":"Example","summary":"Example","root":{"kind":"bars","points":[{"label":"A","value":100000000000000000000}]}}"#.utf8), facts: [], sourceBound: false) == nil)
let deep = (0..<12).reduce(HUDNode(.text, text: "test")) { node, _ in HUDNode(.stack, children: [node]) }
check("deep recursive layouts rejected", !HUDDesign(title: "Deep", summary: "test", root: deep).valid(facts: [], sourceBound: false))
let fallback = DynamicHUDDocument.fallback(request: "my system and phone", cards: [card, valid])
check("fallback truthful and visibly not model-generated", fallback?.valid == true && fallback?.modelGenerated == false && fallback?.speech.contains("87 percent") == true)
check("route arbitrary popup", HUDRequestIntent.explicitlyVisual("Make me a floating panel comparing programming languages"))
check("route redesign of previous panel", HUDRequestIntent.revision("Make that a chart instead"))
check("natural multi-source graphical request", Set(HUDRequestIntent.contextTopics("Create a dashboard with my iPhone battery, CPU and calendar")) == Set([.phoneBattery, .system, .calendar]))
check("do not route consequential requests to data retrieval", HUDRequestIntent.contextTopics("Send my latest emails").isEmpty)
check("don't assume access to external personal records", HUDRequestIntent.needsUnconnectedPersonalData("Make a chart of my bank transactions"))
check("natural schedule read survives safety gate", HUDRequestIntent.contextTopics("What's on my schedule today?") == [.calendar])
check("structured panel retained only in its session", UnifiedTranscriptItem.merge(conversation: Conversation(), toolTurns: [SessionToolTurn(conversationID: conversation.id, request: "Private panel", document: fallback)]).isEmpty)
let ts = HUDPresentation(topic: .system, speech: "CPU samples", samples: [
    .init(series: "CPU", observedAt: t0, fraction: 0.2), .init(series: "CPU", observedAt: t0.addingTimeInterval(1), fraction: 0.3),
    .init(series: "RAM", observedAt: t0, fraction: 0.5)])
let timed = HUDSourceFact.collect([ts])
check("line plot binds actual ordered samples", HUDDesign.decode(Data(#"{"title":"CPU samples","root":{"kind":"line","refs":["s0.t0","s0.t1"]}}"#.utf8), facts: timed, sourceBound: true) != nil)
check("line plot rejects mixed series", HUDDesign.decode(Data(#"{"title":"Invalid trend","root":{"kind":"line","refs":["s0.t0","s0.t2"]}}"#.utf8), facts: timed, sourceBound: true) == nil)
let q = CalendarQuery.resolve("What is on my calendar tomorrow?", now: t0, calendar: Calendar(identifier: .gregorian))
check("tomorrow uses a separate calendar window", q.start > t0 && q.end > q.start && !q.contains(t0))
check("next appointment uses future range", CalendarQuery.resolve("next appointment", now: t0).nextOnly)
check("valid compound app launch", CompoundDesktopRequest.commands(for: "open Safari then open Notes") == ["open safari","open notes"])
check("compound request blocks destructive clauses", CompoundDesktopRequest.commands(for: "open Safari then delete notes") == nil)
let slot = DeviceRegistration(name: "Waiting")
let device = UUID()
var enrolled = slot; enrolled.deviceID = device
let secondSlot = DeviceRegistration(name: "Second device")
check("unbound enrollment accepts first identity", DeviceRegistration.acceptedIndex(slot: slot.id, device: device, in: [slot]) == 0)
check("enrolled key rejects different installation", DeviceRegistration.acceptedIndex(slot: enrolled.id, device: UUID(), in: [enrolled]) == nil)
check("revoked token cannot submit in-flight report", DeviceRegistration.acceptedIndex(slot: enrolled.id, device: device, in: []) == nil)
check("one installation cannot enroll with two keys", DeviceRegistration.acceptedIndex(slot: secondSlot.id, device: device, in: [enrolled, secondSlot]) == nil)
check("phone battery percent question routes to actual connector", HUDRequestIntent.contextTopics("how many perceny is my hpne") == [.phoneBattery])
check("ordinary phone percentage question routes to actual connector", HUDRequestIntent.contextTopics("How many percent is my iPhone?") == [.phoneBattery])
let videoPlan = DesktopGoalPlan.direct("open youtbe and search for mrbeast")
check("typo-tolerant YouTube compound search", videoPlan?.steps.first?.kind == .searchVideo && videoPlan?.steps.first?.target == "mrbeast")
check("web search preserves punctuation and escapes query", URLComponents(url: DesktopGoalPlan.searchURL("cats & dogs", video: false)!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == "cats & dogs")
check("natural web navigation intent", IntentClassifier.classify("Can you go to YouTube").intent == .computerControl)
check("drawing goal needs semantic planning", DesktopGoalPlan.direct("open google and draw a cat") == nil)
let drawGoal = "open google and draw a cat"
let originalDrawing = Data(##"{"steps":[{"kind":"draw","target":"cat","paths":[{"d":"M 10 10 L 100 10 L 50 60 Z","fill":"#ffcc00","stroke":"#333333","width":2}]}]}"##.utf8)
let drawingPlan = DesktopGoalPlan.decode(originalDrawing, goal: drawGoal)
check("model-generated drawing plan validates", drawingPlan?.steps.first?.kind == .draw && DesktopGoalPlan.drawingHTML(drawingPlan?.steps.first?.paths ?? [])?.contains("<path d=") == true)
let injectedDrawing = Data(##"{"steps":[{"kind":"draw","target":"cat","paths":[{"d":"M 10 10","fill":"url(https://example.com)","stroke":"#333333","width":2}]}]}"##.utf8)
check("drawing cannot embed external assets", DesktopGoalPlan.decode(injectedDrawing, goal: drawGoal) == nil)
check("destructive compound goal never gets automatic browser plan", DesktopGoalPlan.direct("open google and delete my account") == nil)
check("model cannot invent arbitrary website host", DesktopGoalPlan.siteURL("https://notrequested.com", goal: "open google") == nil)
check("explicit host accepted without arbitrary query", DesktopGoalPlan.siteURL("https://example.com", goal: "open example.com")?.host == "example.com")
check("URL injection rejected", DesktopGoalPlan.siteURL("https://example.com?x=secret", goal: "open example.com") == nil)
let wav = VoiceAudio.wav16(samples: [0, 1000, -1000, 0])
check("PCM16 WAV has finalized header and data", wav.count == 52 && VoiceAudio.validWAV(wav))
check("truncated PCM WAV rejected", !VoiceAudio.validWAV(Data(wav.dropLast())))
check("audio meter reflects actual amplitude", VoiceAudio.meter(0) == 0 && VoiceAudio.meter(0.1) > VoiceAudio.meter(0.01))
var retry = BatteryRetry()
for _ in 0..<100 { retry.failed() }
check("battery retry bounded", retry.delay == 120)
retry.succeeded()
check("battery retry reset", retry.delay == 15)
let historicalPhone = PhoneBatterySnapshot(deviceID: UUID(), deviceName: "Phone", percent: 72, charging: true, observedAt: t0)
let historicalCard = historicalPhone.presentation(at: t0.addingTimeInterval(60))
check("stale phone report remains visible without a live gauge", historicalCard.unavailable && historicalCard.metrics.first?.value == "72%" && historicalCard.metrics.first?.fraction == nil && historicalCard.observedAt == t0)
check("personal memory command", PersonalWorkIntent.parse("remember that I prefer Notes") == .remember("I prefer Notes"))
check("natural reminder command", PersonalWorkIntent.parse("remind me in 15 minutes to Check mail") == .reminder(900, "Check mail"))
check("safe app routine accepted", WorkRoutine(name: "work", command: "open Calendar then open Notes") != nil)
check("unsafe routine rejected", WorkRoutine(name: "work", command: "open Calendar then delete files") == nil)
check("mixed explicit plan validates", DesktopGoalPlan.directSequence("open google then open Notes")?.steps.count == 2)
check("file watch rejects traversal", !PersonalJob.safeFilename("../private.pdf"))
check("download categories exclude app installers", DownloadsGrouping.category("installer.dmg") == nil && DownloadsGrouping.category("report.pdf") == "Documents")
var reminder = PersonalJob(kind: .reminder, title: "Check mail", due: t0.addingTimeInterval(60), now: t0)
reminder.evaluate(now: t0.addingTimeInterval(60), fileExists: false)
check("due background reminder marked ready", reminder.state == .ready)
print("\(passed) passed, 0 failed")
var soundPolicy = InterfaceSoundContext()
soundPolicy.foreground = true; soundPolicy.visible = true; soundPolicy.launchFinished = true
check("foreground interface effects after launch", soundPolicy.allowsEffects)
soundPolicy.voiceBusy = true
check("interface sounds never play during mic capture", !soundPolicy.allowsAudio)
let soundScene = LiveSoundScene(available: true, observations: [
    .init(label: "music", confidence: 0.87, observedAt: 99),
    .init(label: "dog_bark", confidence: 0.20, observedAt: 99),
    .init(label: "laughter", confidence: 0.95, observedAt: 80)
])
check("sound scene contains only fresh confident local estimates", soundScene.recent(at: 100).map(\.label) == ["music"])
check("expired sound observations are not described as current", soundScene.recent(at: 110).isEmpty)
check("audio observation command cannot intercept unrelated actions", LiveSoundScene.isQuestion("What can you hear?") && !LiveSoundScene.isQuestion("Call me and tell me what you hear"))

SWIFT
# Platform-neutral core files are compiled here; Keychain-dependent voice preferences
# are exercised by the full Swift package tests on macOS.
swiftc -swift-version 6 $(find Sources/JARVISCore -name '*.swift' ! -name DeviceCrypto.swift ! -name EverywhereProtocol.swift ! -name RemoteWire.swift ! -name VoiceTypes.swift ! -name NativePreferenceStore.swift | sort) "$work/main.swift" -o "$work/test-ambient"
"$work/test-ambient"
