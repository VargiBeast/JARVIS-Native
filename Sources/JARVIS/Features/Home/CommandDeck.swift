import SwiftUI
import JARVISCore
import JARVISServices

/// A live overview, not a second assistant. Every action enters the same
/// conversation/workspace pipeline; no additional connected-data requests.
struct CommandDeck: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var battery: BatteryLink
    let showChat: () -> Void
    @State private var samples: [SystemMetrics] = []

    private var phase: VoicePhase {
        if voice.status.phase != .idle { return voice.status.phase }
        return runtime.contextualBusy || intelligence.isGenerating || runtime.switchingToTarget ? .processing : .idle
    }

    var body: some View {
        GeometryReader { geometry in
            let side = min(222, max(172, geometry.size.width * 0.22))
            ScrollView {
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 12) {
                        telemetry
                        devicePanel
                    }.frame(width: side)
                    centerStage
                        .frame(maxWidth: .infinity)
                    VStack(spacing: 12) {
                        clockPanel
                        services
                        activity
                    }.frame(width: side)
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(minHeight: max(0, geometry.size.height))
            }
            .scrollIndicators(.automatic)
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await appState.monitorSystemMetrics()
        }
        .onChange(of: appState.systemMetrics, initial: true) { _, value in
            guard let value else { samples.removeAll(); return }
            guard samples.last?.sampledAt != value.sampledAt else { return }
            if let previous = samples.last, value.sampledAt.timeIntervalSince(previous.sampledAt) > 15 { samples.removeAll() }
            samples.append(value)
            if samples.count > 24 { samples.removeFirst(samples.count - 24) }
        }
    }

    private var centerStage: some View {
        VStack(spacing: 12) {
            Text("COMMAND CORE")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .tracking(2).foregroundStyle(.secondary)
            Button {
                runtime.listen()
            } label: {
                CommandCore(level: voice.status.phase == .listening ? voice.status.inputLevel : voice.outputLevel,
                            phase: phase)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: 310)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Talk to JARVIS")
            .accessibilityValue(phase.rawValue)
            .help("Start listening")
            VStack(spacing: 6) {
                Text("J.A.R.V.I.S.")
                    .font(.system(size: 30, weight: .light, design: .monospaced))
                    .tracking(4).lineLimit(1).minimumScaleFactor(0.65)
                Text(phase == .idle ? "Ready for your command" :
                     phase == .requestingMicrophone ? "Requesting microphone" : phase.rawValue.capitalized)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(phase == .error ? .orange : CoreField.ice)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                shortcut("Mail", "envelope", "Show my recent emails")
                shortcut("Calendar", "calendar", "What's on my calendar today?")
                shortcut("Mac health", "cpu", "How is my Mac performing?")
                shortcut("Devices", "iphone", "How much battery does my iPhone have?")
            }.frame(maxWidth: 380)
            Button("Open conversation", systemImage: "bubble.left.and.bubble.right", action: showChat)
                .buttonStyle(.plain).font(.caption).foregroundStyle(CoreField.ice)
                .padding(.top, 2)
        }
        .padding(.vertical, 6)
    }

    private func shortcut(_ title: String, _ icon: String, _ prompt: String) -> some View {
        Button {
            showChat()
            runtime.submit(prompt)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(CoreField.ice)
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 9).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jarvisGlass(cornerRadius: 12, tint: .cyan.opacity(0.18), interactive: true, glowIntensity: 0.45)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(prompt)
    }

    private var telemetry: some View {
        panel("MAC TELEMETRY", "cpu") {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let m = appState.systemMetrics
                let age = m.map { timeline.date.timeIntervalSince($0.sampledAt) }
                let fresh = age.map { (-5...15).contains($0) } ?? false
                VStack(alignment: .leading, spacing: 12) {
                    metric("CPU", m?.formattedCPUUsage, samples.map(\.cpuUsageFraction), fresh)
                    metric("Memory", m?.formattedMemoryUsage, samples.map(\.memoryUsageFraction), fresh)
                    metric("Disk used", m?.formattedDiskUsage, samples.map(\.diskUsageFraction), fresh)
                    Text("NETWORK")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Text(m?.formattedNetworkRates ?? "Sampling…")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .lineLimit(2).foregroundStyle(fresh ? .white : .secondary)
                    Text(appState.systemMetricsError != nil ? "Sampling unavailable" :
                         m == nil ? "Waiting for first sample" :
                         fresh ? "Sampled \(m?.sampledAt.formatted(date: .omitted, time: .standard) ?? "—")" : "Last sample • stale")
                        .font(.caption2).foregroundStyle(fresh ? CoreField.ice : .orange)
                }
            }
        }
    }

    private func metric(_ title: String, _ value: String?, _ history: [Double?], _ fresh: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                Text(value ?? "—")
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .foregroundStyle(fresh ? .white : .secondary)
            }
            MetricTrace(samples: history, tint: fresh ? CoreField.ice : .gray)
                .frame(height: 23)
                .accessibilityHidden(true)
        }.accessibilityElement(children: .combine)
    }

    private var devicePanel: some View {
        panel("PHONE LINK", "iphone") {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                if !runtime.preferences.phoneSharing {
                    Text("Sharing disabled").font(.caption).foregroundStyle(.secondary)
                } else if let last = battery.devices.values.filter(\.validReading).max(by: { $0.observedAt < $1.observedAt }) {
                    let fresh = battery.sharingActive && last.isCurrent(at: timeline.date)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(last.deviceName).font(.caption).lineLimit(1)
                        HStack {
                            Text("\(last.percent)%")
                                .font(.system(size: 25, weight: .light, design: .monospaced))
                            Spacer()
                            Image(systemName: last.charging ? "bolt.circle.fill" : "battery.50percent")
                                .foregroundStyle(fresh ? CoreField.ice : .orange)
                        }
                        Text(fresh ? (last.charging ? "Charging" : "Not charging") :
                                    (last.charging ? "Last known: charging" : "Last known: not charging"))
                            .font(.caption2).foregroundStyle(.secondary)
                        Text(fresh ? "Current • authenticated" : "Last known • stale")
                            .font(.caption2).foregroundStyle(fresh ? CoreField.ice : .orange)
                        Text(last.observedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    Text(battery.status).font(.caption).foregroundStyle(.secondary)
                    Text("No authenticated report").font(.caption2).foregroundStyle(.orange)
                }
            }
        }
    }

    private var clockPanel: some View {
        panel("LOCAL TIME", "clock") {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                VStack(alignment: .leading, spacing: 5) {
                    Text(timeline.date.formatted(date: .omitted, time: .standard))
                        .font(.system(size: 25, weight: .light, design: .monospaced))
                        .lineLimit(1).minimumScaleFactor(0.60)
                    Text(timeline.date.formatted(date: .complete, time: .omitted))
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var services: some View {
        panel("SERVICES", "waveform.path") {
            statusRow("Model", intelligence.configuration.displayName, tint: .white)
            statusRow("Local AI", intelligence.backendStatus.detail, tint: intelligence.backendStatus.isConnected ? CoreField.ice : .orange)
            statusRow("Voice", voice.status.activeEngine ?? voice.status.phase.rawValue.capitalized,
                      tint: voice.status.phase == .error ? .orange : CoreField.ice)
            statusRow("Wake", runtime.wakeStatus, tint: .secondary)
            statusRow("Memory", intelligence.memoryError != nil ? "Unavailable" : "\(intelligence.memories.count) loaded notes",
                      tint: intelligence.memoryError != nil ? .orange : .secondary)
        }
    }

    private var activity: some View {
        panel("RECENT ACTIVITY", "list.bullet.rectangle") {
            if intelligence.activity.isEmpty {
                Text("No activity yet").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(intelligence.activity.prefix(3)) { event in
                HStack(alignment: .top, spacing: 6) {
                    Circle().fill(CoreField.gold).frame(width: 4, height: 4).padding(.top, 5)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(event.title).font(.caption).lineLimit(2)
                        Text(event.occurredAt, style: .relative)
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func statusRow(_ label: String, _ value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.caption).foregroundStyle(tint).lineLimit(2)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func panel<Content: View>(_ title: String, _ icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(CoreField.ice)
                Text(title).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(0.9)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            Rectangle().fill(.white.opacity(0.10)).frame(height: 1)
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jarvisGlass(cornerRadius: 15, tint: .cyan.opacity(0.12), glowIntensity: 0.35)
    }
}

/// Gaps are real missing measurements. No fabricated history or interpolation.
private struct MetricTrace: View {
    let samples: [Double?]
    let tint: Color
    var body: some View {
        Canvas { context, size in
            var baseline = Path()
            baseline.move(to: CGPoint(x: 0, y: size.height - 1))
            baseline.addLine(to: CGPoint(x: size.width, y: size.height - 1))
            context.stroke(baseline, with: .color(.white.opacity(0.09)), lineWidth: 0.6)
            var trace = Path()
            var previousValid = false
            for (i, value) in samples.enumerated() {
                guard let value, value.isFinite, (0...1).contains(value) else {
                    previousValid = false; continue
                }
                let x = size.width * CGFloat(i) / CGFloat(max(1, samples.count - 1))
                let y = 2 + (size.height - 4) * CGFloat(1 - value)
                let point = CGPoint(x: x, y: y)
                if previousValid { trace.addLine(to: point) }
                else { trace.move(to: point) }
                previousValid = true
                context.fill(Path(ellipseIn: CGRect(x: x-1.2, y: y-1.2, width: 2.4, height: 2.4)),
                             with: .color(tint.opacity(0.70)))
            }
            context.stroke(trace, with: .color(tint), style: StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round))
        }
    }
}
