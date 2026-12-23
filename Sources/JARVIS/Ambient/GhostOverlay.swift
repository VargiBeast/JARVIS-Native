import AppKit
import SwiftUI

/// Shows what JARVIS is about to do, on top of the real window. It never takes clicks.
@MainActor
final class GhostOverlay {
    private var panel: NSPanel?

    /// `target` uses Accessibility coordinates, with the origin at the top left of the main screen.
    func show(_ caption: String, target: CGRect?) {
        hide()
        guard let main = NSScreen.screens.first else { return }
        var frame = CGRect(x: main.frame.midX - 210, y: main.frame.midY - 40, width: 420, height: 80)
        if let target, target.width > 1, target.height > 1 {
            frame = CGRect(x: target.minX - 8, y: main.frame.height - target.maxY - 8, width: max(target.width + 16, 60), height: target.height + 16)
            frame = frame.union(CGRect(x: frame.minX, y: frame.maxY, width: 320, height: 34))
        }
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = NSHostingView(rootView: GhostView(caption: caption, hasTarget: target != nil))
        panel.orderFrontRegardless()
        self.panel = panel
    }
    func hide() { panel?.orderOut(nil); panel = nil }
}

private struct GhostView: View {
    let caption: String
    let hasTarget: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(caption).font(.system(size: 13, weight: .medium)).lineLimit(hasTarget ? 1 : 3)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .foregroundStyle(.white)
                .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 8))
            if hasTarget {
                RoundedRectangle(cornerRadius: 8).fill(CommandPalette.gold.opacity(0.16))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(CommandPalette.gold, style: .init(lineWidth: 2, dash: [7, 4])))
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: hasTarget ? .topLeading : .center)
    }
}
