import Foundation
import JARVISCore
#if os(macOS)
import AppKit
import ApplicationServices
#endif

/// Records a demonstrated task as semantic steps rather than raw coordinates.
@MainActor
public final class TeachModeService {
    public private(set) var recording = false
    public private(set) var steps: [SkillStep] = []
    public private(set) var narration: [String] = []
    #if os(macOS)
    private var monitor: Any?
    #endif

    public init() {}

    public func start() {
        recording = true
        steps = []
        narration = []
        #if os(macOS)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
            Task { @MainActor in self?.capture(event) }
        }
        #endif
    }

    public func note(_ text: String) {
        guard recording else { return }
        narration.append(text)
        steps.append(.init(intent: "narration", narration: text))
    }

    public func stop(named name: String? = nil) -> LearnedSkill {
        recording = false
        #if os(macOS)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        #endif
        let spoken = narration.joined(separator: " ")
        let skillName = name?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            ?? LearnedSkill.suggestedName(from: spoken, steps: steps)
        return LearnedSkill(name: skillName, summary: spoken.isEmpty ? "Demonstrated task" : spoken, steps: steps)
    }

    #if os(macOS)
    private func capture(_ event: NSEvent) {
        guard recording else { return }
        let app = NSWorkspace.shared.frontmostApplication
        if event.type == .leftMouseDown {
            let point = NSEvent.mouseLocation
            var label: String?
            var role: String?
            if AXIsProcessTrusted() {
                var hit: AXUIElement?
                // Cocoa origin is bottom-left; AX uses top-left.
                let screenHeight = NSScreen.main?.frame.height ?? 0
                let axPoint = CGPoint(x: point.x, y: screenHeight - point.y)
                if AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(axPoint.x), Float(axPoint.y), &hit) == .success, let hit {
                    var title: AnyObject?
                    var roleValue: AnyObject?
                    AXUIElementCopyAttributeValue(hit, kAXTitleAttribute as CFString, &title)
                    AXUIElementCopyAttributeValue(hit, kAXRoleAttribute as CFString, &roleValue)
                    label = title as? String
                    role = roleValue as? String
                }
            }
            steps.append(.init(
                intent: "click",
                appBundleID: app?.bundleIdentifier,
                appName: app?.localizedName,
                elementRole: role,
                elementLabel: label,
                fallbackPoint: ScreenPoint(x: point.x, y: point.y)
            ))
        } else if event.type == .keyDown, let chars = event.characters, !chars.isEmpty,
                  event.modifierFlags.isDisjoint(with: [.command, .control]) {
            // Merge a run of keys into one step so replay types the phrase once.
            if let last = steps.last, last.intent == "type", last.appBundleID == app?.bundleIdentifier {
                let typed = last.typedText ?? ""
                steps[steps.count - 1].typedText = chars == "\u{7F}" ? String(typed.dropLast()) : typed + chars
                return
            }
            guard chars != "\u{7F}" else { return }
            steps.append(.init(intent: "type", appBundleID: app?.bundleIdentifier, appName: app?.localizedName, typedText: chars))
        }
    }
    #endif
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
