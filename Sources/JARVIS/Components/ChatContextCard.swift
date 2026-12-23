import SwiftUI
import JARVISCore
import JARVISServices

/// Shared data-driven card for inline chat and floating desktop HUD.
struct ChatContextCard: View {
    let presentation: HUDPresentation
    var float: (() -> Void)? = nil
    var details: (() -> Void)? = nil
    var p: HUDPresentation { presentation }
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 11) {
                Image(systemName: p.topic.symbol).font(.system(size: 19, weight: .medium)).foregroundStyle(CommandPalette.gold)
                    .frame(width: 37, height: 37).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.topic.title).font(.system(size: 16, weight: .semibold))
                    Text(p.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                if let details { Button("Details", action: details).buttonStyle(.plain).font(.caption).foregroundStyle(CommandPalette.gold) }
                if let float {
                    Button(action: float) { Image(systemName: "macwindow.on.rectangle").frame(width: 30, height: 28) }
                        .buttonStyle(.plain).help("Float on desktop").accessibilityLabel("Float on desktop")
                }
            }
            ContextCardBody(presentation: p)
            Text("Updated " + p.observedAt.formatted(date: .omitted, time: .shortened))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .leading)
        .jarvisGlass(cornerRadius: 24, tint: CommandPalette.gold.opacity(0.26), glowIntensity: 0.73)
    }
}

struct ContextCardBody: View {
    let presentation: HUDPresentation
    var p: HUDPresentation { presentation }
    @State private var expanded: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            if p.unavailable {
                Label(p.speech, systemImage: "exclamationmark.circle")
                    .foregroundStyle(.orange).font(.callout).textSelection(.enabled)
            } else {
                if p.topic == .phoneBattery, let battery = p.metrics.first {
                    HStack(spacing: 17) {
                        Image(systemName: "iphone").font(.system(size: 54, weight: .ultraLight)).foregroundStyle(CommandPalette.gold)
                        VStack(alignment: .leading, spacing: 7) {
                            Text(battery.value).font(.system(size: 43, weight: .light, design: .rounded)).monospacedDigit()
                            if let fraction = battery.fraction {
                                meter(fraction, tint: fraction < 0.2 ? .orange : .green)
                            }
                            Text(p.metrics.dropFirst().first?.value ?? battery.label).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else if p.topic == .weather, let temp = p.metrics.first(where: { $0.label == "Temperature" }) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(temp.value).font(.system(size: 48, weight: .light, design: .rounded)).monospacedDigit()
                            Text(p.metrics.first(where: { $0.label == "Conditions" })?.value ?? "").foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: weatherSymbol).font(.system(size: 44, weight: .ultraLight)).foregroundStyle(CommandPalette.gold)
                    }
                    metricGrid(p.metrics.filter { !["Temperature", "Conditions"].contains($0.label) })
                } else if !p.metrics.isEmpty { metricGrid(p.metrics) }
                ForEach(p.entries) { entry in
                    VStack(alignment: .leading, spacing: 7) {
                        Button {
                            expanded = expanded == entry.id ? nil : entry.id
                        } label: {
                            HStack(alignment: .center, spacing: 10) {
                                RoundedRectangle(cornerRadius: 2).fill(p.topic == .calendar ? Color.indigo : CommandPalette.gold)
                                    .frame(width: 3, height: 34)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.title).font(.callout.weight(.semibold)).lineLimit(2)
                                    Text(entry.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                }
                                Spacer(minLength: 6)
                                if !entry.detail.isEmpty { Image(systemName: expanded == entry.id ? "chevron.up" : "chevron.down").font(.caption2) }
                            }
                        }.buttonStyle(.plain)
                        if expanded == entry.id && !entry.detail.isEmpty {
                            Text(entry.detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 13))
                        .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.07)))
                }
                if p.metrics.isEmpty && p.entries.isEmpty { Text(p.speech).font(.callout).textSelection(.enabled) }
            }
        }.onChange(of: p.id) { _, _ in expanded = nil }
    }
    private var weatherSymbol: String {
        switch p.metrics.first(where: { $0.label == "Conditions" })?.value {
        case "Clear": "sun.max"
        case "Rain": "cloud.rain"
        case "Snow": "cloud.snow"
        case "Thunderstorm": "cloud.bolt.rain"
        case "Fog": "cloud.fog"
        default: "cloud"
        }
    }
    private func metricGrid(_ metrics: [HUDMetric]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 116), spacing: 9)], spacing: 9) {
            ForEach(metrics) { metric in
                VStack(alignment: .leading, spacing: 8) {
                    Text(metric.label).font(.caption).foregroundStyle(.secondary)
                    Text(metric.value).font(.system(size: 23, weight: .medium, design: .rounded))
                        .monospacedDigit().lineLimit(2).minimumScaleFactor(0.65)
                    if let value = metric.fraction { meter(value, tint: value > 0.9 ? .orange : CommandPalette.gold) }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.08)))
            }
        }
    }
    private func meter(_ fraction: Double, tint: Color) -> some View {
        GeometryReader { geo in
            Capsule().fill(.white.opacity(0.10))
                .overlay(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [tint.opacity(0.7), tint], startPoint: .leading, endPoint: .trailing))
                        .frame(width: geo.size.width * CGFloat(min(1, max(0, fraction))))
                }
        }.frame(height: 7).accessibilityLabel("Level").accessibilityValue("\(Int(fraction * 100)) percent")
    }
}

struct InlineActionReview: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var core: ApplicationCore
    let progress: AutonomyTaskProgress
    let messageID: UUID
    private var current: Bool {
        core.autonomyMessageID == messageID && core.autonomyConversationID == core.activeConversationID &&
        core.autonomyProgress?.id == progress.id && core.autonomyProgress?.needsApproval == true
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Computer action", systemImage: "cursorarrow.rays").font(.headline)
                Spacer()
                Text(progress.phase.rawValue.capitalized).font(.caption.weight(.medium)).foregroundStyle(current ? .orange : CommandPalette.gold)
            }
            Text(progress.statusMessage).font(.callout)
            if let app = progress.perception?.frontmostAppName {
                Label(app, systemImage: "macwindow").foregroundStyle(.secondary).font(.caption)
            }
            if let window = progress.perception?.focusedWindowTitle { Text(window).font(.caption).foregroundStyle(.secondary) }
            if let plan = progress.plan, plan.status == .unverified {
                ForEach(plan.steps) { step in Label(step.title, systemImage: "eye").font(.caption) }
            }
            ForEach(progress.actions) { action in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: action.status == .succeeded ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(action.status == .succeeded ? Color.green : Color.gray)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(action.description).font(.callout)
                        Text(action.status.rawValue.capitalized).font(.caption).foregroundStyle(.secondary)
                        if let error = action.errorMessage { Text(error).font(.caption).foregroundStyle(.orange) }
                    }
                }
            }
            if current {
                Text(runtime.approving ? "Switch to the reviewed target window now." : "Review the target and actions. Approval gives you three seconds to switch windows.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Reject", role: .destructive) { runtime.stopAll() }.buttonStyle(.bordered)
                    Spacer()
                    Button(runtime.approving ? "Switch windows…" : "Approve reviewed action") { runtime.approveAction(progress.id) }
                        .buttonStyle(.borderedProminent).tint(.blue)
                        .disabled(runtime.approving || core.isGenerating || !core.computerControlEnabledPreference || core.emergencyStopped)
                }
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .jarvisGlass(cornerRadius: 20, tint: CommandPalette.gold.opacity(0.20), glowIntensity: 0.65)
    }
}
