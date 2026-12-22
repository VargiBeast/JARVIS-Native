import AppKit
import CryptoKit
import Charts
import SwiftUI
import JARVISCore

/// The exact same recursive native renderer is used in conversation and desktop
/// glass windows. No topic switch chooses a layout.
struct DynamicHUDCard: View {
    let document: DynamicHUDDocument
    var float: (() -> Void)?
    var refresh: (() -> Void)?
    var details: ((AmbientTopic) -> Void)?
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .center, spacing: 9) {
                Image(systemName: "sparkle").font(.system(size: 20, weight: .light)).foregroundStyle(.cyan)
                Text(document.design.title).font(.system(size: 19, weight: .semibold)).lineLimit(2)
                Spacer(minLength: 5)
                if let refresh {
                    Button(action: refresh) { Image(systemName: "arrow.clockwise").frame(width: 28, height: 27) }
                        .buttonStyle(.plain).help("Refresh and redesign")
                }
                if let float {
                    Button(action: float) { Image(systemName: "macwindow.on.rectangle").frame(width: 28, height: 27) }
                        .buttonStyle(.plain).help("Float on desktop")
                }
            }
            DynamicHUDNodeView(node: document.design.root, document: document)
            if let details {
                ForEach(document.sourceTopics.filter { $0 == .mail || $0 == .calendar }, id: \.self) { topic in
                    Button(topic == .mail ? "Open inbox" : "Open calendar", systemImage: topic.symbol) { details(topic) }
                        .buttonStyle(.plain).foregroundStyle(.cyan).font(.caption)
                }
            }
            HStack(alignment: .top) {
                Text(document.modelGenerated ? (document.sourceBound ? "AI-designed · connected data" : "AI-generated · not a live data source") : "Source-only fallback · AI designer unavailable")
                    .font(.caption2).foregroundStyle(.secondary)
                Spacer()
                if document.sourceBound {
                    Text(document.observedAt.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
        .jarvisGlass(cornerRadius: 24, tint: .cyan.opacity(0.22), glowIntensity: 0.72)
    }
}

struct DynamicHUDNodeView: View {
    let node: HUDNode
    let document: DynamicHUDDocument
    @State private var checked: Set<String> = []
    private var tint: Color {
        switch node.accent ?? .cyan {
        case .cyan: .cyan
        case .blue: .blue
        case .violet: .purple
        case .green: .green
        case .amber: .orange
        case .neutral: .gray
        }
    }
    private var fact: HUDSourceFact? { document.fact(node.ref) }
    private var facts: [HUDSourceFact] { (node.refs ?? []).compactMap { document.fact($0) } }
    private var children: [HUDNode] { node.children ?? [] }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            // Titles never replace the retrieved label/value.
            if let title = node.title, node.kind != .disclosure && node.kind != .metric && node.kind != .ring && node.kind != .gauge {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.94))
            }
            rendered
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func child(_ child: HUDNode) -> AnyView { AnyView(DynamicHUDNodeView(node: child, document: document)) }
    @ViewBuilder private var childViews: some View {
        ForEach(Array(children.enumerated()), id: \.offset) { _, value in child(value) }
    }

    @ViewBuilder private var rendered: some View {
        switch node.kind {
        case .stack:
            VStack(alignment: .leading, spacing: 12) { childViews }
        case .row:
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 10) { childViews }
                VStack(alignment: .leading, spacing: 10) { childViews }
            }
        case .grid:
            ViewThatFits(in: .horizontal) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 96), spacing: 9, alignment: .topLeading),
                                         count: min(4, max(1, node.columns ?? 2))), alignment: .leading, spacing: 10) { childViews }
                VStack(alignment: .leading, spacing: 10) { childViews }
            }
        case .section:
            VStack(alignment: .leading, spacing: 11) { childViews }
                .padding(12).background(.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
        case .text:
            if let fact { factText(fact) }
            else { Text(node.text ?? "").font(.callout).textSelection(.enabled) }
        case .metric:
            VStack(alignment: .leading, spacing: 6) {
                if let fact { Text(fact.label).font(.caption).foregroundStyle(.secondary) }
                else if let title = node.title { Text(title).font(.caption).foregroundStyle(.secondary) }
                Text(fact?.value ?? node.text ?? "").font(.system(size: 25, weight: .medium, design: .rounded))
                    .monospacedDigit().lineLimit(4).minimumScaleFactor(0.65).textSelection(.enabled)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(tile)
        case .gauge, .ring:
            if let fact, let fraction = fact.fraction { gauge(fact, fraction: fraction, ring: node.kind == .ring) }
        case .list, .timeline, .table:
            if !facts.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(facts) { item in
                        if node.kind == .table {
                            HStack(alignment: .top, spacing: 10) {
                                Text(item.label).font(.caption.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
                                Text(item.value).font(.callout).frame(maxWidth: .infinity, alignment: .trailing).textSelection(.enabled)
                            }.padding(10).background(tile)
                            if let detail = item.detail, !detail.isEmpty {
                                DisclosureGroup("Details") { Text(detail).font(.caption).textSelection(.enabled) }.font(.caption2)
                            }
                        } else {
                            HStack(alignment: .top, spacing: 9) {
                                if node.kind == .timeline {
                                    VStack(spacing: 2) {
                                        Circle().fill(tint).frame(width: 7, height: 7)
                                        Rectangle().fill(tint.opacity(0.35)).frame(width: 1, height: 32)
                                    }.padding(.top, 4)
                                }
                                expandable(item)
                            }
                        }
                    }
                }
            } else { VStack(alignment: .leading, spacing: 8) { childViews } }
        case .disclosure:
            DisclosureGroup(node.title ?? "Details") {
                VStack(alignment: .leading, spacing: 9) { childViews }.padding(.top, 7)
            }.padding(10).background(tile)
        case .bars, .line:
            plot
        case .checklist:
            VStack(alignment: .leading, spacing: 7) {
                if !facts.isEmpty {
                    ForEach(facts) { item in
                        Toggle(isOn: binding(item.id)) { VStack(alignment: .leading) { Text(item.label); Text(item.value).font(.caption).foregroundStyle(.secondary) } }
                            .toggleStyle(.checkbox)
                    }
                } else {
                    ForEach(Array(children.enumerated()), id: \.offset) { index, value in
                        Toggle(isOn: binding(String(index))) { child(value) }.toggleStyle(.checkbox)
                    }
                }
                Text("Checks are local to this view; no external tasks are changed.").font(.caption2).foregroundStyle(.secondary)
            }
        case .flow:
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(children.enumerated()), id: \.offset) { index, value in
                    if index > 0 { Image(systemName: "arrow.down").foregroundStyle(tint).frame(maxWidth: .infinity) }
                    child(value).padding(8).background(tile)
                }
            }
        case .divider:
            Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
        }
    }

    private var tile: some View {
        RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.045))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.08)))
    }
    private func binding(_ id: String) -> Binding<Bool> {
        Binding(get: { checked.contains(id) }, set: { if $0 { checked.insert(id) } else { checked.remove(id) } })
    }
    private func factText(_ item: HUDSourceFact) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(item.value).font(.callout).textSelection(.enabled)
        }
    }
    @ViewBuilder private func expandable(_ item: HUDSourceFact) -> some View {
        if let detail = item.detail, !detail.isEmpty {
            DisclosureGroup {
                Text(detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).padding(.top, 6)
            } label: { factText(item) }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(tile)
        } else {
            factText(item).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(tile)
        }
    }
    private func gauge(_ item: HUDSourceFact, fraction: Double, ring: Bool) -> some View {
        VStack(alignment: ring ? .center : .leading, spacing: 8) {
            if ring {
                ZStack {
                    Circle().stroke(.white.opacity(0.085), lineWidth: 8)
                    Circle().trim(from: 0, to: CGFloat(fraction)).stroke(tint.gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                        .rotationEffect(.degrees(-90)).shadow(color: tint.opacity(0.35), radius: 4)
                    Text(item.value).font(.system(size: 26, weight: .light, design: .rounded)).minimumScaleFactor(0.65).lineLimit(1)
                }.frame(width: 112, height: 112)
                Text(item.label).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            } else {
                HStack { Text(item.label).font(.caption).foregroundStyle(.secondary); Spacer(); Text(item.value).font(.title3.monospacedDigit()) }
                ProgressView(value: fraction).tint(tint)
            }
        }.padding(12).frame(maxWidth: .infinity).background(tile)
            .accessibilityElement(children: .combine)
    }
    private struct PlotItem: Identifiable {
        let id: Int
        let label: String
        let value: Double
    }
    private var plot: some View {
        let items: [PlotItem] = facts.isEmpty
            ? (node.points ?? []).enumerated().map { .init(id: $0.offset, label: $0.element.label, value: $0.element.value) }
            : facts.enumerated().compactMap { index, fact in
                fact.fraction.map { .init(id: index, label: fact.label, value: $0 * 100) }
            }
        return VStack(alignment: .leading, spacing: 7) {
            Chart(items) { point in
                if node.kind == .line {
                    LineMark(x: .value("Label", point.label), y: .value("Value", point.value)).foregroundStyle(tint)
                    PointMark(x: .value("Label", point.label), y: .value("Value", point.value)).foregroundStyle(tint)
                } else {
                    BarMark(x: .value("Label", point.label), y: .value(facts.isEmpty ? "Value" : "Percent", point.value))
                        .foregroundStyle(tint.gradient).cornerRadius(4)
                }
            }.frame(height: 170)
            // Exact numbers remain readable and accessible, not just chart geometry.
            ForEach(items) { point in
                HStack { Text(point.label); Spacer(); Text(point.value.formatted(.number.precision(.fractionLength(0...2))) + (facts.isEmpty ? "" : "%")) }
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(10).background(tile)
    }
}

@MainActor
private final class GeneratedWindowModel: ObservableObject {
    @Published var document: DynamicHUDDocument
    @Published var pinned = false
    @Published var expanded = false
    init(_ document: DynamicHUDDocument) { self.document = document }
}

/// Multiple independently generated panels, identified by document rather than
/// a fixed domain. Pinning, refresh, resizing and dismissal are native controls.
@MainActor
final class DynamicHUDWindows: NSObject, NSWindowDelegate {
    private struct Item {
        let panel: NSPanel
        let model: GeneratedWindowModel
        var expiry: Task<Void, Never>?
    }
    private var windows: [UUID: Item] = [:]
    var refresh: ((DynamicHUDDocument) -> Void)?
    var details: ((AmbientTopic) -> Void)?

    func contains(_ id: UUID) -> Bool { windows.values.contains { $0.model.document.id == id } }
    func present(_ document: DynamicHUDDocument, replacing: UUID? = nil) {
        guard document.valid else { return }
        if let old = windows.first(where: { $0.value.model.document.id == (replacing ?? document.id) }) {
            old.value.model.document = document
            old.value.panel.orderFrontRegardless()
            expire(old.key)
            return
        }
        if windows.count >= 8 {
            guard let old = windows.first(where: { !$0.value.model.pinned }) else { return }
            close(old.key)
        }
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main else { return }
        let safe = screen.visibleFrame
        let width = min(CGFloat(440), safe.width - 28), height = min(CGFloat(410), safe.height - 28)
        let offset = CGFloat(windows.count % 4) * 24
        let panel = NSPanel(contentRect: NSRect(x: safe.maxX - width - 14 - offset, y: safe.maxY - height - 14 - offset,
                                                width: width, height: height),
                            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = document.design.title; panel.titleVisibility = .visible; panel.titlebarAppearsTransparent = true
        panel.standardWindowButton(.closeButton)?.isHidden = false
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false; panel.level = .floating; panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false; panel.minSize = NSSize(width: min(320, width), height: min(230, height))
        panel.delegate = self
        let id = document.id, model = GeneratedWindowModel(document)
        panel.contentView = NSHostingView(rootView: GeneratedWindowView(model: model, close: { [weak self] in self?.close(id) },
            pin: { [weak self] in self?.togglePin(id) }, expand: { [weak self] in self?.toggleExpand(id) },
            refresh: { [weak self] in if let doc = self?.windows[id]?.model.document { self?.refresh?(doc) } },
            details: { [weak self] topic in self?.details?(topic) }))
        let key = SHA256.hash(data: Data(document.request.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        panel.setFrameAutosaveName("jarvis.visual." + key)
        windows[id] = Item(panel: panel, model: model, expiry: nil)
        panel.orderFrontRegardless(); expire(id)
    }
    func dismiss(_ document: DynamicHUDDocument) {
        if let key = windows.first(where: { $0.value.model.document.id == document.id })?.key { close(key) }
    }
    func pin(_ document: DynamicHUDDocument) {
        present(document)
        if let key = windows.first(where: { $0.value.model.document.id == document.id })?.key, windows[key]?.model.pinned == false { togglePin(key) }
    }
    func expand(_ document: DynamicHUDDocument) {
        present(document)
        if let key = windows.first(where: { $0.value.model.document.id == document.id })?.key, windows[key]?.model.expanded == false { toggleExpand(key) }
    }
    func dismissAll() { for key in Array(windows.keys) { close(key) } }
    private func close(_ id: UUID) { guard let item = windows.removeValue(forKey: id) else { return }; item.expiry?.cancel(); item.panel.close() }
    func windowWillClose(_ notification: Notification) {
        if let panel = notification.object as? NSPanel, let item = windows.first(where: { $0.value.panel === panel }) {
            windows.removeValue(forKey: item.key)?.expiry?.cancel()
        }
    }
    private func togglePin(_ id: UUID) { windows[id]?.model.pinned.toggle(); expire(id) }
    private func expire(_ id: UUID) {
        windows[id]?.expiry?.cancel()
        guard windows[id]?.model.pinned == false else { return }
        windows[id]?.expiry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
            self?.close(id)
        }
    }
    private func toggleExpand(_ id: UUID) {
        guard let item = windows[id], let safe = item.panel.screen?.visibleFrame else { return }
        item.model.expanded.toggle()
        let width = min(item.model.expanded ? 690 : 440, safe.width - 28)
        let height = min(item.model.expanded ? 660 : 410, safe.height - 28)
        let old = item.panel.frame
        item.panel.setFrame(NSRect(x: max(safe.minX + 10, min(old.maxX - width, safe.maxX - width - 10)),
                                    y: max(safe.minY + 10, min(old.maxY - height, safe.maxY - height - 10)),
                                    width: width, height: height), display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        expire(id)
    }
}

private struct GeneratedWindowView: View {
    @ObservedObject var model: GeneratedWindowModel
    let close: () -> Void
    let pin: () -> Void
    let expand: () -> Void
    let refresh: () -> Void
    let details: (AmbientTopic) -> Void
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "waveform").foregroundStyle(.cyan)
                Spacer()
                Button(action: refresh) { Image(systemName: "arrow.clockwise") }.help("Refresh")
                Button(action: pin) { Image(systemName: model.pinned ? "pin.fill" : "pin") }.help(model.pinned ? "Unpin" : "Pin")
                Button(action: expand) { Image(systemName: "arrow.up.left.and.arrow.down.right") }.help("Resize")
                Button(action: close) { Image(systemName: "xmark") }.help("Dismiss")
            }.buttonStyle(.plain).padding(.horizontal, 18).padding(.vertical, 13)
            ScrollView {
                DynamicHUDCard(document: model.document, details: details).id(model.document.id).padding(10)
            }
        }.background(DesktopGlass().clipShape(RoundedRectangle(cornerRadius: 24)))
            .jarvisGlass(cornerRadius: 24, tint: .cyan.opacity(0.22), glowIntensity: 0.65).padding(1).preferredColorScheme(.dark)
    }
}
