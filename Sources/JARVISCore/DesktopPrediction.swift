import Foundation

/// A bounded, symbolic simulation. A change elsewhere on the desktop is never evidence.
public enum DesktopPrediction: Equatable, Sendable {
    case foreground(bundle: String)
    case disabledButton(bundle: String, window: String, label: String, frame: CGRectCodable)
    case observation

    public static func button(label: String, in snapshot: PerceptionSnapshot) -> DesktopPrediction? {
        guard !label.isEmpty, let bundle = snapshot.frontmostAppBundleID, !bundle.isEmpty,
              let window = snapshot.focusedWindowTitle, !window.isEmpty else { return nil }
        let matches = snapshot.elements.filter {
            $0.role == "AXButton" && $0.title?.caseInsensitiveCompare(label) == .orderedSame
        }
        guard matches.count == 1, let element = matches.first, element.isEnabled,
              let frame = element.frame, frame.width > 0, frame.height > 0,
              frame.center.x.isFinite, frame.center.y.isFinite else { return nil }
        return .disabledButton(bundle: bundle, window: window, label: element.title ?? label, frame: frame)
    }

    public func matches(_ snapshot: PerceptionSnapshot) -> Bool {
        switch self {
        case .foreground(let bundle):
            return snapshot.frontmostAppBundleID == bundle
        case .observation:
            return snapshot.frontmostAppBundleID != nil || !snapshot.elements.isEmpty
        case let .disabledButton(bundle, window, label, frame):
            guard snapshot.frontmostAppBundleID == bundle, snapshot.focusedWindowTitle == window else { return false }
            let candidates = snapshot.elements.filter { $0.role == "AXButton" && $0.title == label }
            return candidates.count == 1 && candidates.first?.frame == frame && candidates.first?.isEnabled == false
        }
    }

    public func project(from source: PerceptionSnapshot) -> PerceptionSnapshot {
        var result = source
        switch self {
        case .foreground(let bundle):
            if bundle != source.frontmostAppBundleID {
                result = PerceptionSnapshot(frontmostAppBundleID: bundle)
            }
        case let .disabledButton(_, _, label, frame):
            for index in result.elements.indices where result.elements[index].title == label &&
                result.elements[index].frame == frame && result.elements[index].role == "AXButton" {
                result.elements[index].isEnabled = false
            }
        case .observation: break
        }
        result.notes = ["Hypothetical projection only"]
        result.contentFingerprint = ""
        return result
    }
}
