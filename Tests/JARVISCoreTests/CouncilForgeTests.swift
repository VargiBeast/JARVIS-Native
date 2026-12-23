import Foundation
import Testing
@testable import JARVISCore
@testable import JARVISServices

@MainActor @Test func theCouncilDebatesAndSurvivesASilentMember() async throws {
    var asked: [String] = []
    let council = CouncilEngine(members: ["a", "b", "broken"], chair: "b") { name, prompt in
        asked.append(name)
        if name == "broken" { throw ForgeProblem("offline") }
        if prompt.contains("Write ONE answer") { return "Learn Swift." }
        return prompt.contains("Others answered too") ? "I object." : "\(name) says Swift."
    }
    let answer = try await council.run("Swift or Kotlin?")
    #expect(answer.hasPrefix("Learn Swift.") && answer.contains("a, b") && !answer.contains("broken"))
    #expect(asked == ["a", "b", "broken", "a", "b", "b"])
    let alone = CouncilEngine(members: ["a"], chair: "a") { _, _ in "x" }
    await #expect(throws: CouncilEngine.Problem.tooFew) { try await alone.run("?") }
}

private let good = ["name": "splitBill", "purpose": "Splits a bill.", "input": "total and people", "code": "function run(input) { const [a, b] = input.split(' ').map(Number); return (a / b).toFixed(2); }",
                    "tests": #"[{"input":"100 4","expect":"25.00"},{"input":"9 2","expect":4.5}]"#]

@Test func forgedToolsNeedRealTests() throws {
    let tool = try ForgePolicy.parse(good).get()
    #expect(tool.checks.count == 2 && tool.checks[1].expect == "4.5")
    var bad = good; bad["tests"] = #"[{"input":"1","expect":"x"},{"input":"2","expect":"x"}]"#
    #expect(throws: ForgeProblem.self) { try ForgePolicy.parse(bad).get() }
    bad = good; bad["name"] = "shell"
    #expect(throws: ForgeProblem.self) { try ForgePolicy.parse(bad).get() }
    bad = good; bad["code"] = "run = 1"
    #expect(throws: ForgeProblem.self) { try ForgePolicy.parse(bad).get() }
}

@Test func forgedCodeSeesOnlyPlainJavaScript() {
    #expect(ForgeRunner.evaluate(.init(code: good["code"]!, input: "100 4")) == .init(output: "25.00"))
    let reach = "function run(i) { return [typeof fetch, typeof require, typeof process, typeof XMLHttpRequest, typeof ObjC, typeof $].join(); }"
    #expect(ForgeRunner.evaluate(.init(code: reach, input: "")).output == "undefined,undefined,undefined,undefined,undefined,undefined")
    #expect(ForgeRunner.evaluate(.init(code: "function run(i) { throw new Error('no'); }", input: "")).failed)
    #expect(ForgeRunner.evaluate(.init(code: "function run(i) { return {a: 1}; }", input: "")).output == #"{"a":1}"#)
}

@Test func thePaletteFindsThings() {
    let items = [(title: "Open Settings", keywords: "preferences"), (title: "Missions", keywords: "goals background"), (title: "Rewind", keywords: "history settings")]
    #expect(PaletteSearch.rank("mis", in: items) == [1])
    #expect(PaletteSearch.rank("settings", in: items) == [0, 2])
    #expect(PaletteSearch.rank("", in: items) == [0, 1, 2] && PaletteSearch.rank("zzz", in: items).isEmpty)
}
