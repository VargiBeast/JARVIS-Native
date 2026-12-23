import AppKit
import SwiftUI
import JARVISCore

/// The native behind-window effect is important: the desktop and other apps
/// actually remain visible through the HUD, rather than a simulated wallpaper.
struct DesktopGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

@MainActor
private final class HUDModel: ObservableObject {
    @Published var presentation: HUDPresentation
    @Published var pinned = false
    @Published var expanded = false
    init(_ presentation: HUDPresentation) { self.presentation = presentation }
}

@MainActor
final class BriefHUD: NSObject, NSWindowDelegate {
    private struct Item {
        let panel: NSPanel
        let model: HUDModel
        var expiry: Task<Void, Never>?
    }
    private var items: [AmbientTopic: Item] = [:]
    var refresh: ((AmbientTopic) -> Void)?
    var openDetails: ((AmbientTopic) -> Void)?

    func present(_ presentation: HUDPresentation) {
        guard presentation.valid else { return }
        let topic = presentation.topic
        if let item = items[topic] {
            item.model.presentation = presentation
            item.panel.orderFrontRegardless()
            scheduleExpiry(topic)
            return
        }
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main else { return }
        let safe = screen.visibleFrame
        let width = min(380, safe.width - 32)
        let height = min(CGFloat(presentation.entries.isEmpty ? 248 : 335), safe.height - 32)
        let occupied = items.values.filter { $0.panel.isVisible }.map { $0.panel.frame }
        let offset = CGFloat(items.count % 3) * 28
        var frame = NSRect(x: safe.maxX - width - 20 - offset, y: safe.maxY - height - 20 - offset, width: width, height: height)
        placement: for column in 0..<5 {
            for row in 0..<5 {
                let candidate = NSRect(x: safe.maxX - width - 20 - CGFloat(column) * (width + 14),
                                       y: safe.maxY - height - 20 - CGFloat(row) * (height + 14), width: width, height: height)
                if safe.contains(candidate), !occupied.contains(where: { $0.intersects(candidate) }) { frame = candidate; break placement }
            }
        }
        let panel = NSPanel(contentRect: frame,
                            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = topic.title
        panel.titleVisibility = .visible
        panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.closeButton)?.isHidden = false
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.isOpaque = false; panel.backgroundColor = .clear
        panel.isMovableByWindowBackground = true; panel.hidesOnDeactivate = false
        panel.level = .floating; panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false; panel.delegate = self
        panel.minSize = NSSize(width: min(310, width), height: 210)
        let model = HUDModel(presentation)
        panel.contentView = NSHostingView(rootView: HUDCard(model: model, close: { [weak self] in self?.dismiss(topic) },
            pin: { [weak self] in self?.togglePin(topic) },
            expand: { [weak self] in self?.toggleExpand(topic) },
            refresh: { [weak self] in self?.refresh?(topic) },
            openDetails: [.mail, .calendar, .task].contains(topic) ? { [weak self] in self?.openDetails?(topic) } : nil))
        panel.setFrameAutosaveName("jarvis.brief." + topic.rawValue)
        items[topic] = Item(panel: panel, model: model, expiry: nil)
        panel.orderFrontRegardless()
        scheduleExpiry(topic)
    }
    func dismissAll() { for topic in Array(items.keys) { dismiss(topic) } }
    func dismiss(_ topic: AmbientTopic) {
        guard let item = items.removeValue(forKey: topic) else { return }
        item.expiry?.cancel(); item.panel.close()
    }
    func windowWillClose(_ notification: Notification) {
        if let panel = notification.object as? NSPanel, let match = items.first(where: { $0.value.panel === panel }) {
            match.value.expiry?.cancel(); items.removeValue(forKey: match.key)
        }
    }
    func togglePin(_ topic: AmbientTopic) {
        guard let model = items[topic]?.model else { return }; model.pinned.toggle(); scheduleExpiry(topic)
    }
    func toggleExpand(_ topic: AmbientTopic) {
        guard let item = items[topic], let safe = item.panel.screen?.visibleFrame else { return }
        item.model.expanded.toggle()
        let width = min(item.model.expanded ? 600 : 380, safe.width - 32)
        let height = min(item.model.expanded ? 560 : 310, safe.height - 32)
        let old = item.panel.frame
        let x = min(max(safe.minX + 10, old.maxX - width), safe.maxX - width - 10)
        let y = min(max(safe.minY + 10, old.maxY - height), safe.maxY - height - 10)
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        item.panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true, animate: animate)
        scheduleExpiry(topic)
    }
    private func scheduleExpiry(_ topic: AmbientTopic) {
        items[topic]?.expiry?.cancel()
        guard items[topic]?.model.pinned == false else { return }
        items[topic]?.expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            self?.dismiss(topic)
        }
    }
}

private struct HUDCard: View {
    @ObservedObject var model: HUDModel
    let close: () -> Void
    let pin: () -> Void
    let expand: () -> Void
    let refresh: () -> Void
    let openDetails: (() -> Void)?
    @State private var selectedID: String?
    var p: HUDPresentation { model.presentation }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                Image(systemName: p.topic.symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(CommandPalette.gold)
                    .frame(width: 36, height: 36)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.topic.title).font(.system(size: 16, weight: .semibold))
                    Text(p.subtitle.isEmpty ? p.observedAt.formatted(date: .omitted, time: .shortened) : p.subtitle)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                control("arrow.clockwise", "Refresh", refresh)
                control(model.pinned ? "pin.fill" : "pin", model.pinned ? "Unpin" : "Pin", pin)
                control(model.expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", "Resize", expand)
                control("xmark", "Dismiss", close)
            }
            ScrollView {
                ContextCardBody(presentation: p)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.scrollIndicators(.visible)
            HStack {
                Text("Snapshot · \(p.observedAt.formatted(date: .omitted, time: .shortened))").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                if let openDetails { Button("Open details", action: openDetails).buttonStyle(.plain).font(.caption).foregroundStyle(CommandPalette.gold) }
            }
        }
        .padding(17)
        .background(DesktopGlass().clipShape(RoundedRectangle(cornerRadius: 24)))
        .jarvisGlass(cornerRadius: 24, tint: CommandPalette.gold.opacity(0.22), glowIntensity: 0.6)
        .padding(1)
        .preferredColorScheme(.dark)
        .onChange(of: p.id) { _, _ in selectedID = nil }
    }
    private func control(_ icon: String, _ name: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 11, weight: .medium)).frame(width: 23, height: 26) }
            .buttonStyle(.plain).foregroundStyle(.secondary).help(name).accessibilityLabel(name)
    }
}
