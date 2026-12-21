import Foundation
import JARVISCore

/// Model suggestions are editable drafts only. They have no execution authority.
public struct ToolProposal: Decodable, Sendable {
    public enum Tool: String, Decodable, Sendable { case open, observe, unsupported }
    public let tool: Tool
    public let target: String

    public var command: String? {
        switch tool {
        case .observe: return target.isEmpty ? "Describe my screen" : nil
        case .unsupported: return nil
        case .open:
            guard target.count <= 50, !target.contains("\n") else { return nil }
            let intent = IntentClassifier.classify("Open " + target)
            guard intent.isLowRisk, let app = intent.suggestedAppName else { return nil }
            return "Open " + app
        }
    }
}

extension OllamaProvider {
    public func propose(goal: String, configuration: ModelConfiguration) async throws -> String {
        guard configuration.isLocalEndpoint, !goal.isEmpty, goal.utf8.count <= 2048 else {
            throw ComputerControlError.unsupported("Use a short goal and local Ollama model.")
        }
        let schema: [String: Any] = [
            "type": "object", "additionalProperties": false, "required": ["tool", "target"],
            "properties": [
                "tool": ["type": "string", "enum": ["open", "observe", "unsupported"]],
                "target": ["type": "string"]
            ]
        ]
        let body: [String: Any] = [
            "model": configuration.model, "stream": false, "format": schema,
            "options": ["temperature": 0, "num_predict": 100],
            "messages": [
                ["role": "system", "content": "Select one action only. open needs an app name. observe describes the screen with an empty target. Use unsupported for compound or other goals. Never execute."],
                ["role": "user", "content": goal]
            ]
        ]
        var request = URLRequest(url: try configuration.validatedBaseURL().appendingPathComponent("api/chat"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 45
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request, delegate: NoRedirect())
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = json["message"] as? [String: Any], let content = message["content"] as? String,
              let command = try JSONDecoder().decode(ToolProposal.self, from: Data(content.utf8)).command else {
            throw ComputerControlError.unsupported("No single supported action found.")
        }
        return command
    }
}

final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
