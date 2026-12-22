import SwiftUI
import JARVISCore
import JARVISServices

/// A visual introduction, not an initialization barrier. The existing runtime
/// starts independently and a missed/failed service is never reported as ready.
struct LaunchSequence: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @ObservedObject var battery: BatteryLink
    let finish: () -> Void
    @State private var start = Date()
    private let duration = 4.2

    var body: some View {
        GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                let elapsed = max(0, timeline.date.timeIntervalSince(start))
                let progress = min(1, elapsed / duration)
                ZStack {
                    Color(red: 0.009, green: 0.020, blue: 0.039)
                    RadialGradient(colors: [CoreField.ice.opacity(0.095), .clear],
                                   center: .center, startRadius: 0, endRadius: 370)
                    VStack(spacing: 12) {
                        HStack {
                            Label("J.A.R.V.I.S.  /  NATIVE", systemImage: "circle.hexagongrid.fill")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .tracking(1.8)
                                .foregroundStyle(CoreField.ice)
                            Spacer()
                            Button("Skip intro", action: finish)
                                .buttonStyle(.bordered)
                                .keyboardShortcut(.cancelAction)
                        }
                        Spacer(minLength: 0)
                        HStack(alignment: .center, spacing: 14) {
                            checks(progress: progress)
                                .frame(width: min(220, geometry.size.width * 0.25), alignment: .leading)
                            CoreField(time: elapsed, amplitude: 0, phase: .idle, boot: progress)
                                .frame(width: min(410, geometry.size.width * 0.43),
                                       height: min(410, geometry.size.height * 0.58))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 12) {
                                Text(timeline.date.formatted(date: .omitted, time: .shortened))
                                    .font(.system(size: 32, weight: .light, design: .monospaced))
                                    .monospacedDigit()
                                    .minimumScaleFactor(0.65)
                                    .lineLimit(1)
                                Text(timeline.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption).foregroundStyle(.secondary)
                                Rectangle().fill(CoreField.gold.opacity(0.65)).frame(width: 32, height: 1)
                                Text(progress < 0.35 ? "Initializing field" :
                                     progress < 0.70 ? "Checking services" : "Opening command deck")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .foregroundStyle(CoreField.gold)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Spacer(minLength: 0)
                        VStack(spacing: 9) {
                            Text("J . A . R . V . I . S .")
                                .font(.system(size: 23, weight: .light, design: .monospaced))
                                .tracking(3)
                                .foregroundStyle(.white.opacity(0.94))
                            ProgressView(value: progress)
                                .progressViewStyle(.linear)
                                .tint(CoreField.ice)
                                .frame(maxWidth: 230)
                                .accessibilityLabel("Intro progress")
                            Text("Native interface • service status updates independently")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.bottom, 12)
                    }
                    .padding(30)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            start = .now
            do { try await Task.sleep(for: .seconds(duration)) }
            catch { return }
            guard !Task.isCancelled else { return }
            finish()
        }
    }

    private func checks(progress: Double) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("SYSTEM STATUS")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .tracking(1.6).foregroundStyle(CoreField.gold)
            check("Interface", "Loaded", true, progress, 0.08)
            check("Local AI", intelligence.backendStatus.detail, intelligence.backendStatus.isConnected, progress, 0.23)
            check("Voice", voice.status.phase == .error ? "Attention" : voice.status.phase.rawValue.capitalized,
                  voice.status.phase != .error, progress, 0.36)
            check("Mac", appState.systemMetricsError != nil ? "Unavailable" :
                    appState.systemMetrics != nil ? "Sample received" : "Sampling",
                  appState.systemMetrics != nil, progress, 0.49)
            check("Phone link", runtime.preferences.phoneSharing ? battery.status : "Disabled",
                  battery.current != nil, progress, 0.61)
        }
        .accessibilityElement(children: .contain)
    }

    private func check(_ name: String, _ status: String, _ good: Bool, _ progress: Double, _ threshold: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(good ? CoreField.ice : CoreField.gold.opacity(0.6)).frame(width: 5, height: 5)
                Text(name.uppercased()).font(.system(size: 10, weight: .semibold, design: .monospaced))
                Spacer()
            }
            Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Rectangle().fill(.white.opacity(0.10)).frame(height: 1)
        }
        .opacity(progress >= threshold ? 1 : 0)
        .accessibilityHidden(progress < threshold)
    }
}
