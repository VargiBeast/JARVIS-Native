import SwiftUI
import JARVISCore
import JARVISServices

struct IntelligenceView: View {
    @EnvironmentObject private var intelligence: ApplicationCore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("INTELLIGENCE ENGINE")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)

                statusPanel

                GlassPanel(
                    cornerRadius: 16,
                    padding: 16,
                    tint: JARVISTheme.Colors.blue.opacity(0.45),
                    glowIntensity: 0.8
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("PERFORMANCE PROFILE")
                            .font(.system(size: 11, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        Picker("Profile", selection: $intelligence.performanceProfile) {
                            ForEach(PerformanceProfile.allCases) { profile in
                                Text(profile.displayName).tag(profile)
                            }
                        }
                        .pickerStyle(.segmented)
                        .disabled(intelligence.isGenerating)
                        Text(intelligence.performanceProfile.description)
                            .font(.system(size: 12))
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)
                    }
                }

                Picker("Short requests", selection: $intelligence.fastModel) {
                    Text("Use primary model").tag("")
                    ForEach(intelligence.providerAvailability.installedModels.filter { !$0.lowercased().contains("cloud") }, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                Text("Turbo and Fast can route short prompts to a second installed chat model. Complex requests use the primary model.")
                    .font(.system(size: 11))
                    .foregroundStyle(JARVISTheme.Colors.textTertiary)
            }
            .frame(maxWidth: 700, alignment: .leading)
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var statusPanel: some View {
        GlassPanel(
            cornerRadius: 16,
            padding: 16,
            tint: JARVISTheme.Colors.cyan.opacity(0.42),
            glowIntensity: 0.9
        ) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                    Text(intelligence.backendStatus.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary)
                    Spacer()
                    Button("Check again") {
                        Task { await intelligence.refreshAvailability() }
                    }
                    .buttonStyle(.bordered)
                    .disabled(intelligence.backendStatus == .connecting)
                }

                Text(intelligence.providerAvailability.errorMessage ?? (intelligence.configuration.usesGemini ? "Google Gemini API" : intelligence.backendStatus.detail))
                    .font(.system(size: 12))
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)

                Divider().overlay(JARVISTheme.Colors.borderSubtle)

                LabeledContent("Configured model", value: intelligence.configuration.displayName)
                    .font(.system(size: 12))
                    .foregroundStyle(JARVISTheme.Colors.textPrimary)

                LabeledContent("Model status", value: modelStatus)
                    .font(.system(size: 12))
                    .foregroundStyle(modelStatusColor)

                if intelligence.backendStatus.isConnected && !intelligence.configuration.usesGemini {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("INSTALLED LOCAL MODELS")
                            .font(.system(size: 9.5, weight: .semibold))
                            .tracking(0.7)
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        if intelligence.providerAvailability.installedModels.isEmpty {
                            Text("No local models found.")
                                .font(.system(size: 11))
                                .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        } else {
                            Text(intelligence.providerAvailability.installedModels.joined(separator: ", "))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(JARVISTheme.Colors.textSecondary)
                                .textSelection(.enabled)
                        }
                    }
                }

                if let error = intelligence.providerAvailability.errorMessage {
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(JARVISTheme.Colors.statusError)
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var modelStatus: String {
        switch intelligence.modelAvailability {
        case .unknown: "Not verified"
        case .installed: "Installed"
        case .missing: "Not installed"
        }
    }

    private var modelStatusColor: Color {
        switch intelligence.modelAvailability {
        case .unknown:
            JARVISTheme.Colors.textSecondary
        case .installed:
            JARVISTheme.Colors.cyanBright
        case .missing:
            JARVISTheme.Colors.statusError
        }
    }

    private var statusColor: Color {
        switch intelligence.backendStatus {
        case .connected:
            JARVISTheme.Colors.statusOnline
        case .disconnected, .unavailable:
            JARVISTheme.Colors.statusError
        case .notConfigured, .connecting:
            JARVISTheme.Colors.cyanBright
        }
    }
}
