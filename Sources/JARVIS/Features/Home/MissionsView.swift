import SwiftUI
import JARVISCore

struct MissionsView: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    var body: some View { MissionList(center: runtime.missions) }
}

private struct MissionList: View {
    @ObservedObject var center: MissionCenter
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if center.missions.isEmpty {
                    Text("No missions yet").font(.headline)
                    Text("Give JARVIS a goal that takes a while, such as “keep an eye on the weather and tell me if it will rain before six”.").foregroundStyle(.secondary)
                }
                ForEach(center.missions) { MissionRow(mission: $0, center: center) }
            }.padding(20)
        }
    }
}

private struct MissionRow: View {
    let mission: Mission
    let center: MissionCenter
    @State private var answer = ""
    @State private var showSteps = false

    private var status: String {
        switch mission.status {
        case .proposed: "Ready to start"
        case .running: "Working"
        case .waiting: "Waiting" + (mission.state.wakeAt.map { " until " + $0.formatted(date: .omitted, time: .shortened) } ?? "")
        case .needsApproval: "Needs your yes"
        case .asking: "Has a question"
        case .done: "Done"
        case .failed: "Stuck"
        case .stopped: "Stopped"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(mission.goal).font(.headline)
                Spacer()
                Text(status).font(.caption).foregroundStyle(mission.status == .needsApproval || mission.status == .asking ? .orange : .secondary)
            }
            if mission.status == .proposed { Text(mission.plan) }
            if mission.status == .needsApproval, let step = mission.state.queue.first { Text(AgentStepText.describe(step)) }
            if !mission.state.reply.isEmpty { Text(mission.state.reply).textSelection(.enabled) }
            if !mission.state.log.isEmpty {
                DisclosureGroup("\(mission.state.log.count) steps", isExpanded: $showSteps) {
                    ForEach(Array(mission.state.log.enumerated()), id: \.offset) { Text($0.element).font(.caption).frame(maxWidth: .infinity, alignment: .leading) }
                }.font(.caption)
            }
            if mission.status == .asking {
                HStack {
                    TextField("Your answer", text: $answer).onSubmit(send)
                    Button("Send", action: send).disabled(answer.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            HStack {
                if mission.status == .proposed { Button("Start") { center.start(mission.id) }.buttonStyle(.borderedProminent) }
                if mission.status == .needsApproval { Button("Allow this step") { center.approve(mission.id) }.buttonStyle(.borderedProminent) }
                if mission.isFinished { Button("Remove") { center.remove(mission.id) } }
                else { Button("Stop", role: .destructive) { center.stop(mission.id) } }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
    private func send() {
        let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        center.answer(mission.id, text); answer = ""
    }
}
