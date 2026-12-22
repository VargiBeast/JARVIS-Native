import XCTest
@testable import JARVISCore
import Foundation

final class AmbientTests: XCTestCase {
    func testDoubleClapAndCooldown() {
        var detector = ClapDetector(sensitivity: 1, maximumGap: 0.75)
        XCTAssertFalse(detector.ingest(peak: 0.8, rms: 0.1, at: 0))
        XCTAssertFalse(detector.ingest(peak: 0.015, rms: 0.004, at: 0.03))
        XCTAssertFalse(detector.ingest(peak: 0.8, rms: 0.1, at: 0.35))
        XCTAssertTrue(detector.ingest(peak: 0.015, rms: 0.004, at: 0.38))
        XCTAssertFalse(detector.ingest(peak: 0.8, rms: 0.1, at: 0.65))
        XCTAssertFalse(detector.ingest(peak: 0.015, rms: 0.004, at: 0.68))
    }

    func testSustainedNoiseRejected() {
        var detector = ClapDetector(sensitivity: 1)
        for index in 0..<200 {
            XCTAssertFalse(detector.ingest(peak: 0.8, rms: 0.4, at: Double(index) * 0.02))
        }
    }
    func testCompoundContext() {
        XCTAssertEqual(AmbientIntent.topics(for: "Good morning Jarvis, how much battery does my phone have and tell me about my latest emails?"), [.phoneBattery, .mail])
        XCTAssertEqual(AmbientIntent.topics(for: "What's on my calendar today?"), [.calendar])
        XCTAssertEqual(AmbientIntent.topics(for: "Delete my recent emails"), [])
        XCTAssertEqual(AmbientIntent.topics(for: "Open Chrome and send an email"), [])
    }
    func testStalePhoneDoesNotExposeBattery() {
        let date = Date()
        let phone = PhoneBatterySnapshot(deviceID: UUID(), deviceName: "My iPhone", percent: 76, charging: true, observedAt: date)
        let fresh = phone.presentation(at: date)
        XCTAssertTrue(fresh.valid)
        XCTAssertEqual(fresh.metrics.first?.value, "76%")
        XCTAssertTrue(fresh.speech.contains("76 percent"))
        XCTAssertTrue(phone.presentation(at: date.addingTimeInterval(46)).unavailable)
    }
    func testValidateMetricsAndLayout() throws {
        let good = HUDPresentation(topic: .system, speech: "CPU 12 percent", metrics: [.init("CPU","12%",fraction: 0.12), .init("RAM","50%",fraction: 0.5)])
        XCTAssertTrue(good.valid)
        let valid = try JSONDecoder().decode(HUDLayoutProposal.self, from: Data(#"{"layout":"focus","emphasizedMetric":"RAM"}"#.utf8))
        let focused = good.applying(valid)
        XCTAssertEqual(focused.metrics.first?.label, "RAM")
        XCTAssertEqual(focused.speech, good.speech)
        let bad = try JSONDecoder().decode(HUDLayoutProposal.self, from: Data(#"{"layout":"focus","emphasizedMetric":"Fake battery"}"#.utf8))
        XCTAssertEqual(good.applying(bad), good)
        XCTAssertFalse(HUDPresentation(topic: .system, speech: "bad", metrics: [.init("CPU","140%",fraction: 1.4)]).valid)
    }
    func testQuietHoursCrossMidnight() {
        let quiet = QuietHours(start: 22, end: 7)
        XCTAssertTrue(quiet.contains(hour: 23)); XCTAssertTrue(quiet.contains(hour: 6))
        XCTAssertFalse(quiet.contains(hour: 7)); XCTAssertFalse(quiet.contains(hour: 12))
    }
    func testInstalledAppMetadata() {
        let apps = [InstalledAppRecord(name: "Google Chrome", bundleID: "com.google.Chrome"), .init(name: "Safari", bundleID: "com.apple.Safari")]
        XCTAssertEqual(InstalledApps.resolve("canvas.apps.chrome", in: apps)?.name, "Google Chrome")
        XCTAssertEqual(InstalledApps.resolve("my browser", in: apps, defaultBrowser: "com.apple.Safari")?.name, "Safari")
        XCTAssertNil(InstalledApps.resolve("Chrome and click Buy", in: apps))
    }
    func testEncryptedBatteryRejectsReplayAndWrongSecret() throws {
        let key = try DevicePairing.newSecret(), challenge = try DevicePairing.challenge()
        let report = PhoneBatterySnapshot(deviceID: UUID(), deviceName: "Test Phone", percent: 87, charging: false)
        let sealed = try DevicePairing.seal(report, challenge: challenge, secret: key)
        XCTAssertEqual(try DevicePairing.open(sealed, challenge: challenge, secret: key), report)
        XCTAssertThrowsError(try DevicePairing.open(sealed, challenge: DevicePairing.challenge(), secret: key))
        XCTAssertThrowsError(try DevicePairing.open(sealed, challenge: challenge, secret: DevicePairing.newSecret()))
        let ack = try DevicePairing.acknowledgement(challenge: challenge, secret: key)
        XCTAssertTrue(DevicePairing.verifyAcknowledgement(ack, challenge: challenge, secret: key))
        XCTAssertFalse(DevicePairing.verifyAcknowledgement(ack, challenge: try DevicePairing.challenge(), secret: key))
        var corrupt = sealed; corrupt[corrupt.startIndex] ^= 1
        XCTAssertThrowsError(try DevicePairing.open(corrupt, challenge: challenge, secret: key))
    }
}
