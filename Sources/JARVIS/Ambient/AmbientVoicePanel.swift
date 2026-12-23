import AppKit
import SwiftUI
import JARVISServices
import JARVISCore

@MainActor
final class AmbientVoicePanel {
    private var panel: NSPanel?
    func show(voice: VoiceCoordinator, cancel: @escaping () -> Void) {
        if let panel { panel.orderFrontRegardless(); return }
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        let window = NSPanel(contentRect: NSRect(x: frame.midX - 150, y: frame.maxY - 146, width: 300, height: 112),
                             styleMask: [.nonactivatingPanel, .titled, .resizable], backing: .buffered, defer: false)
        window.title = "J.A.R.V.I.S. Voice"; window.titleVisibility = .visible; window.titlebarAppearsTransparent = true
        window.isOpaque = false; window.backgroundColor = .clear; window.isMovableByWindowBackground = true
        window.level = .floating; window.hidesOnDeactivate = false; window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.standardWindowButton(.closeButton)?.isHidden = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.contentView = NSHostingView(rootView: VoiceWakeCard(voice: voice, cancel: cancel))
        window.minSize = NSSize(width: 260, height: 110)
        window.setFrameAutosaveName("jarvis.voice.popup")
        panel = window; window.orderFrontRegardless()
    }
    func hide() { panel?.orderOut(nil) }
}
private struct VoiceWakeCard: View {
    @ObservedObject var voice: VoiceCoordinator
    let cancel: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                AmbientCore(level: voice.status.phase == .listening ? voice.status.inputLevel : voice.outputLevel, active: voice.status.phase != .idle, phase: voice.status.phase).frame(width: 42, height: 42)
                VStack(alignment: .leading) {
                    Text("J.A.R.V.I.S.").font(.headline)
                    Text(voice.status.phase.rawValue.capitalized).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: cancel) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).help("Cancel")
            }
            ProgressView(value: Double(voice.status.phase == .listening ? voice.status.inputLevel : voice.outputLevel)).tint(CommandPalette.gold)
        }.padding(17).background(DesktopGlass().clipShape(RoundedRectangle(cornerRadius: 21)))
            .jarvisGlass(cornerRadius: 21, tint: CommandPalette.gold.opacity(0.28), glowIntensity: 0.6).preferredColorScheme(.dark)
    }
}
