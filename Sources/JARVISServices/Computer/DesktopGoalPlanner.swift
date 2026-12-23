import Foundation
import AppKit
import JARVISCore

/// The model understands the desired outcome, then selects composable, validated tools.
enum DesktopGoalPlanner {
    static func plan(_ goal: String, configuration: ModelConfiguration, provider: any ModelProvider) async throws -> DesktopGoalPlan {
        if let direct = DesktopGoalPlan.directSequence(goal) ?? DesktopGoalPlan.direct(goal) { return direct }
        guard DesktopGoalPlan.permitsPlanning(goal), configuration.isLocalEndpoint || configuration.usesGemini else {
            throw ComputerControlError.unsupported("This goal needs a supported provider and a non-consequential action.")
        }
        let prompt = """
        You are JARVIS, an intelligent Mac assistant. Understand the outcome rather than matching commands. Correct obvious typos and infer intermediate steps. Choose only the tools needed to accomplish the user's current goal.
        Return JSON {"steps":[{"kind":"openApp|openSite|searchWeb|searchVideo|draw","target":"..."}]} or {"steps":[],"clarification":"A helpful specific question or limitation"}.
        Up to 5 steps. openApp: exact macOS application name. openSite: google, youtube, wikipedia, github, gmail, canvas, google maps, or a domain explicitly supplied by the user. searchWeb: Google query. searchVideo: YouTube query. Search opens the matching results page, so do not open a home page unnecessarily.
        draw: create ORIGINAL vector art in JARVIS's local browser drawing canvas. Include paths: [{"d":"M 10 10 L 50 50 Z","fill":"#00aaff","stroke":"#223344","width":3}]. Use an imaginary 600x600 canvas, 1–55 SVG paths, only SVG path geometry, six-digit hex colors or none. Use curves, filled shapes and layered details to make a recognizable illustration of the requested subject. No HTML, scripts or external assets. A draw step automatically opens the canvas in the browser. If asked to open Google and draw something, draw it in our browser canvas; do not merely search for an image. If the user explicitly requires a third-party site's editing tools, report that those aren't available and offer the local canvas.
        No tools for arbitrary UI clicks, typing, uploads, purchases, shell commands, forms, calls, messages or other consequential actions. Do not claim to complete unavailable steps, or plan unrelated actions. Do not fabricate credentials or access private data.
        USER GOAL: \(String(goal.prefix(2500)))
        """
        let req = ModelRequest(configuration: configuration, messages: [.init(role: .user, content: prompt)],
                               options: .init(temperature: 0.15, numPredict: 5000, numContext: 8192), keepAlive: "5m", think: nil, outputFormat: .json)
        let data = try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask {
                var result = ""
                for try await chunk in await provider.streamChat(req) {
                    try Task.checkCancellation()
                    result += chunk.content
                    guard result.utf8.count <= 64_000 else { throw ComputerControlError.unsupported("Plan is too large.") }
                    if chunk.isFinal { break }
                }
                var text = result.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.hasPrefix("```json"), text.hasSuffix("```") { text = String(text.dropFirst(7).dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines) }
                return Data(text.utf8)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(70))
                throw ComputerControlError.unsupported("AI planning timed out. Check your model connection.")
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else { throw ComputerControlError.unsupported("No plan returned.") }
            return result
        }
        guard let plan = DesktopGoalPlan.decode(data, goal: goal) else {
            throw ComputerControlError.unsupported("I couldn't turn that into a safe browser or app plan. No actions were sent.")
        }
        return plan
    }

    @MainActor static func open(_ step: DesktopGoalPlan.Step, goal: String) async throws {
        let url: URL
        switch step.kind {
        case .openSite:
            guard let site = DesktopGoalPlan.siteURL(step.target, goal: goal) else { throw ComputerControlError.unsupported("Unverified website.") }
            url = site
        case .searchWeb, .searchVideo:
            guard let search = DesktopGoalPlan.searchURL(step.target, video: step.kind == .searchVideo) else { throw ComputerControlError.unsupported("Invalid search.") }
            url = search
        case .draw:
            guard let paths = step.paths, let html = DesktopGoalPlan.drawingHTML(paths) else { throw ComputerControlError.unsupported("Invalid drawing.") }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("JARVIS-Drawings", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            url = folder.appendingPathComponent(UUID().uuidString + ".html")
            try Data(html.utf8).write(to: url, options: .atomic)
        case .openApp: throw ComputerControlError.unsupported("Use verified app activation.")
        }
        try Task.checkCancellation()
        guard let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://www.google.com")!) else {
            throw ComputerControlError.unsupported("No default browser is installed.")
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            NSWorkspace.shared.open([url], withApplicationAt: browser, configuration: config) { application, error in
                if let error { continuation.resume(throwing: error) }
                else if application != nil { continuation.resume() }
                else { continuation.resume(throwing: ComputerControlError.executionFailed("Browser did not accept the request.")) }
            }
        }
    }
}
