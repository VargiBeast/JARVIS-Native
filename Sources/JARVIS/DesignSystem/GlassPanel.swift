import SwiftUI

/// Reusable translucent Liquid Glass panel used throughout the interface.
struct GlassPanel<Content: View>: View {
    var cornerRadius: CGFloat = JARVISTheme.Radius.lg
    var padding: CGFloat = JARVISTheme.Spacing.md
    var tint: Color? = nil
    var interactive: Bool = false
    var glowIntensity: Double = 1.0
    @ViewBuilder var content: @MainActor () -> Content

    var body: some View {
        GlassSurface(
            cornerRadius: cornerRadius,
            padding: padding,
            tint: tint,
            interactive: interactive,
            glowIntensity: glowIntensity
        ) {
            content()
        }
    }
}
