import Foundation

/// Layout policy only; it never authorizes or executes assistant actions.
public enum DeckPopupKind: String, Sendable, Equatable {
    case reply, context, visual, workspace, approval

    public var automaticallyDismisses: Bool {
        self != .workspace && self != .approval
    }

    public func readingSeconds(characterCount: Int) -> Double {
        switch self {
        case .reply: return min(45, max(12, Double(max(0, characterCount)) / 18))
        case .context, .visual: return 45
        case .workspace, .approval: return 0
        }
    }
}

public struct DeckPopupPlacement: Equatable, Sendable {
    public enum Side: Sendable, Equatable { case leading, trailing, below }
    public let side: Side
    public let width: Double
    public let keepOppositeColumn: Bool

    public static func fit(kind: DeckPopupKind, availableWidth: Double) -> Self {
        let width = max(0, availableWidth - 44)
        // Full mail/calendar workspaces require more room than a short reply.
        // At compact sizes stack below a smaller living core.
        if kind == .workspace && width < 900 {
            return .init(side: .below, width: width, keepOppositeColumn: false)
        }
        let desired: Double
        switch kind {
        case .reply: desired = 350
        case .context: desired = 450
        case .visual: desired = 530
        case .approval: desired = 460
        case .workspace: desired = 660
        }
        let keepOpposite = width >= desired + 410 + 208 + 36
        let actual = min(desired, max(0, width - 240 - 18))
        if actual < 260 {
            return .init(side: .below, width: width, keepOppositeColumn: false)
        }
        return .init(side: kind == .context || kind == .visual ? .leading : .trailing,
                     width: actual, keepOppositeColumn: keepOpposite)
    }
}
