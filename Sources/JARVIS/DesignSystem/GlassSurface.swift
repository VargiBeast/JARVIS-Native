import SwiftUI

/// Liquid Glass surface with native `glassEffect` on macOS 26+
/// and a matching translucent Material + specular cyan border fallback on macOS 14–15.
struct GlassSurface<Content: View>: View {
    var cornerRadius: CGFloat = JARVISTheme.Radius.lg
    var padding: CGFloat = JARVISTheme.Spacing.md
    var tint: Color? = nil
    var interactive: Bool = false
    var glowIntensity: Double = 1.0
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .padding(padding)
            .modifier(GlassEffectModifier(
                cornerRadius: cornerRadius,
                tint: tint,
                interactive: interactive,
                glowIntensity: glowIntensity
            ))
    }
}

/// View modifier applying native Liquid Glass on macOS 26+ with cohesive dark-navy rim lighting.
struct GlassEffectModifier: ViewModifier {
    var cornerRadius: CGFloat
    var tint: Color?
    var interactive: Bool
    var glowIntensity: Double = 1.0

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if #available(macOS 26.0, *) {
            content
                .glassEffect(
                    glassConfiguration,
                    in: .rect(cornerRadius: cornerRadius)
                )
                .overlay(specularRim(shape: shape))
                .shadow(color: (tint ?? JARVISTheme.Colors.blue).opacity(0.16 * glowIntensity), radius: 14, x: 0, y: 4)
                .shadow(color: Color.black.opacity(0.42), radius: 18, x: 0, y: 8)
        } else {
            content
                .background(fallbackBackground(shape: shape))
                .overlay(specularRim(shape: shape))
                .shadow(color: (tint ?? JARVISTheme.Colors.blue).opacity(0.14 * glowIntensity), radius: 14, x: 0, y: 4)
                .shadow(color: Color.black.opacity(0.42), radius: 18, x: 0, y: 8)
        }
    }

    @available(macOS 26.0, *)
    private var glassConfiguration: Glass {
        let baseTint = (tint ?? Color(red: 0.05, green: 0.18, blue: 0.44)).opacity(0.28)
        var g = Glass.regular.tint(baseTint)
        if interactive {
            g = g.interactive()
        }
        return g
    }

    private func fallbackBackground(shape: RoundedRectangle) -> some View {
        shape
            .fill(.ultraThinMaterial.opacity(0.48))
            .background(
                shape.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.04, green: 0.11, blue: 0.26).opacity(0.66),
                            Color(red: 0.018, green: 0.048, blue: 0.12).opacity(0.76)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            )
    }

    private func specularRim(shape: RoundedRectangle) -> some View {
        let accent = tint ?? JARVISTheme.Colors.cyan
        return ZStack {
            // Subtle top inner sheen
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.08 * glowIntensity),
                            Color.clear,
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .center
                    )
                )
                .allowsHitTesting(false)

            // Crisp specular glass rim border
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            accent.opacity(0.50 * glowIntensity),
                            Color(red: 0.52, green: 0.80, blue: 1.0).opacity(0.24 * glowIntensity),
                            Color.white.opacity(0.09),
                            accent.opacity(0.28 * glowIntensity)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
                .allowsHitTesting(false)
        }
    }
}

/// Convenience for applying Liquid Glass to any view.
extension View {
    func jarvisGlass(
        cornerRadius: CGFloat = JARVISTheme.Radius.lg,
        tint: Color? = nil,
        interactive: Bool = false,
        glowIntensity: Double = 1.0
    ) -> some View {
        self.modifier(GlassEffectModifier(
            cornerRadius: cornerRadius,
            tint: tint,
            interactive: interactive,
            glowIntensity: glowIntensity
        ))
    }
}
