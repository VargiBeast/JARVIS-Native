import SwiftUI
import JARVISServices
import JARVISCore

struct SkillsView: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var core: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Skills").font(.largeTitle.bold())
                Text("Choose a capability to inspect its settings or try it.").foregroundStyle(.secondary)
                row(.conversations, "Conversation", core.backendStatus.title + " · " + core.configuration.displayName)
                row(.computer, "Application and button control",
                    core.emergencyStopped ? "Stopped" : core.computerControlEnabledPreference ? "Enabled · Button presses require approval" : "Preview only")
                row(.home, "Live View", "Apple Vision · " + core.liveViewStatus.state.rawValue)
                row(.memory, "Recall", "\(core.approvedNotes.count) approved notes this session")
                row(.settings, "Voice", voice.allowCloudSpeech ? "Fish Audio permitted" : "Local speech only")
                row(.intelligence, "Short requests", core.fastModel.isEmpty ? "Primary model" : core.fastModel)
            }.padding(24).frame(maxWidth: 720, alignment: .leading)
        }
    }

    private func row(_ destination: NavigationDestination, _ title: String, _ detail: String) -> some View {
        Button { app.selectedDestination = destination } label: {
            GlassPanel(interactive: true) {
                HStack(spacing: 16) {
                    Image(systemName: destination.systemImage).font(.title2)
                        .foregroundStyle(JARVISTheme.Colors.cyanBright).frame(width: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(title).font(.headline)
                        Text(detail).font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
            }
        }.buttonStyle(.plain)
    }
}
