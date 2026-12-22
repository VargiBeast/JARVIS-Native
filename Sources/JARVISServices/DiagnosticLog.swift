import Foundation
import JARVISCore

public enum DiagnosticContext {
    @TaskLocal public static var session: UUID?
}

/// Private, bounded JSON-lines diagnostics. Only typed events cross this boundary.
public final class DiagnosticLog: @unchecked Sendable {
    public static let shared = DiagnosticLog()
    private let queue = DispatchQueue(label: "com.jarvis.native.diagnostics", qos: .utility)
    private let directory: URL
    private let maxBytes = 512 * 1024
    private let generations = 4
    private let retention: TimeInterval = 7 * 86_400
    private var storageError = false
    private var memory: [DiagnosticEvent] = []
    public init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("JARVIS/Diagnostics", isDirectory: true)
    }
    public func record(_ kind: DiagnosticKind, _ severity: DiagnosticSeverity = .info,
                       session: UUID? = DiagnosticContext.session, value: Int? = nil, secondary: Int? = nil) {
        let event = DiagnosticEvent(kind: kind, severity: severity, session: session, value: value, secondary: secondary)
        queue.async { self.append(event) }
    }
    private func file(_ index: Int) -> URL { directory.appendingPathComponent("events-\(index).jsonl") }
    private func prune() {
        for index in 0..<generations {
            let url = file(index)
            if let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
               Date().timeIntervalSince(date) > retention { try? FileManager.default.removeItem(at: url) }
        }
    }
    private func append(_ event: DiagnosticEvent) {
        // Bounded in-memory fallback makes a disk error visible in the viewer.
        memory.append(event); if memory.count > 300 { memory.removeFirst(memory.count - 300) }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            prune()
            let url = file(0)
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            if size >= maxBytes {
                try? FileManager.default.removeItem(at: file(generations - 1))
                for index in (0..<(generations - 1)).reversed() where FileManager.default.fileExists(atPath: file(index).path) {
                    try FileManager.default.moveItem(at: file(index), to: file(index + 1))
                }
            }
            if !FileManager.default.fileExists(atPath: url.path) {
                guard FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            var data = try JSONEncoder().encode(event); data.append(10)
            try handle.write(contentsOf: data)
            storageError = false
        } catch { storageError = true }
    }
    public func snapshot() async -> (events: [DiagnosticEvent], storageError: Bool) {
        await withCheckedContinuation { continuation in
            queue.async {
                self.prune()
                var byID: [UUID: DiagnosticEvent] = [:]
                for index in 0..<self.generations {
                    if let data = try? Data(contentsOf: self.file(index)), data.count <= self.maxBytes + 4096 {
                        for line in data.split(separator: 10) {
                            if let event = try? JSONDecoder().decode(DiagnosticEvent.self, from: Data(line)) { byID[event.id] = event }
                        }
                    }
                }
                for event in self.memory { byID[event.id] = event }
                let events = byID.values.filter { Date().timeIntervalSince($0.timestamp) <= self.retention }.sorted { $0.timestamp < $1.timestamp }
                continuation.resume(returning: (Array(events.suffix(4000)), self.storageError))
            }
        }
    }
    public func export() async throws -> Data {
        let result = await snapshot()
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(result.events)
    }
}
