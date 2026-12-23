import Combine
import Foundation
import JARVISCore

/// Runs and stores missions. Every change is saved, so a restart continues where it stopped.
@MainActor
final class MissionCenter: ObservableObject {
    @Published private(set) var missions: [Mission] = []
    var makeEngine: ((Mission, @escaping @MainActor (AgentRunState) -> Void) -> AgentEngine)?
    var changed: ((Mission) -> Void)?
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private let url: URL

    init(directory: URL? = nil) {
        let root = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("JARVIS", isDirectory: true) ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        url = root.appendingPathComponent("missions.json")
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([Mission].self, from: data) { missions = saved }
    }

    func add(_ mission: Mission) {
        missions.insert(mission, at: 0)
        // Keep every open mission and the latest finished ones.
        var finished = 0
        missions.removeAll { item in
            guard item.isFinished else { return false }
            finished += 1
            return finished > 30
        }
        save()
        if mission.isActive { run(mission.id) }
    }
    func start(_ id: UUID) { set(id, .running); run(id) }
    func approve(_ id: UUID) {
        guard mission(id)?.status == .needsApproval else { return }
        set(id, .running); run(id, approved: true)
    }
    func answer(_ id: UUID, _ text: String) {
        guard let index = missions.firstIndex(where: { $0.id == id }), missions[index].status == .asking else { return }
        missions[index].state.messages.append(.init(fromUser: true, content: "The user answered: " + String(text.prefix(2000))))
        start(id)
    }
    func stop(_ id: UUID) {
        tasks.removeValue(forKey: id)?.cancel()
        guard mission(id)?.isFinished == false else { return }
        set(id, .stopped)
    }
    func remove(_ id: UUID) { tasks.removeValue(forKey: id)?.cancel(); missions.removeAll { $0.id == id }; save() }
    func stopAll() { for mission in missions where !mission.isFinished && mission.status != .proposed { stop(mission.id) } }

    /// Sleep or quit: work halts but the mission stays open.
    func suspendAll() { tasks.values.forEach { $0.cancel() }; tasks = [:]; save() }
    func resumeAll() { for mission in missions where mission.isActive { run(mission.id) } }

    func mission(_ id: UUID) -> Mission? { missions.first { $0.id == id } }

    private func set(_ id: UUID, _ status: Mission.Status) {
        guard let index = missions.firstIndex(where: { $0.id == id }) else { return }
        missions[index].status = status; missions[index].updatedAt = .now
        save()
    }

    private func run(_ id: UUID, approved: Bool = false) {
        guard tasks[id] == nil, let makeEngine, let mission = mission(id) else { return }
        let engine = makeEngine(mission) { [weak self] state in
            guard let self, self.tasks[id] != nil, state.status == .running else { return }
            self.apply(state, to: id)
        }
        tasks[id] = Task { [weak self] in
            var approval = approved
            while let current = self?.mission(id), !Task.isCancelled {
                if let wake = current.state.wakeAt, wake > Date() {
                    do { try await Task.sleep(for: .seconds(wake.timeIntervalSinceNow), tolerance: .seconds(5)) } catch { return }
                }
                let result = await engine.advance(current.state, approved: approval)
                approval = false
                guard let self, !Task.isCancelled else { return }
                self.apply(result, to: id)
                if result.status == .sleeping { continue }
                self.tasks[id] = nil
                if let finished = self.mission(id) { self.changed?(finished) }
                return
            }
        }
    }

    private func apply(_ state: AgentRunState, to id: UUID) {
        guard let index = missions.firstIndex(where: { $0.id == id }) else { return }
        missions[index].apply(state)
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(missions) else { return }
        try? data.write(to: url, options: .atomic)
        // Results can be personal, so only this user may read the file.
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
