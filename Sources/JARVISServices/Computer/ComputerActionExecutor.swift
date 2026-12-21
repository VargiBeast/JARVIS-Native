import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import JARVISCore

public protocol ComputerActing: Sendable {
    func execute(_ action: ComputerAction) async throws -> ComputerAction
}

/// Executes reviewed AX presses and allowlisted AppKit activation.
/// Does **not** mark success without caller verification.
public actor ComputerActionExecutor: ComputerActing {
    public init() {}

    public func execute(_ action: ComputerAction) async throws -> ComputerAction {
        guard [.observe, .verify].contains(action.kind) else {
            throw ComputerControlError.needsApproval("Route desktop input through the orchestrator")
        }
        var result = action
        result.status = .unverified
        return result
    }

    // Status is observable data, never an authorization token.
    func executeAuthorized(_ permit: AuthorizedDesktopAction) async throws -> ComputerAction {
        var result = permit.action
        try Task.checkCancellation()
        switch result.kind {
        case .click:
            try AccessibilityPerceptionService().pressVerifiedButton(result)
        case .activateApp:
            try activateApp(bundleID: result.appBundleID)
        default:
            throw ComputerControlError.unsupported("No verified executor for this action")
        }
        result.status = .unverified
        return result
    }

    private func activateApp(bundleID: String?) throws {
        guard let bundleID, !bundleID.isEmpty else {
            throw ComputerControlError.executionFailed("Missing app bundle id")
        }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            // Try launch
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            if let url {
                let config = NSWorkspace.OpenConfiguration()
                NSWorkspace.shared.openApplication(at: url, configuration: config)
                return
            }
            throw ComputerControlError.executionFailed("App not running: \(bundleID)")
        }
        _ = app.activate(options: [])
    }
}

/// Deterministic mock for tests — never touches the real input system.
public actor MockComputerActionExecutor: ComputerActing {
    public private(set) var executed: [ComputerAction] = []
    public var shouldFail = false

    public init() {}

    public func execute(_ action: ComputerAction) async throws -> ComputerAction {
        var a = action
        if shouldFail {
            a.status = .failed
            a.errorMessage = "Mock failure"
            executed.append(a)
            throw ComputerControlError.executionFailed("Mock failure")
        }
        a.status = .unverified
        executed.append(a)
        return a
    }
}
