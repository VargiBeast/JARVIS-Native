import SwiftUI
import JARVISCore
import JARVISServices

@MainActor
final class AutonomySession: ObservableObject {
    @Published var progress: AutonomyTaskProgress?
    @Published var isRunning = false
    @Published var lastError: String?

    private let orchestrator = AutonomyOrchestrator()

    func run(goal: String, allowExecution: Bool) async {
        isRunning = true
        lastError = nil
        let result = await orchestrator.start(goal: goal, allowExecution: allowExecution)
        progress = result
        if result.phase == .failed {
            lastError = result.statusMessage
        }
        isRunning = false
    }

    func approve() async {
        guard let id = progress?.id else { return }
        isRunning = true
        await orchestrator.approve(taskID: id)
        progress = await orchestrator.progress(id: id)
        isRunning = false
    }

    func emergencyStop() async {
        await orchestrator.requestEmergencyStop()
        if let id = progress?.id {
            progress = await orchestrator.progress(id: id)
        }
    }
}

struct ComputerView: View {
    @StateObject private var session = AutonomySession()
    @State private var goalDraft = ""
    @State private var allowExecution = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header

                GlassPanel(cornerRadius: 16, padding: 18, tint: JARVISTheme.Colors.cyan.opacity(0.35), glowIntensity: 0.85) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("AUTONOMOUS GOAL")
                            .font(.system(size: 11, weight: .semibold))
                            .tracking(1)
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)

                        TextField("Describe what J.A.R.V.I.S. should accomplish…", text: $goalDraft, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(2...4)

                        Toggle("Allow real computer control (requires Accessibility)", isOn: $allowExecution)
                            .font(.system(size: 12))

                        Text("Dry-run is the default: observe → imagine → plan without moving the mouse.")
                            .font(.system(size: 11))
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)

                        HStack(spacing: 10) {
                            Button {
                                let goal = goalDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !goal.isEmpty else { return }
                                Task { await session.run(goal: goal, allowExecution: allowExecution) }
                            } label: {
                                if session.isRunning { ProgressView().controlSize(.small) }
                                else { Label("Run pipeline", systemImage: "play.fill") }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(session.isRunning || goalDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            Button("Emergency stop") {
                                Task { await session.emergencyStop() }
                            }
                            .buttonStyle(.bordered)
                            .tint(JARVISTheme.Colors.statusError)

                            if session.progress?.needsApproval == true {
                                Button("Approve") {
                                    Task { await session.approve() }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }

                        if let err = session.lastError {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(JARVISTheme.Colors.statusError)
                        }
                    }
                }

                if let progress = session.progress {
                    statusPanel(progress)
                    actionsPanel(progress)
                }

                permissionsHint
            }
            .padding(22)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Computer Control")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(JARVISTheme.Colors.textPrimary)
            Text("Observe · Imagine · Plan · Act · Verify")
                .font(.system(size: 13))
                .foregroundStyle(JARVISTheme.Colors.textSecondary)
        }
    }

    private func statusPanel(_ progress: AutonomyTaskProgress) -> some View {
        GlassPanel(cornerRadius: 16, padding: 18, tint: JARVISTheme.Colors.blue.opacity(0.4), glowIntensity: 0.8) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(progress.phase.rawValue.uppercased())
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(JARVISTheme.Colors.cyanBright)
                    Spacer()
                    if let p = progress.perception?.frontmostAppName {
                        Text(p)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)
                    }
                }
                Text(progress.statusMessage)
                    .font(.system(size: 13))
                    .foregroundStyle(JARVISTheme.Colors.textPrimary)
                if let likelihood = progress.simulationLikelihood {
                    Text("Imagination likelihood: \(String(format: "%.0f%%", likelihood * 100))")
                        .font(.system(size: 11))
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }
                if let title = progress.perception?.focusedWindowTitle {
                    Text("Window: \(title)")
                        .font(.system(size: 11))
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }
            }
        }
    }

    private func actionsPanel(_ progress: AutonomyTaskProgress) -> some View {
        GlassPanel(cornerRadius: 16, padding: 18, tint: JARVISTheme.Colors.cyan.opacity(0.25), glowIntensity: 0.7) {
            VStack(alignment: .leading, spacing: 8) {
                Text("ACTION QUEUE")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1)
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                ForEach(progress.actions) { action in
                    HStack(alignment: .top, spacing: 8) {
                        Circle()
                            .fill(statusColor(action.status))
                            .frame(width: 7, height: 7)
                            .padding(.top, 4)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(action.description)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(JARVISTheme.Colors.textPrimary)
                            Text("\(action.kind.rawValue) · \(action.status.rawValue)\(action.requiresApproval ? " · approval" : "")")
                                .font(.system(size: 10))
                                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                            if let err = action.errorMessage {
                                Text(err)
                                    .font(.system(size: 10))
                                    .foregroundStyle(JARVISTheme.Colors.statusError)
                            }
                        }
                        Spacer()
                    }
                }
            }
        }
    }

    private var permissionsHint: some View {
        Text("Permissions: System Settings → Privacy & Security → Accessibility (and Screen Recording for Live View). Sensitive actions require explicit approval.")
            .font(.system(size: 11))
            .foregroundStyle(JARVISTheme.Colors.textTertiary)
    }

    private func statusColor(_ status: ComputerActionStatus) -> Color {
        switch status {
        case .succeeded: return JARVISTheme.Colors.statusOnline
        case .failed, .blockedBySafety: return JARVISTheme.Colors.statusError
        case .running: return JARVISTheme.Colors.cyanBright
        case .needsApproval: return JARVISTheme.Colors.statusWarning
        default: return JARVISTheme.Colors.textTertiary
        }
    }
}
