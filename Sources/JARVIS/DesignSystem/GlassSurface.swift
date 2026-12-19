import SwiftUI

/// Liquid Glass surface with native `glassEffect` on macOS 26+
/// and a carefully matched Material + border fallback on macOS 14–15.
struct GlassSurface<Content: View>: View {
    var cornerRadius: CGFloat = JARVISTheme.Radius.lg
    var padding: CGFloat = JARVISTheme.Spacing.md
    var tint: Color? = nil
    var interactive: Bool = false
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .modifier(GlassEffectModifier(
                cornerRadius: cornerRadius,
                tint: tint,
                interactive: interactive
            ))
    }
}

/// View modifier that applies native Liquid Glass when available.
struct GlassEffectModifier: ViewModifier {
    var cornerRadius: CGFloat
    var tint: Color?
    var interactive: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .glassEffect(
                    glassConfiguration,
                    in: .rect(cornerRadius: cornerRadius)
                )
        } else {
            content
                .background(fallbackBackground)
        }
    }

    @available(macOS 26.0, *)
    private var glassConfiguration: Glass {
        var g = Glass.regular
        if let tint {
            g = g.tint(tint)
        }
        if interactive {
            g = g.interactive()
        }
        return g
    }

    private var fallbackBackground: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.ultraThinMaterial.opacity(0.55))
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(JARVISTheme.Colors.backgroundPanel)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                JARVISTheme.Colors.borderMedium,
                                JARVISTheme.Colors.borderSubtle,
                                (tint ?? JARVISTheme.Colors.cyan).opacity(0.15)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: Color.black.opacity(0.35), radius: 12, x: 0, y: 4)
    }
}

/// Convenience for applying glass to any view.
extension View {
    func jarvisGlass(
        cornerRadius: CGFloat = JARVISTheme.Radius.lg,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        self.modifier(GlassEffectModifier(
            cornerRadius: cornerRadius,
            tint: tint,
            interactive: interactive
        ))
    }
}
