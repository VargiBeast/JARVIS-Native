import Foundation
import JARVISCore
import JARVISServices
import Testing

private func temporaryDatabaseURL(_ name: String) -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("jarvis-m3-\(UUID().uuidString)")
        .appendingPathComponent(name)
}


@Test func unsupportedSchemaVersionIsRejectedWithoutQuarantiningDatabase() async throws {
    let url = temporaryDatabaseURL("future-schema.sqlite")
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    process.arguments = [url.path, "PRAGMA user_version=99;"]
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)

    let store = SQLiteMemoryStore(databaseURL: url)
    var rejected = false

    do {
        try await store.initialize()
    } catch MemoryEngineError.unsupportedSchemaVersion(let version) {
        rejected = version == 99
    }

    #expect(rejected)
    #expect(FileManager.default.fileExists(atPath: url.path))

    let secondAttempt = SQLiteMemoryStore(databaseURL: url)
    var stillUnsupported = false

    do {
        try await secondAttempt.initialize()
    } catch MemoryEngineError.unsupportedSchemaVersion(let version) {
        stillUnsupported = version == 99
    }

    #expect(stillUnsupported)
    #expect(FileManager.default.fileExists(atPath: url.path))
}

@Test func sqliteMemoryStoreInitializesAndPersistsConversationsAcrossReopen() async throws {
    let url = temporaryDatabaseURL("jarvis.sqlite")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    let first = SQLiteMemoryStore(databaseURL: url)
    try await first.initialize()

    let conversation = Conversation(title: "Persistent chat", isSaved: true)
    try await first.saveConversation(conversation)
    let user = ConversationMessage(role: .user, content: "Remember this")
    let assistant = ConversationMessage(
        role: .assistant,
        content: "I will remember.",
        status: .complete,
        responseDurationSeconds: 1.25,
        timeToFirstTokenSeconds: 0.2,
        tokensPerSecond: 42.5,
        modelLoadDurationSeconds: 0.8
    )
    try await first.saveMessage(user, conversationID: conversation.id, position: 0)
    try await first.saveMessage(assistant, conversationID: conversation.id, position: 1)

    let reopened = SQLiteMemoryStore(databaseURL: url)
    try await reopened.initialize()
    let conversations = try await reopened.loadConversations()
    #expect(conversations.count == 1)
    #expect(conversations[0].title == "Persistent chat")
    #expect(conversations[0].isSaved)
    #expect(conversations[0].messages.count == 2)
    #expect(conversations[0].messages[0].role == .user)
    #expect(conversations[0].messages[1].content == "I will remember.")
    #expect(conversations[0].messages[1].responseDurationSeconds == 1.25)
    #expect(conversations[0].messages[1].timeToFirstTokenSeconds == 0.2)
    #expect(conversations[0].messages[1].tokensPerSecond == 42.5)
}

@Test func conversationDeletionRemovesMessagesAndConversationFTS() async throws {
    let url = temporaryDatabaseURL("delete.sqlite")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = SQLiteMemoryStore(databaseURL: url)
    try await store.initialize()

    let conversation = Conversation(title: "Delete me")
    try await store.saveConversation(conversation)
    let message = ConversationMessage(role: .assistant, content: "unique searchable deletion text")
    try await store.saveMessage(message, conversationID: conversation.id, position: 0)
    #expect(try await store.search(query: "deletion text").count == 1)

    try await store.deleteConversation(id: conversation.id)
    #expect(try await store.loadConversations().isEmpty)
    #expect(try await store.search(query: "deletion text").isEmpty)
}

@Test func memoryCRUDAndFTSSyncAfterUpdateAndDeletion() async throws {
    let url = temporaryDatabaseURL("memories.sqlite")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = SQLiteMemoryStore(databaseURL: url)
    try await store.initialize()

    let memory = MemoryItem(title: "Preference", content: "Use dark mode", tier: .longTerm)
    try await store.saveMemory(memory)
    #expect(try await store.loadMemories(tier: .longTerm).count == 1)
    #expect(try await store.search(query: "dark mode").count == 1)

    var updated = memory
    updated.title = "Display preference"
    updated.content = "Use light mode"
    updated.updatedAt = .now
    try await store.saveMemory(updated)
    #expect(try await store.search(query: "dark mode").isEmpty)
    #expect(try await store.search(query: "light mode").count == 1)

    try await store.deleteMemory(id: memory.id)
    #expect(try await store.loadMemories(tier: nil).isEmpty)
    #expect(try await store.search(query: "light mode").isEmpty)
}

