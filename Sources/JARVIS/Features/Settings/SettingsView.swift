import SwiftUI
import JARVISServices

struct SettingsView: View {
    @EnvironmentObject private var intelligence: ApplicationCore
    @State private var host = "http://localhost:11434"
    @State private var model = "qwen3:14b"
    @State private var isApplying = false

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

                        HStack {
                            Text("Changes are kept in memory for this app session.")
                                .font(.system(size: 10.5))
                                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            Spacer()
                            Button {
                                isApplying = true
                                Task {
                                    await intelligence.configure(host: host, model: model)
                                    isApplying = false
                                }
                            } label: {
                                if isApplying {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Text("Apply and check")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isApplying || host.isEmpty || model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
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
