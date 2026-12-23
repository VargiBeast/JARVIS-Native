import Foundation
import JARVISCore

/// Asks the selected model to interpret free speech as tool steps.
/// SemanticInterpreter remains the offline/CI fallback when the model is unavailable
/// or returns unusable JSON.
enum NaturalTurnPlanner {
    static func plan(
        _ raw: String,
        focus: ConversationFocus,
        configuration: ModelConfiguration,
        provider: any ModelProvider
    ) async -> NaturalTurn {
        let local = SemanticInterpreter.interpret(raw, focus: focus)
        // Simple requests start at once instead of waiting for a model.
        if local.isConfident { return local }
        guard configuration.isLocalEndpoint || configuration.usesGemini else { return local }
        let prompt = """
        You are JARVIS, a Mac assistant. Understand free speech in Norwegian, English or mixed language. Do not require command phrases.
        Resolve references from CONTEXT. Repair self-corrections. If genuinely ambiguous, ask one short question.
        Return JSON only:
        {"steps":[{"tool":"calendar|mail|weather|music|phoneBattery|system|openApp|files|shell|appleScript|shortcut|axClick|axType|browser|observe|skillReplay|teachStart|teachStop|skillList|skillRename|skillDelete|skillReteach|undo|catchUp|clipboard|chat","arguments":{},"irreversible":false}],"clarification":null}
        files arguments: query (exact file name or path), action (find|rename|delete), name (new name). shell: command. openApp: app. browser: target.
        Use irreversible true only for delete/overwrite, sending messages or email, payments, or similar.
        CONTEXT: lastApp=\(focus.lastApp ?? "") lastFile=\(focus.lastFile ?? "") lastSkill=\(focus.lastSkill ?? "") lastDate=\(focus.lastDatePhrase ?? "") lastTopic=\(focus.lastTopic ?? "") candidates=\(focus.candidates.joined(separator: ","))
        USER: \(String(SpeechNormalizer.normalize(raw).prefix(2000)))
        """
        let request = ModelRequest(
            configuration: configuration,
            messages: [.init(role: .user, content: prompt)],
            options: .init(temperature: 0.1, numPredict: 800, numContext: 4096),
            keepAlive: "5m",
            think: false,
            outputFormat: .json
        )
        do {
            var text = ""
            for try await chunk in await provider.streamChat(request) {
                text += chunk.content
                if chunk.isFinal { break }
                if text.utf8.count > 32_000 { break }
            }
            if let decoded = decode(text, original: raw) { return decoded }
        } catch {
            return local
        }
        return local
    }

    static func decode(_ raw: String, original: String) -> NaturalTurn? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```json") { text = String(text.dropFirst(7)) }
        if text.hasPrefix("```") { text = String(text.dropFirst(3)) }
        if text.hasSuffix("```") { text = String(text.dropLast(3)) }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let clarification = (object["clarification"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawSteps = object["steps"] as? [[String: Any]] ?? []
        let steps: [AgentStep] = rawSteps.compactMap { item in
            guard let name = item["tool"] as? String, let tool = AgentTool(rawValue: name) else { return nil }
            // Numbers and booleans are common in model JSON; keep them as text.
            let arguments = ((item["arguments"] as? [String: Any]) ?? [:]).compactMapValues { value -> String? in
                if let text = value as? String { return text }
                return (value as? NSNumber)?.stringValue
            }
            // The model may add a confirmation but can never remove one.
            let irreversible = (item["irreversible"] as? Bool ?? false)
                || IrreversibleAction.matches(original)
                || arguments.values.contains { IrreversibleAction.matches($0) }
                || tool == .appleScript
                || tool == .shell && !ShellPolicy.isReadOnly(arguments["command"] ?? "")
                || tool == .files && ["delete", "trash", "remove"].contains(arguments["action"] ?? "")
            return AgentStep(tool: tool, arguments: arguments, irreversible: irreversible && tool != .chat)
        }
        if let clarification, !clarification.isEmpty, steps.isEmpty {
            return NaturalTurn(original: original, normalized: SpeechNormalizer.normalize(original), clarification: clarification)
        }
        if steps.isEmpty { return nil }
        let chatOnly = steps.allSatisfy { $0.tool == .chat }
        return NaturalTurn(original: original, normalized: SpeechNormalizer.normalize(original), steps: chatOnly ? [] : steps, clarification: clarification, isChat: chatOnly)
    }
}
