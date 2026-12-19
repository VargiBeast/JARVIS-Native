import SwiftUI

/// Floating Liquid Glass command input spanning right of sidebar.
/// Visual layout matches reference; send and voice remain disabled until Intelligence/Voice milestones.
struct InputBar: View {
    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 12) {
            // Circular glowing Microphone button
            Button {
                // Not connected yet
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    JARVISTheme.Colors.cyan.opacity(0.28),
                                    Color(red: 0.04, green: 0.14, blue: 0.34).opacity(0.65)
                                ],
                                center: .center,
                                startRadius: 0,
                                endRadius: 24
                            )
                        )
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    JARVISTheme.Colors.cyanBright.opacity(0.92),
                                    JARVISTheme.Colors.blueElectric.opacity(0.65)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.35
                        )
                    Image(systemName: "mic")
                        .font(.system(size: 18, weight: .light))
                        .foregroundStyle(Color(red: 0.82, green: 0.96, blue: 1.0))
                        .shadow(color: JARVISTheme.Colors.cyan.opacity(0.7), radius: 5)
                }
                .frame(width: 44, height: 44)
                .shadow(color: JARVISTheme.Colors.cyan.opacity(0.32), radius: 10)
            }
            .buttonStyle(.plain)
            .disabled(true)
            .help("Voice input — not implemented yet")

            // Prompt input field
            ZStack(alignment: .leading) {
                if draft.isEmpty {
                    Text("Ask J.A.R.V.I.S. anything…")
                        .font(.system(size: 14.5, weight: .regular))
                        .foregroundStyle(Color(red: 0.78, green: 0.86, blue: 0.96).opacity(0.62))
                        .allowsHitTesting(false)
                }

                TextField("", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14.5, weight: .regular))
                    .foregroundStyle(JARVISTheme.Colors.textPrimary)
                    .focused($isFocused)
                    .disabled(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Circular Send button
            Button {
                // Not connected yet
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    JARVISTheme.Colors.blueElectric.opacity(0.22),
                                    Color(red: 0.03, green: 0.11, blue: 0.28).opacity(0.62)
                                ],
                                center: .center,
                                startRadius: 0,
                                endRadius: 24
                            )
                        )
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    JARVISTheme.Colors.cyanBright.opacity(0.72),
                                    JARVISTheme.Colors.blue.opacity(0.55)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.2
                        )
                    Image(systemName: "paperplane")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color(red: 0.72, green: 0.91, blue: 1.0))
                        .offset(x: -1, y: 1)
                }
                .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(true)
            .help("Send — not implemented yet")
        }
        .padding(.horizontal, 10)
        .frame(height: 62)
        .jarvisGlass(
            cornerRadius: JARVISTheme.Radius.pill,
            tint: JARVISTheme.Colors.cyan.opacity(0.45),
            glowIntensity: 1.15
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            JARVISTheme.Colors.cyanBright.opacity(0.75),
                            JARVISTheme.Colors.blue.opacity(0.35),
                            JARVISTheme.Colors.cyan.opacity(0.55),
                            JARVISTheme.Colors.blue.opacity(0.35),
                            JARVISTheme.Colors.cyanBright.opacity(0.65)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1.15
                )
                .allowsHitTesting(false)
        )
        .shadow(color: JARVISTheme.Colors.cyan.opacity(0.18), radius: 22, x: 0, y: 4)
    }
}
