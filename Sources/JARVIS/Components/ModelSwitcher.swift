import SwiftUI
import JARVISCore
import JARVISServices

struct ModelSwitcher: View {
    @EnvironmentObject private var core: ApplicationCore
    @EnvironmentObject private var appState: AppState
    @State private var showModels = false

    var body: some View {
        Button {
            showModels.toggle()
        } label: {
            HStack(spacing: 9) {
                Circle().fill(statusColor).frame(width: 7, height: 7)
                    .shadow(color: statusColor.opacity(0.75), radius: 5)
                Text(core.configuration.displayName).font(.system(size: 12, weight: .semibold))
                    .lineLimit(1).frame(maxWidth: 152)
                Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .jarvisGlass(cornerRadius: JARVISTheme.Radius.pill, tint: CommandPalette.gold.opacity(0.55))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Model, \(core.configuration.displayName), \(status)")
        .accessibilityHint("Opens model and provider selection")
        .help("Switch AI model")
        .popover(isPresented: $showModels, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("AI model").font(.headline)
                    Spacer()
                    Button {
                        Task { await core.refreshLocalModels() }
                    } label: {
                        if core.isDiscoveringLocalModels { ProgressView().controlSize(.small) }
                        else { Image(systemName: "arrow.clockwise") }
                    }
                    .accessibilityLabel("Refresh local models")
                    .help("Refresh local models")
                    .disabled(core.isDiscoveringLocalModels)
                }
                modelButton(.gemini, subtitle: "Google API · sends chat to Google")
                Divider()
                Text("On this Mac").font(.subheadline.weight(.semibold))
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(localTags, id: \.self) { tag in
                            modelButton(ModelConfiguration(host: core.localConfiguration.host, model: tag),
                                        subtitle: tag == core.localConfiguration.model ? "Last local model" : nil)
                        }
                    }
                }
                .frame(height: min(180, CGFloat(localTags.count) * 48))
                if let error = core.localDiscoveryStatus {
                    Text(error).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                if let issue = core.providerAvailability.errorMessage, core.configuration.usesGemini {
                    Text(issue).font(.caption).foregroundStyle(.orange)
                }
                Divider()
                Button("Provider settings", systemImage: "gearshape") {
                    showModels = false
                    appState.selectedDestination = .settings
                }
                .buttonStyle(.link)
                if core.isGenerating {
                    Text("Switching stops the current reply.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(width: 315)
            .task { await core.refreshLocalModels() }
        }
    }

    private var localTags: [String] {
        Array(Set(core.localModels + [core.localConfiguration.model])).sorted()
    }

    private func modelButton(_ model: ModelConfiguration, subtitle: String?) -> some View {
        Button {
            showModels = false
            if model != core.configuration {
                Task { await core.configure(model) }
            }
        } label: {
            HStack {
                Image(systemName: model.usesGemini ? "cloud" : "cpu").frame(width: 19)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.displayName).lineLimit(1)
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if model == core.configuration { Image(systemName: "checkmark").foregroundStyle(CommandPalette.gold) }
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
    }

    private var status: String {
        if core.isGenerating { return "Thinking" }
        if core.backendStatus == .connecting { return "Checking" }
        if core.backendStatus.isConnected {
            return core.modelAvailability == .installed ? "Ready" : "Check model"
        }
        return core.backendStatus.title
    }

    private var statusColor: Color {
        if core.backendStatus.isConnected && core.modelAvailability == .installed { return .green }
        if core.backendStatus == .connecting || core.backendStatus == .notConfigured { return CommandPalette.gold }
        return .orange
    }
}
