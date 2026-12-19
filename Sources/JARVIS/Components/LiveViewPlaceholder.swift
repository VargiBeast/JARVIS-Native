import SwiftUI

struct LiveViewPlaceholder: View {
    var body: some View {
        GlassPanel(
            cornerRadius: 16,
            padding: 12,
            tint: JARVISTheme.Colors.blue.opacity(0.55),
            glowIntensity: 1.0
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.9))

                    Text("LIVE VIEW")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.92))
                        .tracking(0.8)

                    Spacer()

                    Text("Not implemented")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Color.white.opacity(0.06))
                                .overlay(
                                    Capsule().strokeBorder(JARVISTheme.Colors.borderMedium, lineWidth: 0.8)
                                )
                        )
                }

                Spacer(minLength: 0)

                VStack(spacing: 9) {
                    Image(systemName: "display")
                        .font(.system(size: 25, weight: .light))
                        .foregroundStyle(JARVISTheme.Colors.cyanBright.opacity(0.85))

                    Text("Screen capture is not available yet.")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.black.opacity(0.2))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(JARVISTheme.Colors.borderSubtle, lineWidth: 0.8)
                        )
                )
            }
        }
    }
}
