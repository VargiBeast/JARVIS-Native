import Foundation
import Testing
@testable import JARVISCore

@Test func liveSoundSceneRejectsLowConfidenceStaleAndUnboundedResults() {
    let scene = LiveSoundScene(available: true, observations: [
        .init(label: "music", confidence: 0.91, observedAt: 98),
        .init(label: "dog_bark", confidence: 0.83, observedAt: 99),
        .init(label: "dog_bark", confidence: 0.70, observedAt: 97),
        .init(label: "laughter", confidence: 0.30, observedAt: 99),
        .init(label: "door", confidence: 0.99, observedAt: 80),
        .init(label: "future", confidence: 0.99, observedAt: 101),
        .init(label: "invalid", confidence: .nan, observedAt: 99)
    ])
    #expect(scene.recent(at: 100).map(\.label) == ["music", "dog_bark"])
    #expect(scene.report(at: 100).contains("dog bark"))
    #expect(scene.report(at: 110).contains("haven't recognized"))
    #expect(LiveSoundScene(available: false).report(at: 100).contains("unavailable"))
    #expect(LiveSoundScene.isQuestion("What can you hear?"))
    #expect(!LiveSoundScene.isQuestion("Call me and tell me what you hear"))
}