@Test func memoryTierBehaviorKeepsConversationWorkingAndLongTermSeparate() async throws {
    let url = temporaryDatabaseURL("tiers.sqlite")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = SQLiteMemoryStore(databaseURL: url)
    try await store.initialize()

    try await store.saveMemory(MemoryItem(title: "Conversation fact", content: "Context", tier: .conversation))
    try await store.saveMemory(MemoryItem(title: "Temporary task", content: "In progress", tier: .working))
    try await store.saveMemory(MemoryItem(title: "Saved preference", content: "Persistent", tier: .longTerm))

    #expect(try await store.loadMemories(tier: .conversation).count == 1)
    #expect(try await store.loadMemories(tier: .working).count == 1)
    #expect(try await store.loadMemories(tier: .longTerm).count == 1)
    #expect(try await store.loadMemories(tier: nil).count == 3)
}

@Test func ftsSearchHandlesEmptyQueriesAndSpecialCharacters() async throws {
    let url = temporaryDatabaseURL("fts.sqlite")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = SQLiteMemoryStore(databaseURL: url)
    try await store.initialize()

    let memory = MemoryItem(title: "Symbols", content: "C++ and \"quoted\" values")
    try await store.saveMemory(memory)
    #expect(try await store.search(query: "").isEmpty)
    #expect(try await store.search(query: "   ").isEmpty)
    #expect(try await store.search(query: "C++").count >= 1)
    #expect(try await store.search(query: "\"quoted").count >= 1)
}

@Test func retentionKeepsSavedConversationsAndSavedMemories() async throws {
    let url = temporaryDatabaseURL("retention.sqlite")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = SQLiteMemoryStore(databaseURL: url)
    try await store.initialize()

    let oldDate = Date(timeIntervalSince1970: 1)
    let oldUnsaved = Conversation(title: "Old unsaved", createdAt: oldDate, updatedAt: oldDate, isSaved: false)
    let oldSaved = Conversation(title: "Old saved", createdAt: oldDate, updatedAt: oldDate, isSaved: true)
    try await store.saveConversation(oldUnsaved)
    try await store.saveConversation(oldSaved)
    let deleted = try await store.applyRetention(now: .now)
    #expect(deleted >= 1)

    let loaded = try await store.loadConversations()
    #expect(loaded.map(\.id).contains(oldSaved.id))
    #expect(loaded.map(\.id).contains(oldUnsaved.id) == false)

    let memory = MemoryItem(title: "Permanent", content: "Never expire")
    try await store.saveMemory(memory)
    #expect(try await store.loadMemories(tier: nil).count == 1)
}

@Test func retentionRemovesStaleConversationFTSEntries() async throws {
    let url = temporaryDatabaseURL("retention-fts.sqlite")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = SQLiteMemoryStore(databaseURL: url)
    try await store.initialize()

    let oldDate = Date(timeIntervalSince1970: 1)
    let oldUnsaved = Conversation(title: "Old searchable", createdAt: oldDate, updatedAt: oldDate, isSaved: false)
    try await store.saveConversation(oldUnsaved)
    let message = ConversationMessage(role: .user, content: "unique retention fts phrase xyzzy")
    try await store.saveMessage(message, conversationID: oldUnsaved.id, position: 0)

    #expect(try await store.search(query: "xyzzy").count == 1)

    let deleted = try await store.applyRetention(now: .now)
    #expect(deleted >= 1)
    #expect(try await store.search(query: "xyzzy").isEmpty)
}

