import SwiftUI
import JARVISServices

struct ActivityView: View {
    @EnvironmentObject private var core: ApplicationCore

    var body: some View {
        GlassPanel {
            VStack(alignment: .leading, spacing: 12) {
                Label("Session activity", systemImage: "waveform.path.ecg").font(.title2.bold())
                Text("Latest 100 events · Cleared on quit").font(.caption).foregroundStyle(.secondary)
                if core.activity.isEmpty {
                    ContentUnavailableView("No activity yet", systemImage: "clock")
                }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(core.activity) { item in
                            HStack {
                                Circle().fill(JARVISTheme.Colors.cyanBright).frame(width: 6, height: 6)
                                Text(item.title).font(.headline)
                                if let detail = item.detail { Text(detail).foregroundStyle(.secondary) }
                                Spacer()
                                Text(item.occurredAt, style: .time).monospacedDigit()
                            }
                            Divider()
                        }
                    }
                }
            }
            .padding()
        }
        .padding()
    }
}
