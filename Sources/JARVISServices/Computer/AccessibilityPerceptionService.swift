import AppKit
import ApplicationServices
import Foundation
import JARVISCore

public protocol Perceiving: Sendable {
    func isAccessibilityTrusted() -> Bool
    func captureSnapshot(maxElements: Int) async throws -> PerceptionSnapshot
}

/// Observes the frontmost app via Accessibility APIs (not pixels alone).
public struct AccessibilityPerceptionService: Perceiving {
    public init() {}

    public func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public func requestTrustPromptIfNeeded() {
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    public func captureSnapshot(maxElements: Int = 80) async throws -> PerceptionSnapshot {
        guard AXIsProcessTrusted() else {
            throw ComputerControlError.accessibilityDenied
        }

        let workspace = NSWorkspace.shared
        let front = workspace.frontmostApplication
        let appName = front?.localizedName
        let bundleID = front?.bundleIdentifier

        var elements: [UIElementSnapshot] = []
        var windowTitle: String?
        var notes: [String] = []

        if let pid = front?.processIdentifier {
            let appElement = AXUIElementCreateApplication(pid)
            if let focusedWindow = copyElementAttribute(appElement, kAXFocusedWindowAttribute as String) {
                windowTitle = copyStringAttribute(focusedWindow, kAXTitleAttribute as String)
                collectElements(
                    from: focusedWindow,
                    appName: appName,
                    into: &elements,
                    max: maxElements,
                    depth: 0
                )
            } else {
                notes.append("No focused window")
                collectElements(
                    from: appElement,
                    appName: appName,
                    into: &elements,
                    max: maxElements,
                    depth: 0
                )
            }
        } else {
            notes.append("No frontmost application")
        }

        let fingerprint = elements
            .prefix(40)
            .map { "\($0.role):\($0.title ?? ""):\($0.value ?? "")" }
            .joined(separator: "|")
        let hash = String(fingerprint.hashValue)

        return PerceptionSnapshot(
            frontmostAppName: appName,
            frontmostAppBundleID: bundleID,
            focusedWindowTitle: windowTitle,
            elements: elements,
            notes: notes,
            contentFingerprint: hash
        )
    }

    private func collectElements(
        from element: AXUIElement,
        appName: String?,
        into elements: inout [UIElementSnapshot],
        max: Int,
        depth: Int
    ) {
        guard elements.count < max, depth < 8 else { return }

        let role = copyStringAttribute(element, kAXRoleAttribute as String) ?? "unknown"
        let title = copyStringAttribute(element, kAXTitleAttribute as String)
        let value: String? = nil // Never collect field values or document contents.
        let desc = copyStringAttribute(element, kAXDescriptionAttribute as String)
        let enabled = copyBoolAttribute(element, kAXEnabledAttribute as String)
        if role == "AXButton", enabled == nil { return }
        let frame = copyFrame(element)

        // Keep interactive / labeled nodes.
        let interestingRoles: Set<String> = [
            "AXButton", "AXTextField", "AXTextArea", "AXCheckBox", "AXRadioButton",
            "AXPopUpButton", "AXMenuItem", "AXLink", "AXSlider", "AXTab",
            "AXStaticText", "AXWindow", "AXToolbar", "AXMenuBarItem"
        ]
        if interestingRoles.contains(role) || title != nil || (value != nil && role.contains("Text")) {
            elements.append(
                UIElementSnapshot(
                    role: role,
                    title: title,
                    value: value,
                    description: desc,
                    isEnabled: enabled ?? false,
                    frame: frame,
                    appName: appName
                )
            )
        }

        guard let children = copyChildren(element) else { return }
        for child in children {
            if elements.count >= max { break }
            collectElements(from: child, appName: appName, into: &elements, max: max, depth: depth + 1)
        }
    }

    func pressVerifiedButton(_ action: ComputerAction) throws {
        guard AXIsProcessTrusted(), let point = action.point, let bundle = action.appBundleID,
              let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == bundle else {
            throw ComputerControlError.permissionDenied("Target application changed or Accessibility unavailable")
        }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success,
              let hit, copyStringAttribute(hit, kAXRoleAttribute as String) == "AXButton",
              copyStringAttribute(hit, kAXTitleAttribute as String) == action.elementLabel,
              copyBoolAttribute(hit, kAXEnabledAttribute as String) == true,
              copyFrame(hit)?.center == point else { throw ComputerControlError.elementNotFound("Button moved or obscured") }
        var pid: pid_t = 0
        guard AXUIElementGetPid(hit, &pid) == .success, pid == app.processIdentifier else {
            throw ComputerControlError.executionFailed("Button owner changed")
        }
        try Task.checkCancellation()
        guard AXUIElementPerformAction(hit, kAXPressAction as CFString) == .success else {
            throw ComputerControlError.executionFailed("Accessibility press rejected")
        }
    }

    private func copyStringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let value else { return nil }
        if let s = value as? String { return s }
        if CFGetTypeID(value) == CFStringGetTypeID() {
            return (value as! CFString) as String
        }
        return nil
    }

    private func copyBoolAttribute(_ element: AXUIElement, _ attribute: String) -> Bool? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let value else { return nil }
        if let b = value as? Bool { return b }
        return nil
    }

    private func copyElementAttribute(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let value else { return nil }
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func copyChildren(_ element: AXUIElement) -> [AXUIElement]? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value)
        guard err == .success, let array = value as? [AXUIElement] else { return nil }
        return array
    }

    private func copyFrame(_ element: AXUIElement) -> CGRectCodable? {
        var posValue: CFTypeRef?
        var sizeValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posValue) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue) == .success,
              let posValue, let sizeValue, CFGetTypeID(posValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID()
        else { return nil }

        var point = CGPoint.zero
        var size = CGSize.zero
        // AXValueGetValue for CGPoint / CGSize
        let posOK = AXValueGetValue(posValue as! AXValue, .cgPoint, &point)
        let sizeOK = AXValueGetValue(sizeValue as! AXValue, .cgSize, &size)
        guard posOK, sizeOK else { return nil }
        return CGRectCodable(x: point.x, y: point.y, width: size.width, height: size.height)
    }
}

/// Test double — no Accessibility permission required.
public struct MockPerceptionService: Perceiving {
    public var snapshot: PerceptionSnapshot

    public init(snapshot: PerceptionSnapshot = PerceptionSnapshot(
        frontmostAppName: "MockApp",
        frontmostAppBundleID: "com.example.mock",
        focusedWindowTitle: "Mock Window",
        elements: [
            UIElementSnapshot(role: "AXButton", title: "OK", isEnabled: true),
            UIElementSnapshot(role: "AXTextField", title: "Search", value: "", isEnabled: true)
        ],
        contentFingerprint: "mock"
    )) {
        self.snapshot = snapshot
    }

    public func isAccessibilityTrusted() -> Bool { true }

    public func captureSnapshot(maxElements: Int) async throws -> PerceptionSnapshot {
        snapshot
    }
}
