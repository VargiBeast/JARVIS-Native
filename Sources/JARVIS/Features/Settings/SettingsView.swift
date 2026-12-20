import SwiftUI
import JARVISCore
import JARVISServices

struct SettingsView: View {
    @EnvironmentObject private var intelligence: ApplicationCore
    @State private var host = "http://localhost:11434"
    @State private var model = "qwen3.5:9b"
    @State private var isApplying = false
    @State private var isWarming = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("OLLAMA CONNECTION")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)

                GlassPanel(
                    cornerRadius: 16,
                    padding: 18,
                    tint: JARVISTheme.Colors.blue.opacity(0.5),
                    glowIntensity: 0.85
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        configurationField("Host URL", text: $host)
                        configurationField("Model name", text: $model)

                        Text("M2 Max 32GB sweet spot: qwen3.5:9b (fast dense). For coding MoE try qwen3-coder. Prefer MLX/NVFP4 tags when Ollama lists them. Keep model warm.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)

                        HStack {
                            Text("Session-only until you re-apply.")
                                .font(.system(size: 10.5))
                                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            Spacer()
                            Button {
                                isApplying = true
                                Task {
                                    await intelligence.configure(host: host, model: model)
                                    await intelligence.warmModel()
                                    isApplying = false
                                }
                            } label: {
                                if isApplying {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("Apply, check & warm")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isApplying || host.isEmpty || model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }

                Text("PERFORMANCE")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)

                GlassPanel(
                    cornerRadius: 16,
                    padding: 18,
                    tint: JARVISTheme.Colors.cyan.opacity(0.4),
                    glowIntensity: 0.8
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Profile", selection: $intelligence.performanceProfile) {
                            ForEach(PerformanceProfile.allCases) { profile in
                                Text(profile.displayName).tag(profile)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text(intelligence.performanceProfile.description)
                            .font(.system(size: 11))
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)

                        Text("Turbo keeps num_ctx≈1k and num_batch≈1024 for sub-second first token after warm.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)

                        HStack {
                            Button {
                                isWarming = true
                                Task {
                                    await intelligence.warmModel()
                                    isWarming = false
                                }
                            } label: {
                                if isWarming {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Label("Warm model (keep in memory)", systemImage: "bolt.fill")
                                }
                            }
                            .disabled(isWarming)
                            Spacer()
                        }
                    }
                }

                if let error = intelligence.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(JARVISTheme.Colors.statusError)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onAppear {
            host = intelligence.configuration.host
            model = intelligence.configuration.model
        }
    }

    private func configurationField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(JARVISTheme.Colors.textSecondary)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
        }
    }
}
