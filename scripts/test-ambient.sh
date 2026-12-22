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
print("\(passed) passed, 0 failed")
SWIFT
swiftc -swift-version 6 Sources/JARVISCore/AmbientContracts.swift Sources/JARVISCore/InstalledApps.swift Sources/JARVISCore/Conversation.swift Sources/JARVISCore/WorkspaceIntent.swift Sources/JARVISCore/UnifiedTranscript.swift "$work/main.swift" -o "$work/test-ambient"
"$work/test-ambient"
