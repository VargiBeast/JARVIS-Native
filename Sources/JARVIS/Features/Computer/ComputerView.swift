import SwiftUI
import JARVISCore
import JARVISServices

struct ComputerView: View {
    @EnvironmentObject private var intelligence: ApplicationCore
    @State private var goalDraft = ""
    @State private var allowExecution = false
    @State private var isRunning = false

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

                        Text("Dry-run is the default: observe → imagine → plan without moving the mouse. Enable execution only when Accessibility is granted.")
                            .font(.system(size: 11))
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)

                        HStack(spacing: 10) {
                            Button {
                                runGoal()
                            } label: {
                                if isRunning { ProgressView().controlSize(.small) }
                                else { Label("Run pipeline", systemImage: "play.fill") }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isRunning || goalDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            Button("Emergency stop") {
                                Task { await intelligence.emergencyStopAutonomy() }
                            }
                            .buttonStyle(.bordered)
                            .tint(JARVISTheme.Colors.statusError)

                            if intelligence.autonomyProgress?.needsApproval == true {
                                Button("Approve") {
                                    Task { await intelligence.approveAutonomy() }
                                }
                                .buttonStyle(.borderedProminent)
                            }
                        }
                    }
                }

                if let progress = intelligence.autonomyProgress {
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
                metricsRow(progress.metrics)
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

    private func metricsRow(_ m: AutonomyMetrics) -> some View {
        HStack(spacing: 14) {
            metric("Perception", m.perceptionMs)
            metric("Planning", m.planningMs)
            metric("First action", m.firstActionMs)
            metric("Total", m.totalMs)
        }
    }

    private func metric(_ title: String, _ ms: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(JARVISTheme.Colors.textTertiary)
            Text(ms.map { String(format: "%.0f ms", $0) } ?? "—")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(JARVISTheme.Colors.textSecondary)
        }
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

    private func runGoal() {
        let goal = goalDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !goal.isEmpty else { return }
        isRunning = true
        Task {
            await intelligence.runAutonomy(goal: goal, allowExecution: allowExecution)
            isRunning = false
        }
    }
}
