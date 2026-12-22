import Foundation
import Testing
@testable import JARVISCore
@testable import JARVISServices

@Test func pcmWAVIsFinalizedAndValidated() {
    let wav = VoiceAudio.wav16(samples: [0, 32000, -32000, 0])
    #expect(wav.count == 52)
    #expect(VoiceAudio.validWAV(wav))
    #expect(!VoiceAudio.validWAV(Data(wav.dropLast())))
    #expect(!VoiceAudio.validWAV(Data(repeating: 0, count: 60)))
    #expect(VoiceAudio.wav16(samples: []).isEmpty)
    #expect(VoiceAudio.meter(0) == 0)
    #expect(VoiceAudio.meter(0.1) > VoiceAudio.meter(0.01))
}

@Test func phoneBackoffBoundAndReset() {
    var retry = BatteryRetry()
    #expect(retry.delay == 15)
    retry.failed()
    let first = retry.delay
    retry.failed()
    #expect(retry.delay > first)
    for _ in 0..<100 { retry.failed() }
    #expect(retry.delay == 120)
    retry.succeeded()
    #expect(retry.delay == 15)
}

@Test func phoneStaleReadingPreservesTimestampWithoutLiveGauge() {
    let now = Date(timeIntervalSince1970: 1000)
    let report = PhoneBatterySnapshot(deviceID: UUID(), deviceName: "Phone", percent: 72, charging: true, observedAt: now)
    let fresh = report.presentation(at: now)
    let stale = report.presentation(at: now.addingTimeInterval(60))
    #expect(fresh.metrics.first?.fraction == 0.72)
    #expect(stale.unavailable)
    #expect(stale.observedAt == now)
    #expect(stale.metrics.first?.value == "72%")
    #expect(stale.metrics.first?.fraction == nil)
    #expect(stale.speech.contains("stale"))
    #expect(report.presentation(at: now, forceStale: true).unavailable)
    #expect(!report.isCurrent(at: now.addingTimeInterval(-60)))
}

@Test func localFallbackChainPreservesConsentAndAvoidsDuplicates() {
    var config = VoiceConfiguration(primaryTTS: .fishAudio, fallbackTTS: .system)
    #expect(config.speechChain(allowFish: true) == [.fishAudio, .kokoro, .system])
    #expect(config.speechChain(allowFish: false) == [.kokoro, .system])
    config.primaryTTS = .system
    config.fallbackTTS = .fishAudio
    #expect(config.speechChain(allowFish: false) == [.system, .kokoro])
}

@Test func diagnosticsPersistTypedEventsAndCorrelateSessions() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let log = DiagnosticLog(directory: directory)
    let session = UUID()
    log.record(.microphoneStarting, session: session)
    log.record(.microphoneReady, session: session, value: 48000, secondary: 1)
    log.record(.recognitionError, .error, session: session)
    let snapshot = await log.snapshot()
    #expect(snapshot.events.count == 3)
    #expect(snapshot.events.allSatisfy { $0.session == session })
    #expect(!snapshot.storageError)
    let restored = await DiagnosticLog(directory: directory).snapshot()
    #expect(restored.events.count == 3)
    let exported = try await log.export()
    let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
    #expect(try decoder.decode([DiagnosticEvent].self, from: exported).count == 3)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["JARVIS_VERIFY_KOKORO"] == "1"))
func actualOfflineKokoroServiceGeneratesPCM() async throws {
    let service = KokoroService()
    let (data, type) = try await service.synthesize(text: "JARVIS local speech is ready.", configuration: VoiceConfiguration())
    #expect(type == "audio/wav")
    #expect(VoiceAudio.validWAV(data))
    #expect(data.count > 4800)
}
