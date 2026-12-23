import SwiftUI
import JARVISCore

struct AwarenessView: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Recent observations").font(.headline)
                Text("Each row says what JARVIS noticed and why it spoke or stayed quiet.").font(.caption).foregroundStyle(.secondary)
                if runtime.awarenessObservations.isEmpty {
                    Text("No observations yet.").foregroundStyle(.secondary)
                }
                ForEach(runtime.awarenessObservations) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.summary).font(.body)
                        Text((item.spoke ? "Spoke · " : "Quiet · ") + item.reason).font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }.padding(20)
        }
    }
}
