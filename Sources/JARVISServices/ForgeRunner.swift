import Foundation
import JARVISCore
import JavaScriptCore

/// Runs a forged tool in a separate copy of JARVIS that only knows plain JavaScript:
/// no files, no network, no Mac. The copy is ended if it takes too long.
public enum ForgeRunner {
    public static let flag = "--forge-worker"
    static let outputLimit = 12_000

    /// The other side. Called first thing at launch, before anything else exists.
    public static func serve() {
        var limit = rlimit(rlim_cur: 4, rlim_max: 5)
        setrlimit(RLIMIT_CPU, &limit)
        let data = FileHandle.standardInput.readDataToEndOfFile()
        let answer = (try? JSONDecoder().decode(ForgeJob.self, from: data)).map(evaluate) ?? ForgeAnswer(output: "Unreadable job.", failed: true)
        if let reply = try? JSONEncoder().encode(answer) { FileHandle.standardOutput.write(reply) }
    }

    static func evaluate(_ job: ForgeJob) -> ForgeAnswer {
        guard let context = JSContext() else { return .init(output: "JavaScript is not available.", failed: true) }
        context.evaluateScript(job.code)
        if let problem = context.exception { return .init(output: "Error: \(problem)", failed: true) }
        guard let function = context.objectForKeyedSubscript("run"), !function.isUndefined,
              let result = function.call(withArguments: [job.input]) else {
            return .init(output: "Error: " + (context.exception.map { "\($0)" } ?? "run(input) is missing."), failed: true)
        }
        if let problem = context.exception { return .init(output: "Error: \(problem)", failed: true) }
        guard !result.isUndefined, !result.isNull else { return .init(output: "Error: run(input) returned nothing.", failed: true) }
        let text: String? = result.isObject ? context.objectForKeyedSubscript("JSON")?.invokeMethod("stringify", withArguments: [result])?.toString() : result.toString()
        return .init(output: String((text ?? "").prefix(outputLimit)))
    }

    public static func run(_ code: String, input: String, executable: URL? = Bundle.main.executableURL) async -> ForgeAnswer {
        guard let executable, let job = try? JSONEncoder().encode(ForgeJob(code: code, input: String(input.prefix(20_000)))) else {
            return .init(output: "The tool could not start.", failed: true)
        }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process(), incoming = Pipe(), outgoing = Pipe()
                process.executableURL = executable
                process.arguments = [flag]
                process.environment = [:]
                process.standardInput = incoming; process.standardOutput = outgoing; process.standardError = FileHandle.nullDevice
                do { try process.run() } catch { continuation.resume(returning: .init(output: "The tool could not start.", failed: true)); return }
                let limit = DispatchWorkItem { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 6, execute: limit)
                // A worker that already ended must not take JARVIS down with a broken pipe.
                fcntl(incoming.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
                try? incoming.fileHandleForWriting.write(contentsOf: job)
                try? incoming.fileHandleForWriting.close()
                let reply = outgoing.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit(); limit.cancel()
                continuation.resume(returning: (try? JSONDecoder().decode(ForgeAnswer.self, from: reply)) ?? .init(output: "The tool took too long or crashed.", failed: true))
            }
        }
    }
}
