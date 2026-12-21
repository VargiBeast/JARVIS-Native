import SwiftUI
import AppKit

@MainActor enum DashboardArt {
    private static let bundle = Bundle.main.url(forResource: "JARVIS_JARVIS", withExtension: "bundle")
        .flatMap { Bundle(url: $0) } ?? Bundle.module

    static let projection = load("Projection")
    static let twilight = load("Twilight")

    private static func load(_ name: String) -> Image {
        if let url = bundle.url(forResource: name, withExtension: "png"),
           let image = NSImage(contentsOf: url) { return Image(nsImage: image) }
        return Image(name, bundle: bundle)
    }
}

struct Projection: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width * 0.515, geo.size.height * 0.94, max(420, (geo.size.width - 790) * 1.65))
            ZStack {
                DashboardArt.projection
                    .resizable()
                    .mask(RadialGradient(colors: [.white, .white, .clear], center: .center,
                                         startRadius: d * 0.25, endRadius: d * 0.54))
                Ellipse()
                    .fill(.cyan.opacity(active ? 0.62 : 0.18))
                    .frame(width: d * 0.32, height: d * 0.035)
                    .blur(radius: 12).blendMode(.plusLighter)
                    .offset(y: d * 0.268)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: active)
                VStack(spacing: d * 0.006) {
                    Text("J.A.R.V.I.S.")
                        .font(.system(size: d * 0.056, weight: .medium, design: .rounded))
                        .tracking(d * 0.007)
                        .scaleEffect(x: 1.35, y: 1)
                    Text("YOUR PERSONAL ASSISTANT")
                        .font(.system(size: d * 0.018, weight: .semibold))
                        .tracking(d * 0.0058)
                }
                .foregroundStyle(.white.gradient)
                .shadow(color: .blue, radius: 7)
                .background(Ellipse().fill(.black.opacity(0.79)).frame(width: d * 0.52, height: d * 0.14).blur(radius: 18))
            }
            .frame(width: d, height: d)
            .position(x: geo.size.width / 2, y: geo.size.height * 0.49)
        }.allowsHitTesting(false)
    }
}

struct SignalBars: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.08, paused: reduced || !active)) { tick in
            Canvas { context, size in
                let t = active && !reduced ? tick.date.timeIntervalSinceReferenceDate * 6 : 0
                for i in 0..<32 {
                    let x = CGFloat(i) / 32
                    let amplitude = abs(sin(Double(i) * 5.8 + t) * cos(Double(i) * 1.32 - t))
                    let distance = (Double(x) - 0.67) * 4
                    let h = 2 + (size.height - 2) * CGFloat(amplitude * exp(-distance * distance))
                    context.fill(Path(CGRect(x: x * size.width, y: size.height - h, width: 2, height: h)), with: .color(.cyan))
                }
            }
        }.shadow(color: .blue, radius: 4).accessibilityHidden(true)
    }
}
