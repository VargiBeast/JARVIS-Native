import SwiftUI
import JARVISCore

/// Presets and sliders for the space. The same controls sit in Settings and beside the live picture.
struct GraphicsControls: View {
    @ObservedObject var space: SpaceModel
    /// In Settings the sliders stay folded, since the picture can't be seen from there.
    var compact = false
    @State private var open = false
    @AppStorage("jarvis.space3d") private var space3D = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Picker("Quality", selection: preset) {
                    ForEach(GraphicsSettings.Preset.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                Text(space.graphics.preset.detail).font(.callout).foregroundStyle(.secondary)
                if !space3D { Button("Turn on the 3D space") { space3D = true } }
            }
            if space.graphics.isTraced {
                report
                if compact { DisclosureGroup("All sliders", isExpanded: $open) { sliders.padding(.top, 12) } } else { sliders }
            }
        }
    }

    private var sliders: some View {
        VStack(alignment: .leading, spacing: 18) {
            part("Quality") {
                slider("Resolution", \.resolution, 0.4...1.5, percent)
                slider("Surface detail", \.detail, 1.5...6) { String(format: "%.1f", $0) }
                choice("Shadows", \.shadows, ["Off", "Planets", "Everything"])
                choice("Reflections", \.reflections, ["Off", "1×", "2×", "3×"])
                Picker("Frame rate", selection: value(\.frameRate)) { ForEach(GraphicsSettings.frameRates, id: \.self) { Text("\($0)").tag($0) } }.pickerStyle(.segmented)
                Toggle("Smooth edges", isOn: value(\.smoothing))
                Toggle("Lower the resolution when it gets slow", isOn: value(\.adaptive))
                Toggle("Make room while the AI thinks", isOn: value(\.yields))
            }
            part("Light") {
                slider("Brightness of all lights", \.light, 0.2...2, percent)
                slider("Sun", \.sun, 0...2, percent)
                slider("Glow", \.glow, 0...2.5, percent)
                slider("Light beams", \.beams, 0...2, percent)
                slider("Mirror floor", \.floor, 0...1, percent)
            }
            part("Scene") {
                slider("Surface depth", \.relief, 0...2, percent)
                slider("Particles", \.particles, 0...2, percent)
                slider("Stars", \.stars, 0...3, percent)
                slider("Nebula", \.nebula, 0...2, percent)
            }
            part("Camera") {
                slider("Focus blur", \.focus, 0...1.5, percent)
                slider("Exposure", \.exposure, 0.4...2, percent)
                slider("Contrast", \.contrast, 0.8...1.4, percent)
                slider("Color", \.saturation, 0...1.6, percent)
                slider("Lens edges", \.lens, 0...1, percent)
                slider("Film grain", \.grain, 0...1, percent)
            }
            Button("Back to High") { space.graphics = GraphicsSettings(.high) }
        }
    }

    /// Choosing Custom keeps the picture as it is and lets the sliders take over.
    private var preset: Binding<GraphicsSettings.Preset> {
        Binding(get: { space.graphics.preset }, set: { next in
            if next == .custom { space.graphics.preset = .custom } else { space.graphics = GraphicsSettings(next) }
        })
    }
    private func value<T: Equatable>(_ path: WritableKeyPath<GraphicsSettings, T>) -> Binding<T> {
        Binding(get: { space.graphics[keyPath: path] }, set: { next in
            guard space.graphics[keyPath: path] != next else { return }
            var changed = space.graphics
            changed[keyPath: path] = next; changed.preset = .custom
            space.graphics = changed
        })
    }
    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

    private var report: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let now = space.graphicsReport
            Text(now.width == 0 ? "Open the space to see how fast it draws." : "Drawing \(now.width) × \(now.height) in \(String(format: "%.1f", now.milliseconds)) ms")
                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
    }
    private func part<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).foregroundStyle(CommandPalette.gold)
            content()
        }
    }
    private func slider(_ title: String, _ path: WritableKeyPath<GraphicsSettings, Double>, _ range: ClosedRange<Double>, _ text: @escaping (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                Spacer()
                Text(text(space.graphics[keyPath: path])).monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: value(path), in: range).labelsHidden().accessibilityLabel(title).accessibilityValue(text(space.graphics[keyPath: path]))
        }
    }
    private func choice(_ title: String, _ path: WritableKeyPath<GraphicsSettings, Int>, _ names: [String]) -> some View {
        Picker(title, selection: value(path)) { ForEach(names.indices, id: \.self) { Text(names[$0]).tag($0) } }.pickerStyle(.segmented)
    }
}

/// Lies beside the space, so every change shows at once.
struct GraphicsPanel: View {
    @ObservedObject var space: SpaceModel
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Graphics").font(.title3.weight(.semibold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark").frame(width: 28, height: 28).contentShape(Rectangle()) }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("Close")
            }
            .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 8)
            ScrollView { GraphicsControls(space: space).padding(18).padding(.top, -8) }
        }
        .frame(width: 400)
        .frame(maxHeight: .infinity)
        .background(CommandPalette.elevated.opacity(0.94), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(CommandPalette.divider))
        .shadow(color: .black.opacity(0.5), radius: 24, y: 10)
        .padding(.top, 90).padding(.bottom, 18).padding(.trailing, 18)
    }
}
