import SwiftUI
import WatchConnectivity

@main
struct JARVISWatchApp: App {
    @StateObject private var model = WatchModel()
    @Environment(\.scenePhase) private var scene
    var body: some Scene {
        WindowGroup { WatchHome(model: model) }
            .onChange(of: scene, initial: true) { _, phase in if phase == .active { model.start() } else { model.pause() } }
    }
}

/// The Watch has no key of its own. The paired iPhone passes on what the user pressed.
@MainActor
final class WatchModel: NSObject, ObservableObject {
    @Published private(set) var state = RemoteState()
    @Published private(set) var status = "Looking for your iPhone…"
    @Published private(set) var busy = false
    private var loop: Task<Void, Never>?

    override init() {
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.busy { await self.send(.status) }
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
            }
        }
    }
    func pause() { loop?.cancel(); loop = nil }

    func perform(_ action: RemoteRequest.Action, _ item: RemoteItem? = nil, text: String = "") {
        guard !busy else { return }
        Task { busy = true; await send(action, item, text: text); busy = false }
    }

    private func send(_ action: RemoteRequest.Action, _ item: RemoteItem? = nil, text: String = "") async {
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else { status = "Your iPhone is not reachable."; return }
        guard let data = try? JSONEncoder().encode(RemoteRequest(deviceID: UUID(), action: action, text: text, target: item?.id, token: item?.token)) else { return }
        let reply: Data? = await withCheckedContinuation { continuation in
            WCSession.default.sendMessageData(data, replyHandler: { continuation.resume(returning: $0) }, errorHandler: { _ in continuation.resume(returning: nil) })
        }
        guard let reply, let next = try? JSONDecoder().decode(RemoteState.self, from: reply) else { status = "The iPhone could not reach your Mac."; return }
        state = next
        if action != .status || next.stopped || !status.isEmpty { status = next.stopped ? "Emergency stop is on." : next.text }
    }
}

extension WatchModel: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
}

private struct WatchHome: View {
    @ObservedObject var model: WatchModel
    var body: some View {
        NavigationStack {
            List {
                TextFieldLink("Ask JARVIS") { model.perform(.ask, text: $0) }
                if model.busy { ProgressView() }
                if !model.status.isEmpty { Text(model.status).font(.footnote) }
                ForEach(model.state.items) { item in
                    NavigationLink { WatchItem(id: item.id, model: model) } label: {
                        VStack(alignment: .leading) {
                            Text(item.title).lineLimit(2)
                            Text(item.label).font(.footnote).foregroundStyle(item.needsUser ? Color.orange : .secondary)
                        }
                    }
                }
                Button("Stop everything", role: .destructive) { model.perform(.stopAll) }
            }
            .navigationTitle("JARVIS")
        }
    }
}

private struct WatchItem: View {
    let id: UUID
    @ObservedObject var model: WatchModel
    @State private var asking: RemoteItem?
    var body: some View {
        ScrollView {
            if let item = model.state.items.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(item.title).font(.headline)
                    Text(item.label).font(.footnote).foregroundStyle(item.needsUser ? Color.orange : .secondary)
                    if let step = item.step { Text(step) }
                    if !item.detail.isEmpty { Text(item.detail).font(.footnote) }
                    if item.status == "proposed" { Button("Start") { model.perform(.start, item) } }
                    if item.status == "asking" { TextFieldLink("Answer") { model.perform(.answer, item, text: $0) } }
                    if item.token != nil {
                        if model.state.canApprove { Button("Allow") { asking = item }.tint(.orange) }
                        Button("Don't allow") { model.perform(.deny, item) }
                    } else if item.isOpen { Button("Stop", role: .destructive) { model.perform(.stop, item) } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .disabled(model.busy)
            } else { Text("This is no longer waiting.") }
        }
        // The exact step shown here is the one that gets approved, even if the list changes meanwhile.
        .confirmationDialog(asking?.step ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible) {
            Button("Allow this step") { if let asking { model.perform(.approve, asking) } }
            Button("Cancel", role: .cancel) {}
        }
    }
}
