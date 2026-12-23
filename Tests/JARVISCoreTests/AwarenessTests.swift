import Foundation
import Testing
@testable import JARVISCore

@Test func awarenessOffersMeetingHelpWhenPresentationIsClosed() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let snapshot = AwarenessSnapshot(
        now: now,
        events: [.init(id: "1", title: "Design review", startsAt: now.addingTimeInterval(8 * 60))],
        frontmostApp: "Safari"
    )
    let offer = AwarenessEngine.propose(snapshot, learning: .init(), preferences: .init())
    #expect(offer?.category == .calendar)
    #expect(offer?.speech.contains("Design review") == true)
}

@Test func awarenessStaysQuietInMeetingsFocusSharingAndQuietHours() {
    let base = AwarenessSnapshot(memoryUsedFraction: 0.96, heaviestApp: "Chrome")
    #expect(AwarenessEngine.quietReason(base, learning: .init(), preferences: .init()) == nil)
    var meeting = base; meeting.inMeeting = true
    #expect(AwarenessEngine.quietReason(meeting, learning: .init(), preferences: .init()) != nil)
    var focus = base; focus.focusActive = true
    #expect(AwarenessEngine.quietReason(focus, learning: .init(), preferences: .init()) != nil)
    var sharing = base; sharing.screenSharing = true
    #expect(AwarenessEngine.quietReason(sharing, learning: .init(), preferences: .init()) != nil)
    var quiet = base; quiet.quietHours = true
    #expect(AwarenessEngine.quietReason(quiet, learning: .init(), preferences: .init()) != nil)
}

@Test func awarenessRateLimitAndNotNowAreHonored() {
    let now = Date()
    #expect(AwarenessEngine.rateLimited(now: now, lastSpoke: now.addingTimeInterval(-60), spokenInLastHour: 1, preferences: .init()) != nil)
    #expect(AwarenessEngine.rateLimited(now: now, lastSpoke: now.addingTimeInterval(-900), spokenInLastHour: 1, preferences: .init()) == nil)
    #expect(AwarenessEngine.rateLimited(now: now, lastSpoke: nil, spokenInLastHour: 4, preferences: .init()) != nil)
    #expect(AwarenessEngine.reply(from: "ikke nå") == .notNow)
    #expect(AwarenessEngine.reply(from: "not now") == .notNow)
    var learning = AwarenessLearning()
    learning.record(.notNow, category: .system, now: now)
    #expect(learning.snoozedUntil != nil)
    let snapshot = AwarenessSnapshot(now: now, memoryUsedFraction: 0.97, heaviestApp: "Chrome")
    #expect(AwarenessEngine.quietReason(snapshot, learning: learning, preferences: .init()) != nil)
}

@Test func awarenessLearningRaisesYesAndLowersNo() {
    var learning = AwarenessLearning()
    let start = learning.score(for: .calendar)
    learning.record(.yes, category: .calendar)
    #expect(learning.score(for: .calendar) > start)
    learning.record(.no, category: .calendar)
    learning.record(.no, category: .calendar)
    learning.record(.no, category: .calendar)
    #expect(learning.score(for: .calendar) < start)
}

@Test func memoryRelevancePrefersFreshMatchingNotesAndResolvesConflicts() {
    let now = Date()
    let fresh = MemoryItem(title: "Studio lighting", content: "Warm lamps in the studio", updatedAt: now)
    let stale = MemoryItem(title: "Old trip", content: "Packed for Bergen", updatedAt: now.addingTimeInterval(-200 * 24 * 60 * 60))
    let recalled = MemoryRelevance.recall(query: "studio lamps", items: [fresh, stale], now: now)
    #expect(recalled.map(\.title) == ["Studio lighting"])
    let older = MemoryItem(title: "Coffee", content: "Black", updatedAt: now.addingTimeInterval(-100))
    let newer = MemoryItem(title: "Coffee", content: "Oat milk", updatedAt: now)
    #expect(MemoryRelevance.resolveConflicts([older, newer]).first?.content == "Oat milk")
}

@Test func agentRecoveryBuildsUndoAndPostconditions() {
    let open = AgentStep(tool: .openApp, arguments: ["app": "Keynote"])
    let checkpoint = AgentRecovery.checkpoint(open)
    #expect(checkpoint.postcondition.contains("Keynote"))
    #expect(AgentRecovery.undoPlan(completed: [checkpoint]).count == 1)
    let undo = AgentStep(tool: .files, arguments: ["action": "restore"])
    let outcomes = [AgentOutcome("a", undo: undo), AgentOutcome("b"), AgentOutcome("c", succeeded: false, undo: undo)]
    #expect(AgentRecovery.undoPlan(outcomes: outcomes) == [undo])
}

@Test func localInterpreterBenchmarkStaysFast() {
    let phrases = ["Har jeg noe i morgen?", "open Chrome", "hva skjer i morra", "am I free tomorrow morning"]
    let started = Date()
    for _ in 0..<50 { _ = LatencyBenchmark.interpretMilliseconds(phrases) }
    #expect(Date().timeIntervalSince(started) < 2)
}

@Test func previewUpdatesStayOptInByDefault() {
    let suite = "jarvis.tests.previews.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(!NativePreferenceStore(defaults: defaults).includePreviewUpdates)
}
