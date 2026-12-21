import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import JARVISCore

public protocol ComputerActing: Sendable {
    func execute(_ action: ComputerAction) async throws -> ComputerAction
}

/// Executes discrete computer actions via CGEvent / AppKit.
/// Does **not** mark success without caller verification.
public actor ComputerActionExecutor: ComputerActing {
    public init() {}

    public func execute(_ action: ComputerAction) async throws -> ComputerAction {
        var result = SafetyPolicy.classifyAction(action)
        if result.requiresApproval && result.status == .pending {
            // Caller must set status to approved path; block if still pending approval gate.
            // Orchestrator sets needsApproval before calling execute.
        }
        result.status = .running

        do {
            switch result.kind {
            case .moveMouse:
                try moveMouse(result.point)
            case .click:
                try click(result.point, count: 1)
            case .doubleClick:
                try click(result.point, count: 2)
            case .typeText:
                try typeText(result.text ?? "")
            case .keyShortcut:
                try keyShortcut(keyCode: result.keyCode, modifiers: result.modifiers)
            case .scroll:
                try scroll(delta: result.scrollDelta ?? -3)
            case .activateApp:
                try activateApp(bundleID: result.appBundleID)
            case .focusElement:
                // Best-effort: click element center if frame known via point.
                try click(result.point, count: 1)
            case .wait:
                let ms = Int(result.scrollDelta ?? 300)
                try await Task.sleep(nanoseconds: UInt64(max(50, ms)) * 1_000_000)
            case .observe, .verify:
                break // no input side effect
            }
            // API returned without throw — still unverified until perception check.
            result.status = .unverified
            result.errorMessage = nil
            return result
        } catch let error as ComputerControlError {
            result.status = .failed
            result.errorMessage = error.localizedDescription
            throw error
        } catch {
            result.status = .failed
            result.errorMessage = error.localizedDescription
            throw ComputerControlError.executionFailed(error.localizedDescription)
        }
    }

    private func moveMouse(_ point: ScreenPoint?) throws {
        guard let point else { throw ComputerControlError.executionFailed("Missing mouse point") }
        let p = CGPoint(x: point.x, y: point.y)
        guard let move = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: p,
            mouseButton: .left
        ) else {
            throw ComputerControlError.executionFailed("Could not create mouse-move event")
        }
        move.post(tap: .cghidEventTap)
    }

    private func click(_ point: ScreenPoint?, count: Int) throws {
        if let point {
            try moveMouse(point)
        }
        let p = point.map { CGPoint(x: $0.x, y: $0.y) } ?? CGEvent(source: nil).map { _ in
            // fallback: current position
            var pos = CGPoint.zero
            if let e = CGEvent(source: nil) {
                pos = e.location
            }
            return pos
        }() ?? .zero

        for i in 0..<count {
            guard let down = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseDown,
                mouseCursorPosition: p,
                mouseButton: .left
            ),
            let up = CGEvent(
                mouseEventSource: nil,
                mouseType: .leftMouseUp,
                mouseCursorPosition: p,
                mouseButton: .left
            ) else {
                throw ComputerControlError.executionFailed("Could not create click events")
            }
            down.setIntegerValueField(.mouseEventClickState, value: Int64(i + 1))
            up.setIntegerValueField(.mouseEventClickState, value: Int64(i + 1))
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }

    private func typeText(_ text: String) throws {
        guard !text.isEmpty else { return }
        // Use clipboard paste for unicode reliability.
        let pb = NSPasteboard.general
        let previous = pb.string(forType: .string)
        pb.clearContents()
        pb.setString(text, forType: .string)

        // Cmd+V
        try keyShortcut(keyCode: 9, modifiers: ["command"]) // v = 9

        // Restore clipboard best-effort
        if let previous {
            pb.clearContents()
            pb.setString(previous, forType: .string)
        }
    }

    private func keyShortcut(keyCode: Int?, modifiers: [String]) throws {
        guard let keyCode else {
            throw ComputerControlError.executionFailed("Missing key code")
        }
        var flags: CGEventFlags = []
        for m in modifiers.map({ $0.lowercased() }) {
            switch m {
            case "command", "cmd": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "option", "alt": flags.insert(.maskAlternate)
            case "control", "ctrl": flags.insert(.maskControl)
            default: break
            }
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(keyCode), keyDown: false)
        else {
            throw ComputerControlError.executionFailed("Could not create key events")
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    private func scroll(delta: Double) throws {
        guard let event = CGEvent(
            scrollWheelEvent2Source: nil,
            units: .line,
            wheelCount: 1,
            wheel1: Int32(delta),
            wheel2: 0,
            wheel3: 0
        ) else {
            throw ComputerControlError.executionFailed("Could not create scroll event")
        }
        event.post(tap: .cghidEventTap)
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
        _ = app.activate(options: [.activateIgnoringOtherApps])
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
