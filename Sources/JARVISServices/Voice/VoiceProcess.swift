import Foundation
import JARVISCore

/// Restrict inherited environment, drain stdout while the process runs and never log audio/text.
enum VoiceProcess {
    static func run(_ process: Process, input: Data? = nil) async throws -> Data {
        try Task.checkCancellation()
        let allowed = ["HOME", "PATH", "TMPDIR", "LANG", "LC_ALL", "HF_HOME", "VIRTUAL_ENV"]
        var environment = ProcessInfo.processInfo.environment.filter { allowed.contains($0.key) }
        environment["HF_HUB_OFFLINE"] = "1"
        environment["TRANSFORMERS_OFFLINE"] = "1"
        environment["PYTORCH_ENABLE_MPS_FALLBACK"] = "1"
        process.environment = environment
        let output = Pipe()
        let stdin = Pipe()
        process.standardInput = stdin
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        return try await withTaskCancellationHandler {
            let data: Data = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    if let input { try? stdin.fileHandleForWriting.write(contentsOf: input) }
                    try? stdin.fileHandleForWriting.close()
                }
                DispatchQueue.global(qos: .utility).async {
                    let bytes = output.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    continuation.resume(returning: bytes)
                }
            }
            try Task.checkCancellation()
            return data
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }
}
