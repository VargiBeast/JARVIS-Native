import Foundation
import XCTest
@testable import JARVISServices

final class PhoneCallingTests: XCTestCase {
    private let account = "AC" + String(repeating: "a", count: 32)
    private func fixture() throws -> PhoneCallConfiguration {
        try PhoneCallConfiguration(account: account, token: "fake-test-value", from: "+1 (202) 555-0100", to: "+47 1234 5678")
    }

    func testEnvironmentAndNumberValidation() throws {
        XCTAssertNil(try PhoneCallConfiguration.environment([:]))
        XCTAssertThrowsError(try PhoneCallConfiguration.environment(["TWILIO_ACCOUNT_SID": account]))
        let c = try fixture()
        XCTAssertEqual(c.from, "+12025550100")
        XCTAssertEqual(c.to, "+4712345678")
        for input in ["", "+004712345678", "12345678", "+47 1234 5678 ext 1", "+12025550100", "+4712345678&To=123"] {
            XCTAssertThrowsError(try PhoneCallConfiguration(account: account, token: "fixture", from: c.from, to: input))
        }
        XCTAssertThrowsError(try PhoneCallConfiguration(account: account + "/other", token: "fixture", from: c.from, to: c.to))
        XCTAssertThrowsError(try PhoneCallConfiguration(account: account, token: "  ", from: c.from, to: c.to))
    }

    func testConnectionCheckNeverPostsOrIncludesDestination() throws {
        let c = try fixture()
        let request = try PhoneCallService.request(c, checkOnly: true)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertNil(request.httpBody)
        XCTAssertEqual(request.url?.absoluteString, "https://api.twilio.com/2010-04-01/Accounts/\(account)/IncomingPhoneNumbers.json?PhoneNumber=%2B12025550100")
        let voice = Data(#"{"incoming_phone_numbers":[{"phone_number":"+12025550100","capabilities":{"voice":true}}]}"#.utf8)
        XCTAssertNoThrow(try PhoneCallService.validate(voice, status: 200, checking: c.from))
        XCTAssertThrowsError(try PhoneCallService.validate(voice, status: 200, checking: c.to))
        let noVoice = Data(#"{"incoming_phone_numbers":[{"phone_number":"+12025550100","capabilities":{"voice":false}}]}"#.utf8)
        XCTAssertThrowsError(try PhoneCallService.validate(noVoice, status: 200, checking: c.from))
    }

    func testCallPOSTIsFixedAndEscapesPlus() throws {
        let c = try fixture()
        let request = try PhoneCallService.request(c, checkOnly: false)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.host, "api.twilio.com")
        XCTAssertEqual(request.url?.lastPathComponent, "Calls.json")
        let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        XCTAssertTrue(body.hasPrefix("To=%2B4712345678&From=%2B12025550100&Twiml="))
        XCTAssertTrue(body.contains("%3CSay%3E"))
        XCTAssertFalse(body.contains("fake-test-value"))
        XCTAssertTrue(body.hasSuffix("&Timeout=25"))
    }

    func testRemoteVoiceConnectsToWebhook() throws {
        let c = try fixture()
        let endpoint = try XCTUnwrap(URL(string: "https://jarvis.example/voice/out"))
        let request = try PhoneCallService.request(c, checkOnly: false, webhook: endpoint)
        let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
        XCTAssertTrue(body.contains("Url=https%3A%2F%2Fjarvis.example%2Fvoice%2Fout"))
        XCTAssertTrue(body.contains("Method=POST"))
        XCTAssertFalse(body.contains("Twiml="))
    }
    func testProviderOutcomesAreSanitized() throws {
        let sid = "CA" + String(repeating: "b", count: 32)
        for state in ["queued", "failed", "canceled", "busy"] {
            let bytes = try JSONSerialization.data(withJSONObject: ["sid": sid, "status": state])
            if state == "queued" { XCTAssertNoThrow(try PhoneCallService.validate(bytes, status: 201, checking: nil)) }
            else { XCTAssertThrowsError(try PhoneCallService.validate(bytes, status: 201, checking: nil)) }
        }
        XCTAssertThrowsError(try PhoneCallService.validate(Data(), status: 200, checking: nil))
        for code in [20003, 21215, 21219, 21212, 21211, 20429, 99999] {
            let bytes = try JSONSerialization.data(withJSONObject: ["code": code, "message": "private-provider-body"] as [String: Any])
            XCTAssertThrowsError(try PhoneCallService.validate(bytes, status: 400, checking: nil)) { error in
                XCTAssertTrue(error.localizedDescription.contains(String(code)))
                XCTAssertFalse(error.localizedDescription.contains("private-provider-body"))
            }
        }
    }
}
