import SwiftUI
import JARVISCore
import JARVISServices

struct ComputerView: View {
    @EnvironmentObject private var core: ApplicationCore
    @State private var countdown: Task<Void, Never>?
    @State private var waiting = false

    private func schedule(_ operation: @escaping @MainActor () -> Void) {
        waiting = true
        countdown = Task { @MainActor in
            defer { waiting = false }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard !core.emergencyStopped, !core.isGenerating else { return }
            operation()
        }
    }
    @State private var suggestion: String?
    @State private var proposing = false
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

                        HStack {
                            Button("Suggest with local model") {
                                let original = goalDraft
                                proposing = true
                                Task {
                                    defer { proposing = false }
                                    do {
                                        let draft = try await core.proposeAction(original)
                                        guard original == goalDraft else { return }
                                        goalDraft = draft
                                        allowExecution = false
                                        suggestion = "Review the proposed command above. Preview is selected."
                                    } catch { suggestion = error.localizedDescription }
                                }
                            }
                            .disabled(goalDraft.isEmpty || proposing || waiting || core.isGenerating)
                            if proposing { ProgressView().controlSize(.small) }
                            if let suggestion { Text(suggestion).font(.caption) }
                        }
                        Toggle("Enable computer control for chat and voice", isOn: Binding(
                            get: { core.computerControlEnabledPreference },
                            set: { core.setComputerControlEnabled($0) }
                        ))
                        Toggle("Allow execution here (app launches run immediately)", isOn: $allowExecution)
                            .disabled(!core.computerControlEnabledPreference)
                            .font(.system(size: 12))

                        Text("Switch to the target window within three seconds of Run or Approve. Preview reads Accessibility without sending input.")
                            .font(.system(size: 11))
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)

                        HStack(spacing: 10) {
                            Button {
                                let goal = goalDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !goal.isEmpty else { return }
                                let preview = !allowExecution || !core.computerControlEnabledPreference
                                schedule { core.sendMessage(goal, computerPreview: preview) }
                            } label: {
                                if waiting { Text("Switch windows…") } else if core.isGenerating { ProgressView().controlSize(.small) }
                                else { Label("Run pipeline", systemImage: "play.fill") }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(core.isGenerating || waiting || core.emergencyStopped || goalDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            Button("Emergency stop") {
                                countdown?.cancel()
                                Task { await core.emergencyStopComputerControl() }
                            }
                            .buttonStyle(.bordered)
                            .tint(JARVISTheme.Colors.statusError)

                            if core.emergencyStopped {
                                Button("Reset stop") { Task { await core.resetEmergencyStop() } }
                            } else if let task = core.autonomyProgress, task.needsApproval, core.computerControlEnabledPreference {
                                Button("Approve") {
                                    schedule {
                                        guard core.autonomyProgress?.id == task.id else { return }
                                        core.sendMessage("Approve reviewed action", approvalID: task.id)
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(waiting || core.isGenerating)
                            }
                        }

                        if let err = core.lastError {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(JARVISTheme.Colors.statusError)
                        }
                    }
                }

                if let progress = core.autonomyProgress {
                    statusPanel(progress)
                    actionsPanel(progress)
                }

                permissionsHint
            }
            .padding(22)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onDisappear { countdown?.cancel() }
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
                if let plan = progress.plan, plan.status == .unverified {
                    ForEach(plan.steps) { step in
                        Label(step.title, systemImage: "eye").font(.caption)
                    }
                }
                if let likelihood = progress.simulationLikelihood {
                    Text("Simulation heuristic · \(String(format: "%.0f%%", likelihood * 100))")
                        .font(.system(size: 11))
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }
                if let observe = progress.metrics.perceptionMs, let plan = progress.metrics.planningMs {
                    Text(String(format: "Observe %.0f ms  ·  Plan %.0f ms", observe, plan))
                        .font(.system(size: 11, design: .monospaced))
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
