import SwiftUI

/// Reusable translucent glass panel used throughout the interface.
struct GlassPanel<Content: View>: View {
    let content: Content
    var padding: CGFloat = JARVISTheme.Spacing.md

    init(padding: CGFloat = JARVISTheme.Spacing.md, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: JARVISTheme.Radius.lg, style: .continuous)
                    .fill(JARVISTheme.Colors.glassFill)
                    .background(
                        RoundedRectangle(cornerRadius: JARVISTheme.Radius.lg, style: .continuous)
                            .fill(.ultraThinMaterial.opacity(0.35))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: JARVISTheme.Radius.lg, style: .continuous)
                            .strokeBorder(JARVISTheme.Colors.glassStroke, lineWidth: 1)
                    )
            )
    }
}
