import SwiftUI

/// Reusable translucent panel used throughout the interface.
/// Prefers native Liquid Glass; falls back to Material on older macOS.
struct GlassPanel<Content: View>: View {
    var cornerRadius: CGFloat = JARVISTheme.Radius.lg
    var padding: CGFloat = JARVISTheme.Spacing.md
    var tint: Color? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        GlassSurface(cornerRadius: cornerRadius, padding: padding, tint: tint) {
            content()
        }
    }
}
