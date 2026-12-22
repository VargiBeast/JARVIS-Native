import XCTest
@testable import JARVISCore

final class WorkspaceIntentTests: XCTestCase {
    func testPanelCommands() {
        XCTAssertEqual(WorkspaceIntent.parse("Jarvis, put up my recent emails", hasPanel: false), .show(.mail))
        XCTAssertEqual(WorkspaceIntent.parse("Show my calendar", hasPanel: false), .show(.calendar))
        XCTAssertEqual(WorkspaceIntent.parse("Only unread", hasPanel: true), .unread)
        XCTAssertEqual(WorkspaceIntent.parse("Open the second email", hasPanel: true), .select(1))
        XCTAssertEqual(WorkspaceIntent.parse("Call my phone", hasPanel: false), .callOwner)
        XCTAssertEqual(WorkspaceIntent.parse("Jarvis, can you call me?", hasPanel: false), .callOwner)
        XCTAssertEqual(WorkspaceIntent.parse("Give me a call", hasPanel: false), .callOwner)
    }
    func testNonCommandsDoNotTriggerTools() {
        XCTAssertNil(WorkspaceIntent.parse("Do not call my phone", hasPanel: true))
        XCTAssertNil(WorkspaceIntent.parse("Delete my emails", hasPanel: true))
        XCTAssertNil(WorkspaceIntent.parse("Refresh", hasPanel: false))
        XCTAssertNil(WorkspaceIntent.parse("Tell me how to call my phone", hasPanel: false))
    }
}
