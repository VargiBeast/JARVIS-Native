import AppKit
import SwiftUI
import JARVISCore
import JARVISServices

struct DiagnosticLogView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var events: [DiagnosticEvent] = []
    @State private var storageError = false
    @State private var failure: String?
    @State private var severity: DiagnosticSeverity?
    private var visible: [DiagnosticEvent] {
        Array(events.reversed().filter { severity == nil || $0.severity == severity }.prefix(1000))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading) {
                    Text("Diagnostics").font(.title2.weight(.semibold))
                    Text("Local events · 7-day retention · no private content").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await reload() } }
                Button("Export JSON", systemImage: "square.and.arrow.up") { Task { await export() } }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Picker("Severity", selection: $severity) {
                Text("All").tag(nil as DiagnosticSeverity?)
                ForEach([DiagnosticSeverity.debug, .info, .warning, .error], id: \.self) { level in
                    Text(level.rawValue.capitalized).tag(Optional(level))
                }
            }.pickerStyle(.segmented)
            if storageError { Label("Unable to write persistent logs; showing recent in-memory events.", systemImage: "exclamationmark.triangle").foregroundStyle(.orange).font(.caption) }
            if let failure { Text(failure).font(.caption).foregroundStyle(.orange) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(visible) { event in
                        HStack(alignment: .top, spacing: 10) {
                            Text(event.timestamp.formatted(date: .abbreviated, time: .standard)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).frame(width: 145, alignment: .leading)
                            Text(event.severity.rawValue.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(event.severity == .error ? .red : event.severity == .warning ? .orange : CommandPalette.gold).frame(width: 63, alignment: .leading)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(event.kind.rawValue).font(.callout.monospaced())
                                if let value = event.value { Text("Value: \(value)" + (event.secondary.map { " · \($0)" } ?? "")).font(.caption2).foregroundStyle(.secondary) }
                                if let session = event.session { Text("Session " + String(session.uuidString.prefix(8))).font(.caption2.monospaced()).foregroundStyle(.secondary) }
                            }
                            Spacer()
                        }.padding(.vertical, 7)
                        Divider().opacity(0.45)
                    }
                }.textSelection(.enabled)
            }.padding(11).jarvisGlass(cornerRadius: 16, glowIntensity: 0.35)
            Text("\(events.count) retained events").font(.caption).foregroundStyle(.secondary)
        }.padding(22).frame(minWidth: 740, minHeight: 480)
            .task { await reload() }
    }
    private func reload() async {
        let snapshot = await DiagnosticLog.shared.snapshot()
        events = snapshot.events; storageError = snapshot.storageError
    }
    private func export() async {
        do {
            let data = try await DiagnosticLog.shared.export()
            let panel = NSSavePanel(); panel.nameFieldStringValue = "JARVIS-diagnostics.json"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            try data.write(to: url, options: .atomic)
            failure = nil
        } catch { failure = "Diagnostic export failed." }
    }
}
