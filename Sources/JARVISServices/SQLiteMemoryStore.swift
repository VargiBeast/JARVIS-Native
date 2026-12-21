import Foundation
import JARVISCore
import SQLite3

public actor SQLiteMemoryStore: MemoryEngine {
    public static let defaultDatabaseURL = FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
    )[0]
        .appendingPathComponent("JARVIS", isDirectory: true)
        .appendingPathComponent("jarvis.sqlite")

    private let databaseURL: URL
    private var database: OpaquePointer?

    public init(databaseURL: URL = SQLiteMemoryStore.defaultDatabaseURL) {
        self.databaseURL = databaseURL
    }

    public func initialize() async throws {
        guard database == nil else { return }
        try createDatabaseDirectory()
        try openDatabase()
        do {
            try configureConnection()
            try migrate()
            try verifyIntegrity()
        } catch let MemoryEngineError.unsupportedSchemaVersion(version) {
            closeDatabase()
            throw MemoryEngineError.unsupportedSchemaVersion(version)
        } catch MemoryEngineError.invalidDatabase {
            // Only a confirmed integrity failure is eligible for recovery.
            closeDatabase()
            try quarantineDatabaseIfPresent()
            try openDatabase()
            try configureConnection()
            try migrate()
            try verifyIntegrity()
        } catch {
            closeDatabase()
            throw error
        }
    }

    public func close() {
        closeDatabase()
    }

    private func openDatabase() throws {
        guard sqlite3_open_v2(
            databaseURL.path,
            &database,
            SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX,
            nil
        ) == SQLITE_OK else {
            let failure = databaseError("Unable to open the database.")
            closeDatabase()
            throw failure
        }
    }

    private func configureConnection() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: databaseURL.path)
        try execute("PRAGMA secure_delete=ON")
        try execute("PRAGMA journal_mode=WAL")
        try execute("PRAGMA synchronous=NORMAL")
        try execute("PRAGMA foreign_keys=ON")
        try execute("PRAGMA busy_timeout=5000")
    }

    private func verifyIntegrity() throws {
        let result = try textQuery("PRAGMA quick_check")
        guard result.lowercased() == "ok" else {
            throw MemoryEngineError.invalidDatabase("Integrity check failed: \(result)")
        }
    }

    private func closeDatabase() {
        if let database {
            sqlite3_close_v2(database)
            self.database = nil
        }
    }

    private func quarantineDatabaseIfPresent() throws {
        let fm = FileManager.default
        guard fm.fileExists(atPath: databaseURL.path) else { return }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let quarantineURL = databaseURL.deletingLastPathComponent()
            .appendingPathComponent("jarvis.sqlite.corrupt-\(stamp)-\(UUID().uuidString)")
        // Never delete an earlier recovery copy.
        try fm.moveItem(at: databaseURL, to: quarantineURL)
        // Preserve any remaining sidecars alongside the quarantined database.
        let wal = URL(fileURLWithPath: databaseURL.path + "-wal")
        let shm = URL(fileURLWithPath: databaseURL.path + "-shm")
        for file in [wal, shm] where fm.fileExists(atPath: file.path) {
            try fm.moveItem(at: file, to: URL(fileURLWithPath: quarantineURL.path + String(file.path.suffix(4))))
        }
    }

    private func textQuery(_ sql: String) throws -> String {
        let statement = try prepare(sql)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else {
            throw databaseError("Query returned no rows: \(sql)")
        }
        return textColumn(statement, 0) ?? ""
    }

    private func createDatabaseDirectory() throws {
        let directory = databaseURL.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        } catch {
            throw MemoryEngineError.database(error.localizedDescription)
        }
    }

    private func migrate() throws {
        let version = try integerQuery("PRAGMA user_version")
        guard version <= 2 else {
            throw MemoryEngineError.unsupportedSchemaVersion(version)
        }
        guard version < 2 else { return }
        try transaction {
            if version < 1 { try execute(schemaV1) }
            try execute(schemaV2)
            try execute("PRAGMA user_version=2")
        }
    }

    private var schemaV2: String {
        """
        CREATE TABLE IF NOT EXISTS legacy_threads (
            source_path TEXT NOT NULL,
            thread_id TEXT NOT NULL,
            conversation_id TEXT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
            PRIMARY KEY(source_path, thread_id)
        );
        """
    }

    private var schemaV1: String {
        """
        CREATE TABLE IF NOT EXISTS conversations (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            is_saved INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS messages (
            id TEXT PRIMARY KEY,
            conversation_id TEXT NOT NULL,
            role TEXT NOT NULL,
            content TEXT NOT NULL,
            status TEXT NOT NULL,
            error_message TEXT,
            position INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            response_duration_seconds REAL,
            ttft_seconds REAL,
            tokens_per_second REAL,
            model_load_duration_seconds REAL,
            is_cold_start INTEGER,
            FOREIGN KEY(conversation_id) REFERENCES conversations(id) ON DELETE CASCADE,
            UNIQUE(conversation_id, position)
        );
        CREATE INDEX IF NOT EXISTS idx_messages_conversation ON messages(conversation_id, position);

        CREATE TABLE IF NOT EXISTS memories (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            content TEXT NOT NULL,
            tier TEXT NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS working_memory (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL,
            updated_at TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS legacy_imports (
            source_path TEXT NOT NULL,
            legacy_id TEXT NOT NULL,
            conversation_id TEXT NOT NULL,
            PRIMARY KEY(source_path, legacy_id),
            FOREIGN KEY(conversation_id) REFERENCES conversations(id) ON DELETE CASCADE
        );

        CREATE VIRTUAL TABLE IF NOT EXISTS conversation_fts USING fts5(
            content,
            conversation_id UNINDEXED,
            message_id UNINDEXED
        );
        CREATE VIRTUAL TABLE IF NOT EXISTS memory_fts USING fts5(
            content,
            memory_id UNINDEXED,
            title UNINDEXED
        );
        """
    }

    public func loadConversations() async throws -> [Conversation] {
        try ensureOpen()
        var conversations: [UUID: Conversation] = [:]
        var order: [UUID] = []

        let conversationSQL = """
            SELECT id, title, is_saved, created_at, updated_at
            FROM conversations
            ORDER BY updated_at DESC
        """
        let statement = try prepare(conversationSQL)
        defer { sqlite3_finalize(statement) }

        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = uuidColumn(statement, 0),
                  let title = textColumn(statement, 1),
                  let created = dateColumn(statement, 3),
                  let updated = dateColumn(statement, 4) else {
                continue
            }
            let conversation = Conversation(
                id: id,
                title: title,
                messages: [],
                createdAt: created,
                updatedAt: updated,
                isSaved: sqlite3_column_int(statement, 2) != 0
            )
            conversations[id] = conversation
            order.append(id)
        }

        let messageSQL = """
            SELECT id, conversation_id, role, content, status, error_message,
                   created_at, response_duration_seconds, ttft_seconds,
                   tokens_per_second, model_load_duration_seconds, is_cold_start
            FROM messages
            ORDER BY conversation_id, position
        """
        let messageStatement = try prepare(messageSQL)
        defer { sqlite3_finalize(messageStatement) }
        while sqlite3_step(messageStatement) == SQLITE_ROW {
            guard let messageID = uuidColumn(messageStatement, 0),
                  let conversationID = uuidColumn(messageStatement, 1),
                  let roleText = textColumn(messageStatement, 2),
                  let role = ConversationRole(rawValue: roleText),
                  let content = textColumn(messageStatement, 3),
                  let statusText = textColumn(messageStatement, 4),
                  let status = MessageStatus(rawValue: statusText),
                  let created = dateColumn(messageStatement, 6),
                  conversations[conversationID] != nil else {
                continue
            }

            let message = ConversationMessage(
                id: messageID,
                role: role,
                content: content,
                status: status == .streaming ? .cancelled : status,
                errorMessage: status == .streaming ? "Interrupted before completion" : textColumn(messageStatement, 5),
                createdAt: created,
                responseDurationSeconds: doubleColumn(messageStatement, 7),
                timeToFirstTokenSeconds: doubleColumn(messageStatement, 8),
                tokensPerSecond: doubleColumn(messageStatement, 9),
                modelLoadDurationSeconds: doubleColumn(messageStatement, 10),
                isColdStart: intColumn(messageStatement, 11).map { $0 != 0 }
            )
            if var conversation = conversations.removeValue(forKey: conversationID) {
                conversation.messages.append(message)
                conversations[conversationID] = conversation
            }
        }

        return order.compactMap { conversations[$0] }
    }

    private func transaction(_ body: () throws -> Void) throws {
        try execute("SAVEPOINT jarvis_write")
        do {
            try body()
            try execute("RELEASE jarvis_write")
        } catch {
            try? execute("ROLLBACK TO jarvis_write")
            try? execute("RELEASE jarvis_write")
            throw error
        }
    }

    public func saveTurn(_ conversation: Conversation) async throws {
        try transaction {
            try saveConversation(conversation)
            for index in conversation.messages.indices.suffix(2) {
                try saveMessage(conversation.messages[index], conversationID: conversation.id, position: index)
            }
        }
    }

    public func saveConversation(_ conversation: Conversation) throws {
        try ensureOpen()
        let SQL = """
            INSERT INTO conversations(id, title, is_saved, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                title=excluded.title,
                is_saved=excluded.is_saved,
                updated_at=excluded.updated_at
        """
        let statement = try prepare(SQL)
        defer { sqlite3_finalize(statement) }
        try bind(conversation.id.uuidString, to: statement, index: 1)
        try bind(conversation.title, to: statement, index: 2)
        sqlite3_bind_int(statement, 3, conversation.isSaved ? 1 : 0)
        try bind(dateString(conversation.createdAt), to: statement, index: 4)
        try bind(dateString(conversation.updatedAt), to: statement, index: 5)
        try step(statement)
    }

    public func saveMessage(_ message: ConversationMessage, conversationID: UUID, position: Int) throws {
        try transaction {
            try ensureOpen()
            let SQL = """
                INSERT INTO messages(
                    id, conversation_id, role, content, status, error_message, position,
                    created_at, response_duration_seconds, ttft_seconds, tokens_per_second,
                    model_load_duration_seconds, is_cold_start
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET
                    conversation_id=excluded.conversation_id,
                    role=excluded.role,
                    content=excluded.content,
                    status=excluded.status,
                    error_message=excluded.error_message,
                    position=excluded.position,
                    response_duration_seconds=excluded.response_duration_seconds,
                    ttft_seconds=excluded.ttft_seconds,
                    tokens_per_second=excluded.tokens_per_second,
                    model_load_duration_seconds=excluded.model_load_duration_seconds,
                    is_cold_start=excluded.is_cold_start
            """
            let statement = try prepare(SQL)
            defer { sqlite3_finalize(statement) }
            try bind(message.id.uuidString, to: statement, index: 1)
            try bind(conversationID.uuidString, to: statement, index: 2)
            try bind(message.role.rawValue, to: statement, index: 3)
            try bind(message.content, to: statement, index: 4)
            try bind(message.status.rawValue, to: statement, index: 5)
            if let error = message.errorMessage {
                try bind(error, to: statement, index: 6)
            } else {
                sqlite3_bind_null(statement, 6)
            }
            sqlite3_bind_int(statement, 7, Int32(position))
            try bind(dateString(message.createdAt), to: statement, index: 8)
            bindOptionalDouble(message.responseDurationSeconds, statement: statement, index: 9)
            bindOptionalDouble(message.timeToFirstTokenSeconds, statement: statement, index: 10)
            bindOptionalDouble(message.tokensPerSecond, statement: statement, index: 11)
            bindOptionalDouble(message.modelLoadDurationSeconds, statement: statement, index: 12)
            if let cold = message.isColdStart {
                sqlite3_bind_int(statement, 13, cold ? 1 : 0)
            } else {
                sqlite3_bind_null(statement, 13)
            }
            try step(statement)

            try synchronizeConversationFTS(conversationID: conversationID, message: message)
        }
    }

    public func deleteConversation(id: UUID) async throws {
        try transaction {
            try ensureOpen()
            try deleteConversationFTS(conversationID: id)
            let statement = try prepare("DELETE FROM conversations WHERE id = ?")
            defer { sqlite3_finalize(statement) }
            try bind(id.uuidString, to: statement, index: 1)
            try step(statement)
        }
    }

    public func setConversationSaved(id: UUID, isSaved: Bool) async throws {
        let statement = try prepare("UPDATE conversations SET is_saved = ?, updated_at = ? WHERE id = ?")
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_int(statement, 1, isSaved ? 1 : 0)
        try bind(dateString(.now), to: statement, index: 2)
        try bind(id.uuidString, to: statement, index: 3)
        try step(statement)
    }

    public func loadMemories(tier: MemoryTier? = nil) async throws -> [MemoryItem] {
        try ensureOpen()
        let SQL = tier == nil
            ? "SELECT id,title,content,tier,created_at,updated_at FROM memories ORDER BY updated_at DESC"
            : "SELECT id,title,content,tier,created_at,updated_at FROM memories WHERE tier=? ORDER BY updated_at DESC"
        let statement = try prepare(SQL)
        defer { sqlite3_finalize(statement) }
        if let tier {
            try bind(tier.rawValue, to: statement, index: 1)
        }
        var items: [MemoryItem] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = uuidColumn(statement, 0),
                  let title = textColumn(statement, 1),
                  let content = textColumn(statement, 2),
                  let tierText = textColumn(statement, 3),
                  let tier = MemoryTier(rawValue: tierText),
                  let created = dateColumn(statement, 4),
                  let updated = dateColumn(statement, 5) else {
                continue
            }
            items.append(MemoryItem(id: id, title: title, content: content, tier: tier, createdAt: created, updatedAt: updated))
        }
        return items
    }

    public func saveMemory(_ memory: MemoryItem) async throws {
        try transaction {
            let SQL = """
                INSERT INTO memories(id,title,content,tier,created_at,updated_at)
                VALUES(?,?,?,?,?,?)
                ON CONFLICT(id) DO UPDATE SET
                    title=excluded.title,
                    content=excluded.content,
                    tier=excluded.tier,
                    updated_at=excluded.updated_at
            """
            let statement = try prepare(SQL)
            defer { sqlite3_finalize(statement) }
            try bind(memory.id.uuidString, to: statement, index: 1)
            try bind(memory.title, to: statement, index: 2)
            try bind(memory.content, to: statement, index: 3)
            try bind(memory.tier.rawValue, to: statement, index: 4)
            try bind(dateString(memory.createdAt), to: statement, index: 5)
            try bind(dateString(memory.updatedAt), to: statement, index: 6)
            try step(statement)

            try deleteMemoryFTS(memoryID: memory.id)
            let insert = try prepare("INSERT INTO memory_fts(content,memory_id,title) VALUES(?,?,?)")
            defer { sqlite3_finalize(insert) }
            try bind(memory.content, to: insert, index: 1)
            try bind(memory.id.uuidString, to: insert, index: 2)
            try bind(memory.title, to: insert, index: 3)
            try step(insert)
        }
    }

    public func deleteMemory(id: UUID) async throws {
        try transaction {
            try deleteMemoryFTS(memoryID: id)
            let delete = try prepare("DELETE FROM memories WHERE id = ?")
            defer { sqlite3_finalize(delete) }
            try bind(id.uuidString, to: delete, index: 1)
            try step(delete)
        }
    }

    public func search(query: String, limit: Int = 50) async throws -> [MemorySearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let ftsQuery = makeFTSQuery(trimmed)
        guard !ftsQuery.isEmpty, limit > 0 else { return [] }
        var results: [MemorySearchResult] = []

        let conversationSQL = """
            SELECT conversation_id, message_id, content
            FROM conversation_fts
            WHERE conversation_fts MATCH ? ORDER BY rank
            LIMIT ?
        """
        let cStatement = try prepare(conversationSQL)
        defer { sqlite3_finalize(cStatement) }
        try bind(ftsQuery, to: cStatement, index: 1)
        sqlite3_bind_int(cStatement, 2, Int32(clamping: limit))
        while sqlite3_step(cStatement) == SQLITE_ROW {
            guard let conversationText = textColumn(cStatement, 0),
                  let conversationID = UUID(uuidString: conversationText),
                  let messageText = textColumn(cStatement, 1),
                  let messageID = UUID(uuidString: messageText),
                  let content = textColumn(cStatement, 2) else { continue }
            results.append(MemorySearchResult(
                id: messageID,
                kind: .conversation,
                title: "Conversation message",
                snippet: String(content.prefix(180)),
                conversationID: conversationID,
                messageID: messageID
            ))
        }

        let memorySQL = """
            SELECT memory_id, title, content
            FROM memory_fts
            WHERE memory_fts MATCH ? ORDER BY rank
            LIMIT ?
        """
        let mStatement = try prepare(memorySQL)
        defer { sqlite3_finalize(mStatement) }
        try bind(ftsQuery, to: mStatement, index: 1)
        sqlite3_bind_int(mStatement, 2, Int32(clamping: limit))
        while sqlite3_step(mStatement) == SQLITE_ROW {
            guard let memoryText = textColumn(mStatement, 0),
                  let memoryID = UUID(uuidString: memoryText),
                  let title = textColumn(mStatement, 1),
                  let content = textColumn(mStatement, 2) else { continue }
            results.append(MemorySearchResult(
                id: memoryID,
                kind: .memory,
                title: title,
                snippet: String(content.prefix(180))
            ))
        }
        return Array(results.prefix(limit))
    }

    public func applyRetention(now: Date) async throws -> Int {
        try ensureOpen()
        let cutoff = Calendar.current.date(byAdding: .day, value: -30, to: now) ?? now

        // Collect IDs that will be deleted so FTS can be cleaned before CASCADE removal.
        let selectSQL = """
            SELECT id FROM conversations
            WHERE is_saved = 0
              AND updated_at < ?
        """
        let select = try prepare(selectSQL)
        defer { sqlite3_finalize(select) }
        try bind(dateString(cutoff), to: select, index: 1)
        var ids: [UUID] = []
        while sqlite3_step(select) == SQLITE_ROW {
            if let id = uuidColumn(select, 0) {
                ids.append(id)
            }
        }
        guard !ids.isEmpty else { return 0 }

        try execute("BEGIN IMMEDIATE")
        do {
            for id in ids {
                try deleteConversationFTS(conversationID: id)
            }
            let delete = try prepare("""
                DELETE FROM conversations
                WHERE is_saved = 0
                  AND updated_at < ?
            """)
            defer { sqlite3_finalize(delete) }
            try bind(dateString(cutoff), to: delete, index: 1)
            try step(delete)
            let changes = Int(sqlite3_changes(database))
            try execute("COMMIT")
            return changes
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }


    public func loadWorkingContext() async throws -> [String: String] {
        try ensureOpen()
        let statement = try prepare("SELECT key, value FROM working_memory ORDER BY key")
        defer { sqlite3_finalize(statement) }
        var context: [String: String] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let key = textColumn(statement, 0),
                  let value = textColumn(statement, 1) else { continue }
            context[key] = value
        }
        return context
    }

    public func setWorkingContext(key: String, value: String) async throws {
        try ensureOpen()
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw MemoryEngineError.database("Working context key must not be empty.")
        }
        let SQL = """
            INSERT INTO working_memory(key, value, updated_at)
            VALUES(?, ?, ?)
            ON CONFLICT(key) DO UPDATE SET
                value=excluded.value,
                updated_at=excluded.updated_at
        """
        let statement = try prepare(SQL)
        defer { sqlite3_finalize(statement) }
        try bind(trimmedKey, to: statement, index: 1)
        try bind(value, to: statement, index: 2)
        try bind(dateString(.now), to: statement, index: 3)
        try step(statement)
    }

    public func clearWorkingContext(key: String? = nil) async throws {
        try ensureOpen()
        if let key {
            let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let statement = try prepare("DELETE FROM working_memory WHERE key = ?")
            defer { sqlite3_finalize(statement) }
            try bind(trimmed, to: statement, index: 1)
            try step(statement)
        } else {
            try execute("DELETE FROM working_memory")
        }
    }

    public func importLegacyDatabase(at url: URL) async throws -> LegacyImportResult {
        var legacy: OpaquePointer?
        guard sqlite3_open_v2(url.path, &legacy, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let legacy else {
            throw MemoryEngineError.importFailed("Unable to open legacy database read-only.")
        }
        defer { sqlite3_close(legacy) }

        let tables = try legacyTables(legacy)
        guard !tables.isEmpty else {
            throw MemoryEngineError.importFailed("No tables were found in the legacy database.")
        }

        var messageTable: String?
        var importedConversations = 0
        var importedMessages = 0
        var skipped = 0

        for table in tables {
            let columns = try pragmaColumns(table, database: legacy)
            if messageTable == nil,
               columns.contains(where: { $0 == "content" || $0 == "text" || $0 == "message" }),
               columns.contains(where: { $0 == "role" || $0 == "sender" }) {
                messageTable = table
            }
        }

        guard let messageTable else {
            throw MemoryEngineError.importFailed("Could not identify a legacy conversation or message table.")
        }

        let messageColumns = try pragmaColumns(messageTable, database: legacy)
        let idColumn = messageColumns.first(where: { $0 == "id" })
        let conversationColumn = messageColumns.first(where: {
            $0 == "conversation_id" || $0 == "session_id" || $0 == "chat_id"
        })
        let roleColumn = messageColumns.first(where: { $0 == "role" || $0 == "sender" || $0 == "type" })
        let contentColumn = messageColumns.first(where: { $0 == "content" || $0 == "text" || $0 == "message" })
        guard let contentColumn else {
            throw MemoryEngineError.importFailed("Could not identify legacy message content.")
        }

        let selectedColumns = messageColumns.map(quoteSQLiteIdentifier).joined(separator: ",")
        let statementSQL = "SELECT \(selectedColumns) FROM \(quoteSQLiteIdentifier(messageTable))"
        let statement = try prepare(statementSQL, database: legacy)
        defer { sqlite3_finalize(statement) }

        var threads: [String: (UUID, Int)] = [:]
        // Keep this legacy SQLite statement within the actor's synchronous scope.
        try execute("SAVEPOINT jarvis_write")
        do {
            while true {
                try Task.checkCancellation()
                let status = sqlite3_step(statement)
                if status == SQLITE_DONE { break }
                guard status == SQLITE_ROW else { throw MemoryEngineError.importFailed("Legacy read interrupted") }
                let conversationLegacyID = conversationColumn == nil ? "legacy" :
                    (textColumn(statement, columnIndex(conversationColumn, messageColumns)) ?? "legacy")
                let roleText = roleColumn == nil ? nil :
                    textColumn(statement, columnIndex(roleColumn, messageColumns))?.lowercased()
                let content = textColumn(statement, columnIndex(contentColumn, messageColumns)) ?? ""
                let explicitID = idColumn == nil ? nil : textColumn(statement, columnIndex(idColumn, messageColumns))
                let legacyID = explicitID ?? "legacy:\(conversationLegacyID):\(roleText ?? ""):\(content)"
                guard try !legacyImportExists(sourcePath: url.path, legacyID: legacyID) else {
                    skipped += 1
                    continue
                }

                guard !content.isEmpty else { continue }
                let conversationUUID: UUID
                let position: Int
                if let known = threads[conversationLegacyID] {
                    (conversationUUID, position) = known
                } else {
                    let lookup = try prepare("""
                        SELECT t.conversation_id, COALESCE(MAX(m.position), -1) + 1
                        FROM legacy_threads t LEFT JOIN messages m ON m.conversation_id=t.conversation_id
                        WHERE t.source_path=? AND t.thread_id=? GROUP BY t.conversation_id
                    """)
                    defer { sqlite3_finalize(lookup) }
                    try bind(url.path, to: lookup, index: 1)
                    try bind(conversationLegacyID, to: lookup, index: 2)
                    if sqlite3_step(lookup) == SQLITE_ROW, let id = uuidColumn(lookup, 0) {
                        conversationUUID = id
                        position = Int(sqlite3_column_int64(lookup, 1))
                    } else {
                        let conversation = Conversation(title: "Imported conversation")
                        try saveConversation(conversation)
                        conversationUUID = conversation.id
                        position = 0
                        let insert = try prepare("INSERT INTO legacy_threads VALUES (?, ?, ?)")
                        defer { sqlite3_finalize(insert) }
                        try bind(url.path, to: insert, index: 1)
                        try bind(conversationLegacyID, to: insert, index: 2)
                        try bind(conversationUUID.uuidString, to: insert, index: 3)
                        try step(insert)
                        importedConversations += 1
                    }
                }
                threads[conversationLegacyID] = (conversationUUID, position + 1)
                let role: ConversationRole = roleText == "assistant" || roleText == "jarvis" ? .assistant : .user
                let message = ConversationMessage(role: role, content: content)
                try saveMessage(message, conversationID: conversationUUID, position: position)
                try recordLegacyImport(sourcePath: url.path, legacyID: legacyID, conversationID: conversationUUID)
                importedMessages += 1
            }
            try execute("RELEASE jarvis_write")
        } catch {
            try? execute("ROLLBACK TO jarvis_write")
            try? execute("RELEASE jarvis_write")
            throw error
        }

        return LegacyImportResult(
            importedConversations: importedConversations,
            importedMessages: importedMessages,
            skippedDuplicates: skipped
        )
    }

    private func synchronizeConversationFTS(conversationID: UUID, message: ConversationMessage) throws {
        try deleteConversationFTS(messageID: message.id)
        guard !message.content.isEmpty else { return }
        let insert = try prepare("INSERT INTO conversation_fts(content,conversation_id,message_id) VALUES(?,?,?)")
        defer { sqlite3_finalize(insert) }
        try bind(message.content, to: insert, index: 1)
        try bind(conversationID.uuidString, to: insert, index: 2)
        try bind(message.id.uuidString, to: insert, index: 3)
        try step(insert)
    }

    private func deleteConversationFTS(messageID: UUID? = nil, conversationID: UUID? = nil) throws {
        let SQL: String
        let value: String
        if let messageID {
            SQL = "SELECT rowid FROM conversation_fts WHERE message_id = ?"
            value = messageID.uuidString
        } else if let conversationID {
            SQL = "SELECT rowid FROM conversation_fts WHERE conversation_id = ?"
            value = conversationID.uuidString
        } else {
            return
        }
        let select = try prepare(SQL)
        defer { sqlite3_finalize(select) }
        try bind(value, to: select, index: 1)
        var rowIDs: [Int64] = []
        while sqlite3_step(select) == SQLITE_ROW {
            rowIDs.append(sqlite3_column_int64(select, 0))
        }
        for rowID in rowIDs {
            let delete = try prepare("DELETE FROM conversation_fts WHERE rowid = ?")
            defer { sqlite3_finalize(delete) }
            sqlite3_bind_int64(delete, 1, rowID)
            try step(delete)
        }
    }

    private func deleteMemoryFTS(memoryID: UUID) throws {
        let select = try prepare("SELECT rowid FROM memory_fts WHERE memory_id = ?")
        defer { sqlite3_finalize(select) }
        try bind(memoryID.uuidString, to: select, index: 1)
        var rowIDs: [Int64] = []
        while sqlite3_step(select) == SQLITE_ROW {
            rowIDs.append(sqlite3_column_int64(select, 0))
        }
        for rowID in rowIDs {
            let delete = try prepare("DELETE FROM memory_fts WHERE rowid = ?")
            defer { sqlite3_finalize(delete) }
            sqlite3_bind_int64(delete, 1, rowID)
            try step(delete)
        }
    }

    private func makeFTSQuery(_ query: String) -> String {
        let terms = query
            .split(whereSeparator: { $0.isWhitespace || $0.isPunctuation })
            .map { String($0).replacingOccurrences(of: "\"", with: "\"\"") }
            .filter { !$0.isEmpty }
        return terms.map { "\"\($0)\"" }.joined(separator: " AND ")
    }

    private func ensureOpen() throws {
        guard database != nil else {
            throw MemoryEngineError.database("The memory database is not initialized.")
        }
    }

    private func execute(_ SQL: String) throws {
        guard let database else {
            throw MemoryEngineError.database("The memory database is not initialized.")
        }
        var errorMessage: UnsafeMutablePointer<Int8>?
        let result = sqlite3_exec(database, SQL, nil, nil, &errorMessage)
        if result != SQLITE_OK {
            let detail = errorMessage.map { String(cString: $0) } ?? "Unknown SQLite error"
            sqlite3_free(errorMessage)
            throw MemoryEngineError.database(detail)
        }
    }

    private func prepare(_ SQL: String, database target: OpaquePointer? = nil) throws -> OpaquePointer {
        let targetDatabase = target ?? database
        guard let targetDatabase else {
            throw MemoryEngineError.database("The memory database is not initialized.")
        }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(targetDatabase, SQL, -1, &statement, nil) == SQLITE_OK else {
            throw databaseError("Unable to prepare statement.", targetDatabase)
        }
        guard let statement else {
            throw MemoryEngineError.database("Unable to allocate SQLite statement.")
        }
        return statement
    }

    private func step(_ statement: OpaquePointer) throws {
        let result = sqlite3_step(statement)
        guard result == SQLITE_DONE || result == SQLITE_ROW else {
            throw databaseError("Statement execution failed.")
        }
    }

    private func bind(_ text: String, to statement: OpaquePointer, index: Int32) throws {
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        let result = text.withCString {
            sqlite3_bind_text(statement, index, $0, -1, transient)
        }
        guard result == SQLITE_OK else {
            throw databaseError("Unable to bind text parameter.")
        }
    }

    private func bindOptionalDouble(_ value: Double?, statement: OpaquePointer, index: Int32) {
        if let value {
            sqlite3_bind_double(statement, index, value)
        } else {
            sqlite3_bind_null(statement, index)
        }
    }

    private func integerQuery(_ SQL: String) throws -> Int {
        let statement = try prepare(SQL)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int(statement, 0))
    }

    private func textColumn(_ statement: OpaquePointer, _ column: Int32) -> String? {
        guard let pointer = sqlite3_column_text(statement, column) else { return nil }
        return String(cString: pointer)
    }

    private func uuidColumn(_ statement: OpaquePointer, _ column: Int32) -> UUID? {
        textColumn(statement, column).flatMap(UUID.init(uuidString:))
    }

    private func dateColumn(_ statement: OpaquePointer, _ column: Int32) -> Date? {
        textColumn(statement, column).flatMap(Self.parseDate)
    }

    private func doubleColumn(_ statement: OpaquePointer, _ column: Int32) -> Double? {
        guard sqlite3_column_type(statement, column) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(statement, column)
    }

    private func intColumn(_ statement: OpaquePointer, _ column: Int32) -> Int? {
        guard sqlite3_column_type(statement, column) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int(statement, column))
    }

    private func databaseError(_ fallback: String, _ target: OpaquePointer? = nil) -> MemoryEngineError {
        let targetDatabase = target ?? database
        let detail: String
        if let targetDatabase, let pointer = sqlite3_errmsg(targetDatabase) {
            detail = String(cString: pointer)
        } else {
            detail = fallback
        }
        return .database(detail)
    }

    private func dateString(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func parseDate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }

    private func legacyTables(_ legacy: OpaquePointer) throws -> [String] {
        let statement = try prepare(
            "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
            database: legacy
        )
        defer { sqlite3_finalize(statement) }
        var tables: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let name = textColumn(statement, 0) { tables.append(name) }
        }
        return tables
    }

    private func pragmaColumns(_ table: String, database: OpaquePointer) throws -> [String] {
        let statement = try prepare(
            "PRAGMA table_info(\(quoteSQLiteIdentifier(table)))",
            database: database
        )
        defer { sqlite3_finalize(statement) }
        var columns: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let name = textColumn(statement, 1) { columns.append(name) }
        }
        return columns
    }

    private func quoteSQLiteIdentifier(_ identifier: String) -> String {
        "\"\(identifier.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    private func columnIndex(_ name: String?, _ columns: [String]) -> Int32 {
        guard let name, let index = columns.firstIndex(of: name) else { return -1 }
        return Int32(index)
    }

    private func legacyImportExists(sourcePath: String, legacyID: String) throws -> Bool {
        let statement = try prepare(
            "SELECT 1 FROM legacy_imports WHERE source_path=? AND legacy_id=?"
        )
        defer { sqlite3_finalize(statement) }
        try bind(sourcePath, to: statement, index: 1)
        try bind(legacyID, to: statement, index: 2)
        return sqlite3_step(statement) == SQLITE_ROW
    }

    private func recordLegacyImport(sourcePath: String, legacyID: String, conversationID: UUID) throws {
        let statement = try prepare(
            "INSERT INTO legacy_imports(source_path,legacy_id,conversation_id) VALUES(?,?,?)"
        )
        defer { sqlite3_finalize(statement) }
        try bind(sourcePath, to: statement, index: 1)
        try bind(legacyID, to: statement, index: 2)
        try bind(conversationID.uuidString, to: statement, index: 3)
        try step(statement)
    }
}
