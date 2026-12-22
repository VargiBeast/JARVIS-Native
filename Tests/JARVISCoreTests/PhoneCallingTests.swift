import XCTest
import JARVISServices

final class PhoneCallingTests: XCTestCase {
    func testFreeSIPAccountNormalization() throws {
        let c = try PhoneCallConfiguration(account:"sip:jarvis@sip.linphone.org",owner:"owner@sip.linphone.org",password:"fixture",pin:"123456")
        XCTAssertEqual(c.account,"jarvis")
        XCTAssertEqual(c.owner,"owner")
    }
    func testCannotDialCarrierOrArbitrarySIPURI() {
        for owner in ["+4712345678","owner@another.example","owner@sip.linphone.org;transport=udp","jarvis"] {
            XCTAssertThrowsError(try PhoneCallConfiguration(account:"jarvis",owner:owner,password:"fixture",pin:"123456"))
        }
    }
    func testRejectsMissingCredentialsAndShortPIN() {
        XCTAssertThrowsError(try PhoneCallConfiguration(account:"jarvis",owner:"owner",password:"",pin:"123456"))
        XCTAssertThrowsError(try PhoneCallConfiguration(account:"jarvis",owner:"owner",password:"fixture",pin:"123"))
    }
}
