import Foundation
import Darwin
import JARVISCore

/// Run only the explicitly configured local helper, with bounded time and output.
/// Neither stderr nor stdout is written to diagnostics.
enum VoiceProcess {
    static func run(_ process: Process, input: Data? = nil, timeout: Duration = .seconds(60)) async throws -> Data {
        try Task.checkCancellation()
        let allowed = ["HOME", "PATH", "TMPDIR", "LANG", "LC_ALL", "HF_HOME", "VIRTUAL_ENV"]
        var environment = ProcessInfo.processInfo.environment.filter { allowed.contains($0.key) }
        environment["PATH"] = [environment["PATH"] ?? "", "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"].joined(separator: ":")
        environment["HF_HUB_OFFLINE"] = "1"
        environment["TRANSFORMERS_OFFLINE"] = "1"
        environment["PYTORCH_ENABLE_MPS_FALLBACK"] = "1"
        process.environment = environment
        let output = Pipe(), stdin = Pipe()
        process.standardInput = stdin; process.standardOutput = output; process.standardError = FileHandle.nullDevice
        try process.run()
        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Data.self) { group in
                group.addTask {
                    await withCheckedContinuation { continuation in
                        DispatchQueue.global(qos: .utility).async {
                            if let input { try? stdin.fileHandleForWriting.write(contentsOf: input) }
                            try? stdin.fileHandleForWriting.close()
                        }
                        DispatchQueue.global(qos: .utility).async {
                            let handle = output.fileHandleForReading
                            var bytes = Data()
                            while let chunk = try? handle.read(upToCount: 32_768), !chunk.isEmpty {
                                if bytes.count < 2_000_000 { bytes.append(chunk.prefix(2_000_000 - bytes.count)) }
                            }
                            process.waitUntilExit()
                            continuation.resume(returning: bytes)
                        }
                    }
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    Self.terminate(process)
                    throw VoiceError.transcriptionFailed("Local speech helper timed out. Check the local model/runtime.")
                }
                defer { group.cancelAll() }
                guard let result = try await group.next() else { throw CancellationError() }
                try Task.checkCancellation(); return result
            }
        } onCancel: { Self.terminate(process) }
    }
    private static func terminate(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) {
            if process.isRunning { _ = Darwin.kill(process.processIdentifier, SIGKILL) }
        }
    }
}
