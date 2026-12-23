import Combine
import Foundation
import JARVISCore
import JARVISServices

/// Tests new tools and keeps the ones the user said yes to.
@MainActor
final class ToolForge: ObservableObject {
    @Published private(set) var tools: [ForgedTool] = []
    /// Written and tested, waiting for the user.
    @Published private(set) var proposal: ForgedTool?
    private let url: URL

    init(directory: URL? = nil) {
        let root = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("JARVIS", isDirectory: true) ?? FileManager.default.temporaryDirectory
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        url = root.appendingPathComponent("tools.json")
        if let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode([ForgedTool].self, from: data) { tools = saved }
    }

    var lines: [String] { tools.filter(\.enabled).suffix(20).map(\.line) }

    func forge(_ arguments: [String: String]) async -> AgentOutcome {
        let tool: ForgedTool
        switch ForgePolicy.parse(arguments) {
        case .failure(let problem): return .init(problem.message, succeeded: false)
        case .success(let parsed): tool = parsed
        }
        guard !tools.contains(where: { $0.name == tool.name }) else { return .init("A tool named \(tool.name) already exists. Use it, or pick another name.", succeeded: false) }
        for check in tool.checks {
            let answer = await ForgeRunner.run(tool.code, input: check.input)
            guard !answer.failed, ForgePolicy.matches(answer.output, check.expect) else {
                return .init("Test failed for input “\(check.input.prefix(200))”. Expected “\(check.expect.prefix(300))” but got “\(answer.output.prefix(300))”.", succeeded: false)
            }
        }
        proposal = tool
        guard let input = arguments["use"], !input.isEmpty else { return .init("All \(tool.checks.count) tests passed. The user will be asked whether to keep \(tool.name).") }
        let answer = await ForgeRunner.run(tool.code, input: input)
        return .init(answer.failed ? answer.output : "All tests passed. Result: \(answer.output)", succeeded: !answer.failed)
    }

    func use(_ name: String, input: String) async -> AgentOutcome {
        guard let tool = tools.first(where: { $0.name == name && $0.enabled }) else { return .init("There is no tool named \(name).", succeeded: false) }
        let answer = await ForgeRunner.run(tool.code, input: input)
        return .init(answer.output, succeeded: !answer.failed)
    }

    func keep() {
        guard let proposal else { return }
        tools.append(proposal); self.proposal = nil; save()
    }
    func discard() { proposal = nil }
    func remove(_ name: String) { tools.removeAll { $0.name == name }; save() }
    func setEnabled(_ name: String, _ enabled: Bool) {
        guard let index = tools.firstIndex(where: { $0.name == name }) else { return }
        tools[index].enabled = enabled; save()
    }
    private func save() {
        guard let data = try? JSONEncoder().encode(tools) else { return }
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
