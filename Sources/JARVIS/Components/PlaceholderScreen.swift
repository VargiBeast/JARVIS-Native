import SwiftUI

/// Shared placeholder for screens that are not yet implemented.
struct PlaceholderScreen: View {
    let title: String
    let systemImage: String
    let message: String

    var body: some View {
        VStack(spacing: JARVISTheme.Spacing.md) {
            GlassPanel(padding: JARVISTheme.Spacing.xl) {
                VStack(spacing: JARVISTheme.Spacing.md) {
                    Image(systemName: systemImage)
                        .font(.system(size: 36, weight: .light))
                        .foregroundStyle(JARVISTheme.Colors.cyan.opacity(0.55))

                    Text(title)
                        .font(JARVISTheme.Typography.title)
                        .foregroundStyle(JARVISTheme.Colors.textPrimary)

                    Text(message)
                        .font(JARVISTheme.Typography.body)
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 400)

                    Text("Under development")
                        .font(JARVISTheme.Typography.caption)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: 480)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }
}
