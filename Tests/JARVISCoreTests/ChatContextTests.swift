import Testing
import Foundation
import JARVISCore
import JARVISServices

@Test func recallRequiresRelevantLongTermNotes() {
    let notes = [MemoryItem(title: "Coffee", content: "decaf"),
                 MemoryItem(title: "Coffee", content: "temporary", tier: .working),
                 MemoryItem(title: "Lunch", content: "sandwich")]
    let context = ChatContext(history: [], query: "Coffee order?", approved: notes, options: PerformanceProfile.fast.options)
    #expect(context.sources == [notes[0]])
    #expect(context.messages.last?.content.contains("temporary") == false)
    #expect(ChatContext(history: [], query: "Coffee", approved: [], options: PerformanceProfile.fast.options).sources.isEmpty)
}

@Test func contextOmitsBrokenTurnsAndKeepsNewestRequest() {
    let turns = [ConversationMessage(role: .user, content: "Old"),
                 ConversationMessage(role: .assistant, content: "Failed", status: .failed)]
    let context = ChatContext(history: turns, query: "Current", approved: [], options: PerformanceProfile.fast.options)
    #expect(context.messages == [ModelRequestMessage(role: .user, content: "Current")])
}

@Test func shortRouteRequiresInstalledChoice() {
    let main = ModelConfiguration()
    #expect(ChatContext.route(query: "Hi", primary: main, fast: "small", installed: [], profile: .fast) == main)
    #expect(ChatContext.route(query: "Hi", primary: main, fast: "small", installed: ["small"], profile: .fast).model == "small")
    #expect(ChatContext.route(query: "Debug this", primary: main, fast: "small", installed: ["small"], profile: .fast) == main)
}

@Test func localRoutingRejectsCloudAndLookalikeHosts() {
    #expect(!ModelConfiguration(host: "https://localhost.example.org").isLocalEndpoint)
    #expect(!ModelConfiguration(model: "model:cloud").isLocalEndpoint)
    #expect(ModelConfiguration().isLocalEndpoint)
}

@Test func toolOutputCannotIntroduceArbitraryCommands() throws {
    let json = Data(#"{"tool":"open","target":"Safari and delete files"}"#.utf8)
    let proposal = try JSONDecoder().decode(ToolProposal.self, from: json)
    #expect(proposal.command == nil)
}
