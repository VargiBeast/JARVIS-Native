import SwiftUI

/// Visual foundation for text + voice input.
/// Does not send messages or start recognition in this milestone.
struct InputBar: View {
    @State private var draft: String = ""

    var body: some View {
        VStack(spacing: 0) {
            Divider()
                .background(JARVISTheme.Colors.borderSubtle)

            HStack(spacing: JARVISTheme.Spacing.sm) {
                // Mic button (disabled / visual only)
                Button {
                    // Not connected yet
                } label: {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        .frame(width: 36, height: 36)
                        .background(
                            Circle()
                                .fill(JARVISTheme.Colors.glassFill)
                                .overlay(
                                    Circle()
                                        .strokeBorder(JARVISTheme.Colors.borderSubtle, lineWidth: 1)
                                )
                        )
                }
                .buttonStyle(.plain)
                .disabled(true)
                .opacity(0.7)
                .help("Voice input — not implemented yet")

                // Text field
                TextField("Message J.A.R.V.I.S.…", text: $draft)
                    .textFieldStyle(.plain)
                    .font(JARVISTheme.Typography.body)
                    .foregroundStyle(JARVISTheme.Colors.textPrimary)
                    .padding(.horizontal, JARVISTheme.Spacing.sm)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: JARVISTheme.Radius.md, style: .continuous)
                            .fill(JARVISTheme.Colors.backgroundElevated)
                            .overlay(
                                RoundedRectangle(cornerRadius: JARVISTheme.Radius.md, style: .continuous)
                                    .strokeBorder(JARVISTheme.Colors.borderSubtle, lineWidth: 1)
                            )
                    )
                    .disabled(true) // foundation only

                // Send button (disabled)
                Button {
                    // Not connected yet
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(JARVISTheme.Colors.cyan.opacity(0.45))
                }
                .buttonStyle(.plain)
                .disabled(true)
                .help("Send — not implemented yet")
            }
            .padding(.horizontal, JARVISTheme.Spacing.md)
            .padding(.vertical, JARVISTheme.Spacing.sm)
            .background(JARVISTheme.Colors.backgroundSecondary)
        }
    }
}
