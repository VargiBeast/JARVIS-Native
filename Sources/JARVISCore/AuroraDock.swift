import Foundation

/// Registration of the last half second of Aurora with CommandCore.
/// Both values describe the luminous particle shell, excluding the halo.
public enum AuroraDock {
    public static func pose(viewport: CGSize, target: CGRect?, shellShare: CGFloat = 0.62) -> (scale: CGFloat, offset: CGSize) {
        let side = min(viewport.width, viewport.height)
        guard side > 0, let target, target.width > 0, target.height > 0,
              CGRect(origin: .zero, size: viewport).contains(CGPoint(x: target.midX, y: target.midY))
        else { return (1, .zero) }
        let shell = min(target.width, target.height) * shellShare
        let scale = min(2.6, max(0.75, shell / (side * 0.175)))
        return (scale, CGSize(width: target.midX - viewport.width / 2,
                              height: target.midY - viewport.height / 2))
    }
}
