import Foundation
import Testing
@testable import JARVISCore

@Test func measuresTempoBassAndTheDrop() throws {
    let rate = 16_000.0
    var samples = [Float](repeating: 0, count: Int(rate * 12))
    // A 120 BPM low thump that becomes much louder after six seconds.
    for beat in 0..<24 {
        let start = Int(Double(beat) * 0.5 * rate), gain: Float = beat < 12 ? 0.08 : 0.8
        for index in 0..<2400 where start + index < samples.count {
            samples[start + index] = gain * Float(sin(2 * .pi * 60 * Double(index) / rate) * exp(-Double(index) / 700))
        }
    }
    let sense = try #require(SoundSense.measure(samples, rate: rate))
    #expect(abs((sense.tempo ?? 0) - 120) < 4)
    #expect(sense.bass > sense.treble && sense.bass > 0.5)
    #expect(abs((sense.riseAt ?? 0) - 6) < 0.6)
    #expect(SoundSense.measure([0, 0], rate: rate) == nil)
}

@Test func pausesWhileThinkingAreNotTheEnd() {
    for text in ["open the", "remind me to call mom and", "um", "so,", "åpne den"] {
        #expect(!SpeechEnd.looksComplete(text), "\(text)")
    }
    for text in ["open Chrome", "hva er klokka?", "draw a dog."] { #expect(SpeechEnd.looksComplete(text), "\(text)") }
}

@Test func sentencesAreSpokenOnceAndInOrder() {
    var feed = SentenceFeed()
    #expect(feed.push("The answer is 3.", isFinal: false).isEmpty)
    #expect(feed.push("The answer is 3.5 meters. Then", isFinal: false) == ["The answer is 3.5 meters."])
    #expect(feed.push("The answer is 3.5 meters. Then you turn left. ", isFinal: false) == ["Then you turn left."])
    #expect(feed.push("The answer is 3.5 meters. Then you turn left. Done", isFinal: true) == ["Done"])
    #expect(feed.push("The answer is 3.5 meters. Then you turn left. Done", isFinal: true).isEmpty)
}

@Test func onlyASustainedVoiceOverTheEchoInterrupts() {
    var echo = BargeInDetector(), voice = BargeInDetector(), click = BargeInDetector()
    var echoed = false, spoke = false, clicked = false
    for step in 0..<50 {
        echoed = echo.ingest(level: 0.02, seconds: 0.04) || echoed
        spoke = voice.ingest(level: step < 15 ? 0.01 : 0.12, seconds: 0.04) || spoke
        clicked = click.ingest(level: step == 20 ? 0.5 : 0.01, seconds: 0.04) || clicked
    }
    #expect(!echoed && spoke && !clicked)
}

@Test func soundNotesSkipSpeechAndRepeats() {
    var notes = SoundNotes()
    let scene = LiveSoundScene(available: true, observations: [.init(label: "door_bell", confidence: 0.9, observedAt: 10), .init(label: "speech", confidence: 0.99, observedAt: 10)])
    notes.add(scene, at: 10, clock: "12:00"); notes.add(scene, at: 11, clock: "12:00")
    #expect(notes.notes == ["12:00 Heard what sounds like door bell."])
}
