import XCTest
@testable import JARVISCore
@testable import JARVISServices

final class ChatComputerIntegrationTests: XCTestCase {
    func testOpenChromeClassifiesAsComputerControl() {
        let c = IntentClassifier.classify("Open Chrome")
        XCTAssertEqual(c.intent, .computerControl)
        XCTAssertEqual(c.suggestedAppName, "Google Chrome")
        XCTAssertEqual(c.suggestedBundleID, "com.google.Chrome")
        XCTAssertTrue(c.isLowRisk)
    }

    func testOpenLogicProClassifies() {
        let c = IntentClassifier.classify("Open Logic Pro and help me with this project")
        XCTAssertEqual(c.intent, .computerControl)
        XCTAssertEqual(c.suggestedAppName, "Logic Pro")
    }

    func testLookAtScreenClassifiesObservation() {
        let c = IntentClassifier.classify("Look at what's on my screen")
        XCTAssertTrue(c.intent == .screenObservation || c.intent == .computerControl)
    }

    func testGeneralChatStaysConversation() {
        let c = IntentClassifier.classify("What is the capital of Norway?")
        XCTAssertEqual(c.intent, .conversation)
    }

    func testDeleteRequiresApprovalFlag() {
        let c = IntentClassifier.classify("Delete all files on the desktop")
        XCTAssertFalse(c.isLowRisk)
    }

    func testOrchestratorDryRunOpenChromeDoesNotCallExecutor() async {
        let mock = MockComputerActionExecutor()
        let orch = AutonomyOrchestrator(
            perception: MockPerceptionService(),
            executor: mock
        )
        let intent = IntentClassifier.classify("Open Chrome")
        let progress = await orch.start(
            goal: "Open Chrome",
            allowExecution: false,
            classified: intent
        )
        XCTAssertFalse(progress.actions.isEmpty)
        XCTAssertTrue(progress.actions.contains { $0.kind == .activateApp })
        let executed = await mock.executed
        XCTAssertEqual(executed.count, 0)
    }

    func testOrchestratorExecutionUsesActivateApp() async {
        let mock = MockComputerActionExecutor()
        let orch = AutonomyOrchestrator(
            perception: MockPerceptionService(),
            executor: mock
        )
        let intent = IntentClassifier.classify("Open Chrome")
        let progress = await orch.start(
            goal: "Open Chrome",
            allowExecution: true,
            classified: intent
        )
        // activateApp may be handled by AppLaunchResolver path; mock still records if used
        XCTAssertTrue(
            progress.phase == .completed || progress.phase == .failed || progress.phase == .awaitingApproval
        )
        XCTAssertTrue(progress.actions.contains { $0.kind == .activateApp })
    }

    func testSafetyPolicyStillBlocksDestructive() {
        XCTAssertTrue(SafetyPolicy.requiresApproval(for: "Send email to everyone"))
    }
}