@Test func workingContextRoundTripAndClear() async throws {
    let url = temporaryDatabaseURL("working.sqlite")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = SQLiteMemoryStore(databaseURL: url)
    try await store.initialize()

    try await store.setWorkingContext(key: "active_task", value: "prepare report")
    try await store.setWorkingContext(key: "focus_app", value: "Pages")
    var context = try await store.loadWorkingContext()
    #expect(context["active_task"] == "prepare report")
    #expect(context["focus_app"] == "Pages")

    try await store.setWorkingContext(key: "active_task", value: "send email")
    context = try await store.loadWorkingContext()
    #expect(context["active_task"] == "send email")

    try await store.clearWorkingContext(key: "focus_app")
    context = try await store.loadWorkingContext()
    #expect(context["focus_app"] == nil)
    #expect(context["active_task"] == "send email")

    try await store.clearWorkingContext(key: nil)
    context = try await store.loadWorkingContext()
    #expect(context.isEmpty)
}

@Test func legacyImporterIsExplicitAndPreventsDuplicateImports() async throws {
    let temporaryDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("jarvis-legacy-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temporaryDirectory) }
    let legacyURL = temporaryDirectory.appendingPathComponent("jarvis.db")

    // The fixture uses the common legacy shape; import remains dynamic for unknown fixture shapes.
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    process.arguments = [
        legacyURL.path,
        "CREATE TABLE conversations(id TEXT PRIMARY KEY,title TEXT); CREATE TABLE messages(id TEXT PRIMARY KEY,conversation_id TEXT,role TEXT,content TEXT); INSERT INTO conversations VALUES('conv-1','Legacy'); INSERT INTO messages VALUES('msg-1','conv-1','user','Imported fixture');"
    ]
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)

    let store = SQLiteMemoryStore(databaseURL: temporaryDirectory.appendingPathComponent("new.sqlite"))
    try await store.initialize()
    let first = try await store.importLegacyDatabase(at: legacyURL)
    #expect(first.importedMessages == 1)
    let second = try await store.importLegacyDatabase(at: legacyURL)
    #expect(second.skippedDuplicates == 1)
}

@Test func responseTimerAndPerformanceCalculationsDistinguishUnavailableValues() {
    let start = ContinuousClock.now
    let end = start + .milliseconds(125)
    let duration = end - start
    let components = duration.components
    let elapsed = Double(components.seconds) + Double(components.attoseconds) / 1e18
    #expect(elapsed >= 0.12)
    #expect(elapsed < 0.14)

    let metrics = GenerationMetrics(
        evalCount: 100,
        evalDurationNanoseconds: 2_000_000_000
    )
    #expect(metrics.tokensPerSecond == 50)
    #expect(GenerationMetrics().tokensPerSecond == nil)
    #expect(GenerationMetrics(evalCount: 100, evalDurationNanoseconds: 0).tokensPerSecond == nil)
}

@Test func interruptedTurnReopensCancelledAndEmptyFTSIsSafe() async throws {
    let url = temporaryDatabaseURL("interrupted.sqlite")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = SQLiteMemoryStore(databaseURL: url)
    try await store.initialize()
    let turn = Conversation(messages: [
        ConversationMessage(role: .user, content: "Question"),
        ConversationMessage(role: .assistant, content: "", status: .streaming)
    ])
    try await store.saveTurn(turn)
    await store.close()
    try await store.initialize()
    let restored = try await store.loadConversations()
    #expect(restored.first?.messages.last?.status == .cancelled)
    #expect(try await store.search(query: "!!!").isEmpty)
    #expect(try await store.search(query: "Question", limit: 0).isEmpty)
    await store.close()
}

@Test func incrementalLegacyImportPreservesThreadPosition() async throws {
    let url = temporaryDatabaseURL("import.sqlite")
    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    let store = SQLiteMemoryStore(databaseURL: url)
    try await store.initialize()
    let legacy = url.deletingLastPathComponent().appendingPathComponent("source.db")
    for sql in [
        "CREATE TABLE messages(id TEXT, conversation_id TEXT, role TEXT, content TEXT); INSERT INTO messages VALUES('m1','thread','user','A'),('m2','thread','assistant','B');",
        "INSERT INTO messages VALUES('m3','thread','user','C');"
    ] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
        process.arguments = [legacy.path, sql]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        _ = try await store.importLegacyDatabase(at: legacy)
    }
    let restored = try await store.loadConversations()
    #expect(restored.count == 1)
    #expect(restored.first?.messages.map(\.content) == ["A", "B", "C"])
    await store.close()
}
