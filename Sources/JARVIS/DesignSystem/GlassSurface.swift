import SwiftUI

/// Liquid Glass surface with native `glassEffect` on macOS 26+
/// and a matching translucent Material + specular cyan border fallback on macOS 14–15.
struct GlassSurface<Content: View>: View {
    var cornerRadius: CGFloat = JARVISTheme.Radius.lg
    var padding: CGFloat = JARVISTheme.Spacing.md
    var tint: Color? = nil
    var interactive: Bool = false
    var glowIntensity: Double = 1.0
    @ViewBuilder var content: @MainActor () -> Content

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

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            content
                .background(shape.fill(Color(red: 0.018, green: 0.045, blue: 0.070).opacity(0.32)))
                .glassEffect(
                    glassConfiguration,
                    in: .rect(cornerRadius: cornerRadius)
                )
                .overlay(specularRim(shape: shape))
                .shadow(color: (tint ?? JARVISTheme.Colors.blue).opacity(0.09 * glowIntensity), radius: 16, x: 0, y: 5)
                .shadow(color: Color.black.opacity(0.48), radius: 20, x: 0, y: 10)
        } else {
            fallback(content, shape: shape)
        }
        #else
        fallback(content, shape: shape)
        #endif
    }

    private func fallback(_ content: Content, shape: RoundedRectangle) -> some View {
            content
                .background(fallbackBackground(shape: shape))
                .overlay(specularRim(shape: shape))
                .shadow(color: (tint ?? JARVISTheme.Colors.blue).opacity(0.08 * glowIntensity), radius: 16, x: 0, y: 5)
                .shadow(color: Color.black.opacity(0.48), radius: 20, x: 0, y: 10)
    }

    #if compiler(>=6.2)
    @available(macOS 26.0, *)
    private var glassConfiguration: Glass {
        let baseTint = (tint ?? Color(red: 0.06, green: 0.22, blue: 0.52)).opacity(0.36)
        var g = Glass.regular.tint(baseTint)
        if interactive {
            g = g.interactive()
        }
        return g
    }
    #endif

    private func fallbackBackground(shape: RoundedRectangle) -> some View {
        ZStack {
            shape
                .fill(.ultraThinMaterial.opacity(0.72))
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.055, green: 0.13, blue: 0.19).opacity(0.40),
                            Color(red: 0.014, green: 0.033, blue: 0.058).opacity(0.51),
                            Color(red: 0.015, green: 0.06, blue: 0.12).opacity(0.38)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            Color.blue.opacity(0.075 * glowIntensity),
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: UnitPoint(x: 0.5, y: 0.45)
                    )
                )
                .blendMode(.plusLighter)
                .allowsHitTesting(false)
        }
    }

    private func specularRim(shape: RoundedRectangle) -> some View {
        let accent = tint ?? JARVISTheme.Colors.cyan
        return ZStack {
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.12 * glowIntensity),
                            Color.clear,
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .center
                    )
                )
                .allowsHitTesting(false)

            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color(red: 0.48, green: 0.74, blue: 1).opacity(0.48 * glowIntensity),
                            Color(red: 0.55, green: 0.85, blue: 1.0).opacity(0.26 * glowIntensity),
                            Color.white.opacity(0.14),
                            accent.opacity(0.42 * glowIntensity)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
                .allowsHitTesting(false)
        }
    }
}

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
