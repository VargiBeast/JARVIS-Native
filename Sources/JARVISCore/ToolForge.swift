import Foundation

/// A small tool JARVIS wrote itself. It turns text into text and can do nothing else.
public struct ForgedTool: Codable, Equatable, Identifiable, Sendable {
    public struct Check: Codable, Equatable, Sendable {
        public var input: String
        public var expect: String
        public init(input: String, expect: String) { self.input = input; self.expect = expect }
    }
    public var name: String
    public var purpose: String
    public var input: String
    public var code: String
    public var checks: [Check]
    public var enabled = true
    public var createdAt: Date
    public var id: String { name }
    public init(name: String, purpose: String, input: String, code: String, checks: [Check], createdAt: Date = .now) {
        self.name = name; self.purpose = purpose; self.input = input; self.code = code; self.checks = checks; self.createdAt = createdAt
    }
    /// One line for the model.
    public var line: String { "\(name): \(purpose) Input: \(input)" }
}

public enum ForgePolicy {
    /// Reads what the model wrote. The text explains what is wrong, so the model can correct it.
    public static func parse(_ arguments: [String: String]) -> Result<ForgedTool, ForgeProblem> {
        func text(_ key: String, _ limit: Int) -> String {
            String((arguments[key] ?? "").replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces).prefix(limit))
        }
        let name = text("name", 40), code = arguments["code"] ?? ""
        guard name.range(of: #"^[a-z][a-zA-Z0-9]{2,30}$"#, options: .regularExpression) != nil else { return .failure(.init("The name must be one word in letters and digits, like splitBill.")) }
        guard AgentTool(rawValue: name) == nil else { return .failure(.init("That name is already used by a built-in tool.")) }
        guard !text("purpose", 200).isEmpty else { return .failure(.init("Say in one sentence what the tool does.")) }
        guard code.count <= 12_000, code.range(of: #"function\s+run\s*\("#, options: .regularExpression) != nil else {
            return .failure(.init("The code must be JavaScript under 12,000 characters with a function run(input) that returns text."))
        }
        var checks: [ForgedTool.Check] = []
        if let list = try? JSONSerialization.jsonObject(with: Data((arguments["tests"] ?? "").utf8)) as? [[String: Any]] {
            for item in list.prefix(6) {
                func value(_ key: String) -> String? { item[key].map { $0 as? String ?? "\($0)" } }
                if let input = value("input"), let expect = value("expect") { checks.append(.init(input: input, expect: expect)) }
            }
        }
        // Two different answers, so a tool that always says the same thing cannot pass.
        guard Set(checks.map(\.input)).count >= 2, Set(checks.map(\.expect)).count >= 2 else {
            return .failure(.init("Give at least two tests with different inputs and different expected results."))
        }
        return .success(.init(name: name, purpose: text("purpose", 200), input: text("input", 160), code: code, checks: checks))
    }

    public static func matches(_ output: String, _ expected: String) -> Bool {
        func plain(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        return plain(output) == plain(expected)
    }
}

public struct ForgeProblem: LocalizedError, Equatable, Sendable {
    public let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public struct ForgeJob: Codable, Sendable {
    public var code: String
    public var input: String
    public init(code: String, input: String) { self.code = code; self.input = input }
}
public struct ForgeAnswer: Codable, Equatable, Sendable {
    public var output: String
    public var failed: Bool
    public init(output: String, failed: Bool = false) { self.output = output; self.failed = failed }
}
