import SwiftUI

/// Floating Liquid Glass command input.
/// Visual foundation only — send and voice are disabled until Phase 4+.
struct InputBar: View {
    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: JARVISTheme.Spacing.sm) {
            // Microphone
            Button {
                // Not connected
            } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .disabled(true)
            .opacity(0.65)
            .help("Voice input — not implemented yet")

            // Text field
            TextField("Ask J.A.R.V.I.S. anything…", text: $draft)
                .textFieldStyle(.plain)
                .font(JARVISTheme.Typography.body)
                .foregroundStyle(JARVISTheme.Colors.textPrimary)
                .focused($isFocused)
                .disabled(true) // foundation only

            // Send
            Button {
                // Not connected
            } label: {
                Image(systemName: "paperplane.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(JARVISTheme.Colors.cyan.opacity(0.5))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .disabled(true)
            .help("Send — not implemented yet")
        }
        .padding(.horizontal, JARVISTheme.Spacing.sm)
        .padding(.vertical, 6)
        .jarvisGlass(cornerRadius: JARVISTheme.Radius.xl, tint: JARVISTheme.Colors.cyan.opacity(0.15), interactive: false)
        .overlay(
            RoundedRectangle(cornerRadius: JARVISTheme.Radius.xl, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            JARVISTheme.Colors.cyan.opacity(0.35),
                            JARVISTheme.Colors.blue.opacity(0.15),
                            JARVISTheme.Colors.cyan.opacity(0.25)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: JARVISTheme.Colors.cyan.opacity(0.12), radius: 16, x: 0, y: 4)
    }
}
