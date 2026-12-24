import SwiftUI
import JARVISCore
import JARVISServices

struct DeckCoreBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        if let next = nextValue() { value = next }
    }
}

/// A live overview, not a second assistant. Every action enters the same
/// conversation/workspace pipeline; no additional connected-data requests.
struct CommandDeck<Popup: View>: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @ObservedObject var battery: BatteryLink
    let popupKind: DeckPopupKind?
    var animationEnabled = true
    var awaitingLaunch = false
    /// False while the intro still owns the screen.
    var chrome = true
    var window = CGSize.zero
    let popup: () -> Popup
    @State private var samples: [SystemMetrics] = []
    @AppStorage("jarvis.space3d") private var space3D = true
    @State private var spaceFailed = false
    @State private var focused = false
    @State private var viewMoved = false
    @State private var zoomed = 1.0
    private var usesSpace: Bool { space3D && !spaceFailed }
    private var level: Double {
        guard voice.status.phase == .listening || voice.status.phase == .speaking else { return 0 }
        return Double(VoiceAudio.meter(voice.status.phase == .listening ? voice.status.inputLevel : voice.outputLevel))
    }

    private var phase: VoicePhase {
        if voice.status.phase != .idle { return voice.status.phase }
        return runtime.contextualBusy || intelligence.isGenerating || runtime.switchingToTarget ? .processing : .idle
    }

    var body: some View {
        GeometryReader { geometry in
            let side = min(208, max(166, geometry.size.width * 0.205))
            let coreSize = usesSpace ? min(380, max(140, geometry.size.height - 150)) : min(410, max(140, geometry.size.height - 140))
            let placement = popupKind.map { DeckPopupPlacement.fit(kind: $0, availableWidth: Double(geometry.size.width)) }
            let panelHeight = max(260, geometry.size.height - 28)
            ScrollView {
                if let placement, placement.side == .below {
                    // Compact workspaces need the width of the window. The
                    // core remains live above the panel and composer.
                    VStack(spacing: 12) {
                        centerStage(coreSize: min(180, coreSize), compact: true)
                        popup().frame(width: CGFloat(placement.width), height: max(400, panelHeight * 0.80))
                            .transition(panelTransition)
                    }
                    .padding(.horizontal, 22).padding(.vertical, 12)
                } else {
                    HStack(alignment: .top, spacing: 18) {
                        if let placement, placement.side == .leading {
                            popup().frame(width: CGFloat(placement.width), height: panelHeight)
                                .transition(panelTransition)
                        } else if !usesSpace && (placement == nil || placement?.keepOppositeColumn == true) {
                            VStack(spacing: 9) {
                                telemetry
                                devicePanel
                            }.frame(width: side)
                        }
                        centerStage(coreSize: coreSize, compact: false)
                            .frame(maxWidth: .infinity)
                        if let placement, placement.side == .trailing {
                            popup().frame(width: CGFloat(placement.width), height: panelHeight)
                                .transition(panelTransition)
                        } else if !usesSpace && (placement == nil || placement?.keepOppositeColumn == true) {
                            VStack(spacing: 9) {
                                clockPanel
                                services
                                activity
                            }.frame(width: side)
                        }
                    }
                    .padding(.horizontal, 22).padding(.vertical, 12)
                    .frame(minHeight: max(0, geometry.size.height))
                }
            }
            .scrollIndicators(.automatic)
            .opacity(focused ? 0 : 1)
            .allowsHitTesting(!focused)
            .accessibilityHidden(focused)
        }
        .backgroundPreferenceValue(DeckCoreBounds.self) { anchor in
            if usesSpace && animationEnabled {
                GeometryReader { geometry in
                    SpaceStage(model: runtime.space, core: anchor.map { geometry[$0] }, deck: geometry.frame(in: .named("window")), window: window, level: level, busy: phase == .processing,
                               failed: phase == .error, showsAreas: showsAreas, unavailable: { spaceFailed = true })
                }
            }
        }
        .overlay {
            if !awaitingLaunch || usesSpace && chrome {
                SpaceOverlay(model: runtime.space, center: runtime.missions, battery: battery, drawn: usesSpace, showsAreas: showsAreas)
            }
        }
        .onReceive(runtime.space.$focused) { id in
            if reduced { focused = id != nil } else { withAnimation(.easeOut(duration: 0.3)) { focused = id != nil } }
        }
        .onReceive(runtime.space.$viewMoved) { viewMoved = $0 }
        // Anything new to read or approve brings the deck back.
        .onChange(of: popupKind) { _, kind in if kind != nil { runtime.space.leave() } }
        .onChange(of: usesSpace) { _, on in if !on { runtime.space.stopHands() } }
        .onDisappear { runtime.space.leave(); runtime.space.stopHands() }
        .animation(reduced ? nil : .spring(response: 0.42, dampingFraction: 0.84), value: popupKind)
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

    private var showsAreas: Bool { popupKind == nil && (!awaitingLaunch || usesSpace) }

    private var panelTransition: AnyTransition { reduced ? .identity : .opacity.combined(with: .scale(scale: 0.98)) }

    private func centerStage(coreSize: CGFloat, compact: Bool) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                Circle().fill(phase == .error ? Color.orange : CommandPalette.gold).frame(width: 4, height: 4)
                Text(phase == .idle ? "STANDBY" : phase.rawValue.uppercased())
                    .font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1.5)
            }
            .foregroundStyle(CommandPalette.gold)
            .shadow(color: .black, radius: 3).shadow(color: .black.opacity(0.8), radius: 6)
            .opacity(chrome ? 1 : 0)
            .overlay(alignment: .trailing) {
                if usesSpace && viewMoved {
                    Button("Reset view") { runtime.space.leave() }.buttonStyle(.plain).font(.caption).fixedSize()
                        .foregroundStyle(CommandPalette.muted).offset(x: 80)
                }
            }
            Button {
                runtime.pressVoiceButton()
            } label: {
                ZStack {
                    if animationEnabled && !usesSpace {
                        CommandCore(level: voice.status.phase == .listening ? voice.status.inputLevel : voice.outputLevel,
                                    phase: phase)
                    } else {
                        Color.clear // The space draws the core, or the intro still does.
                    }
                }
                .aspectRatio(1, contentMode: .fit)
                .frame(maxWidth: coreSize)
                .anchorPreference(key: DeckCoreBounds.self, value: .bounds) { $0 }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // A drag turns the space and must not also press the button.
            .highPriorityGesture(SpaceLook.drag(runtime.space), including: usesSpace ? .all : .subviews)
            .simultaneousGesture(MagnifyGesture().onChanged { value in
                runtime.space.zoom(value.magnification / zoomed); zoomed = value.magnification
            }.onEnded { _ in zoomed = 1 }, including: usesSpace ? .all : .subviews)
            .accessibilityLabel(runtime.continuousVoiceActive ? "End continuous conversation" : voice.status.phase == .listening ? "Finish listening" : "Talk to JARVIS")
            .accessibilityValue(phase.rawValue)
            .disabled(!runtime.continuousVoiceActive && (voice.status.phase == .transcribing || voice.status.phase == .requestingMicrophone))
            .help(runtime.continuousVoiceActive ? "End continuous conversation" : voice.status.phase == .listening ? "Finish listening" : "Start listening")
            VStack(spacing: 5) {
                Text("J.A.R.V.I.S.")
                    .font(.system(size: 27, weight: .medium, design: .monospaced))
                    .tracking(4.2).lineLimit(1).minimumScaleFactor(0.65)
                    .foregroundStyle(CommandPalette.ivory)
                Text(runtime.continuousVoiceActive ? "CONTINUOUS VOICE  ·  " + (phase == .idle ? "READY" : phase.rawValue.uppercased()) :
                     phase == .idle ? "Speak or type a command" :
                     phase == .requestingMicrophone ? "Requesting microphone" : phase.rawValue.capitalized)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(CommandPalette.muted)
            }
            .shadow(color: .black, radius: 3).shadow(color: .black.opacity(0.8), radius: 6)
            .opacity(chrome ? 1 : 0)
            // In the space the cores themselves are the way in.
            if !compact && !usesSpace {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                    ForEach(SpaceCore.allCases) { area in
                        Button { runtime.sounds.play(.navigate); runtime.space.fly(to: area) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: area.icon).foregroundStyle(CommandPalette.gold)
                                Text(area.title).lineLimit(1).minimumScaleFactor(0.8)
                                Spacer(minLength: 0)
                            }
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 9).padding(.vertical, 7)
                            .background(CommandPalette.elevated.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.frame(maxWidth: 380).padding(.top, 4)
            }
        }
        .padding(.vertical, 3)
    }

    private var telemetry: some View {
        panel("MAC TELEMETRY", "cpu", order: 1,
              waitingForSample: appState.systemMetrics == nil && appState.systemMetricsError == nil) {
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
                        .font(.caption2).foregroundStyle(fresh ? CommandPalette.gold : .orange)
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
            MetricTrace(samples: history, tint: fresh ? CommandPalette.green : .gray)
                .frame(height: 18)
                .accessibilityHidden(true)
        }.accessibilityElement(children: .combine)
    }

    private var devicePanel: some View {
        panel("PHONE LINK", "iphone", order: 2,
              waitingForSample: runtime.preferences.phoneSharing && battery.sharingActive &&
                !battery.registrations.isEmpty && !battery.devices.values.contains(where: \.validReading)) {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                if !runtime.preferences.phoneSharing {
                    Text("Sharing disabled").font(.caption).foregroundStyle(.secondary)
                } else if let last = battery.devices.values.filter(\.validReading).max(by: { $0.observedAt < $1.observedAt }) {
                    let fresh = battery.sharingActive && last.isCurrent(at: timeline.date)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(last.deviceName).font(.caption).lineLimit(1)
                        HStack {
                            Text("\(last.percent)%")
                                .contentTransition(.numericText(value: Double(last.percent)))
                                .animation(reduced ? nil : .easeOut(duration: 0.38), value: last.percent)
                                .font(.system(size: 25, weight: .light, design: .monospaced))
                            Spacer()
                            Image(systemName: last.charging ? "bolt.circle.fill" : "battery.\(Int((Double(last.percent) / 25).rounded()) * 25)percent")
                                .foregroundStyle(fresh ? CommandPalette.gold : .orange)
                        }
                        GeometryReader { track in
                            Capsule().fill(CommandPalette.divider)
                                .overlay(alignment: .leading) {
                                    Capsule().fill(fresh ? CommandPalette.gold : .orange)
                                        .frame(width: track.size.width * CGFloat(last.percent) / 100)
                                        .animation(reduced ? nil : .easeOut(duration: 0.4), value: last.percent)
                                }
                        }
                        .frame(height: 3)
                        .accessibilityHidden(true)
                        Text(fresh ? (last.charging ? "Charging" : "Not charging") :
                                    (last.charging ? "Last known: charging" : "Last known: not charging"))
                            .font(.caption2).foregroundStyle(.secondary)
                        Text(fresh ? "Current • authenticated" : "Last known • stale")
                            .font(.caption2).foregroundStyle(fresh ? CommandPalette.gold : .orange)
                        Text(last.observedAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    Text(battery.status).font(.caption).foregroundStyle(.secondary)
                    Text("No authenticated report").font(.caption2).foregroundStyle(.orange)
                }
            }
            .animation(reduced ? nil : .easeOut(duration: 0.32), value: battery.devices.count)
        }
    }

    private var clockPanel: some View {
        panel("LOCAL TIME", "clock", order: 0) {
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
        panel("SERVICES", "waveform.path", order: 3) {
            statusRow("Model", intelligence.configuration.displayName, tint: .white)
            statusRow("AI service", intelligence.backendStatus.detail, tint: intelligence.backendStatus.isConnected ? CommandPalette.gold : .orange)
            statusRow("Voice", voice.status.activeEngine ?? voice.status.phase.rawValue.capitalized,
                      tint: voice.status.phase == .error ? .orange : CommandPalette.gold)
            statusRow("Wake", runtime.wakeStatus, tint: .secondary)
            statusRow("Memory", intelligence.memoryError != nil ? "Unavailable" : "\(intelligence.memories.count) loaded notes",
                      tint: intelligence.memoryError != nil ? .orange : .secondary)
        }
    }

    private var activity: some View {
        panel("RECENT ACTIVITY", "list.bullet.rectangle", order: 4) {
            if intelligence.activity.isEmpty {
                Text("No activity yet").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(intelligence.activity.prefix(3)) { event in
                HStack(alignment: .top, spacing: 6) {
                    Circle().fill(CommandPalette.gold).frame(width: 4, height: 4).padding(.top, 5)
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

    private func panel<Content: View>(_ title: String, _ icon: String, order: Int, waitingForSample: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(CommandPalette.gold)
                Text(title).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(0.9).foregroundStyle(CommandPalette.gold)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            Rectangle().fill(CommandPalette.divider).frame(height: 1)
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(PanelReveal(waiting: awaitingLaunch, order: order, waitingForSample: waitingForSample))
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CommandPalette.elevated.opacity(0.30), in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(CommandPalette.divider, lineWidth: 0.7))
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

/// Preserve the measured layout while the real values arrive. One sweep per
/// launch, never a loop on a timer or a trigger for another network request.
private struct PanelReveal: ViewModifier {
    let waiting: Bool
    let order: Int
    let waitingForSample: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var pending = false
    @State private var swept = false
    @State private var gracePeriod = false

    func body(content: Content) -> some View {
        let masked = !reduced && (waiting || pending || (gracePeriod && waitingForSample))
        content
            .opacity(masked ? 0 : 1)
            .accessibilityHidden(masked)
            .allowsHitTesting(!masked)
            .overlay {
                if masked {
                    GeometryReader { proxy in
                        let width = proxy.size.width
                        let band = LinearGradient(colors: [.clear, CommandPalette.gold.opacity(0.55), .clear],
                                                  startPoint: .leading, endPoint: .trailing)
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(0..<max(1, Int(proxy.size.height / 14)), id: \.self) { index in
                                Capsule()
                                    .fill(Color.white.opacity(0.08))
                                    .frame(width: width * (index % 3 == 1 ? 0.6 : 0.9), height: 5)
                            }
                        }
                        .overlay(alignment: .leading) {
                            band.frame(width: width * 0.55)
                                .offset(x: swept ? width : -width * 0.55)
                                .blendMode(.sourceAtop)
                        }
                        .compositingGroup()
                    }
                    .clipped()
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }
            }
            .animation(reduced ? nil : .easeOut(duration: 0.25), value: waitingForSample)
            .onChange(of: waiting, initial: true) { _, active in
                if active {
                    gracePeriod = false
                    pending = true
                    swept = false
                }
            }
            .task(id: waiting) {
                guard !waiting, pending else { return }
                guard !reduced else { pending = false; return }
                do {
                    try await Task.sleep(for: .milliseconds(50 + 115 * order))
                    withAnimation(.easeInOut(duration: 0.38)) { swept = true }
                    try await Task.sleep(for: .milliseconds(320))
                    gracePeriod = true
                    withAnimation(.easeOut(duration: 0.25)) { pending = false }
                    // Give a paired phone or the first Mac sample a short grace
                    // period. Offline panels must still reach their real state.
                    try await Task.sleep(for: .milliseconds(1100))
                    withAnimation(.easeOut(duration: 0.25)) { gracePeriod = false }
                } catch { return }
            }
    }
}
