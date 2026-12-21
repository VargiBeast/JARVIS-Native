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
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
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
            windowTitle = copyStringAttribute(appElement, kAXFocusedWindowAttribute as String)
                .flatMap { windowRef -> String? in
                    // windowRef is an AXUIElement via attribute — handled below
                    nil
                }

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
        let value = copyStringAttribute(element, kAXValueAttribute as String)
        let desc = copyStringAttribute(element, kAXDescriptionAttribute as String)
        let enabled = copyBoolAttribute(element, kAXEnabledAttribute as String) ?? true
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
                    isEnabled: enabled,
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
        // AXUIElement is a CFType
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
              let posValue, let sizeValue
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
