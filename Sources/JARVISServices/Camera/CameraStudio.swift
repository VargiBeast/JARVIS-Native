import Combine
import Foundation
import JARVISCore

public enum DrawingStyle: String, CaseIterable, Sendable {
    case pencil = "Pencil sketch"
    case graphite = "Graphite drawing"
    case realistic = "Realistic illustration"
    case technical = "Technical line drawing"
    case cartoon = "Cartoon"
    case watercolor = "Watercolor"
    case diagram = "Simple diagram"
}

public enum CameraIntent: Equatable, Sendable {
    case question, ocr, draw

    static func classify(_ input: String, hasDrawing: Bool) -> Self {
        let text = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if ["what ", "why ", "where ", "which ", "how many ", "is this ", "does "].contains(where: { text.hasPrefix($0) }) {
            return .question
        }
        let words = Set(text.split { !$0.isLetter }.map(String.init))
        if words.contains("ocr") || text.hasPrefix("read ") || text.contains("read the text") { return .ocr }
        if !words.isDisjoint(with: ["draw", "redraw", "sketch", "illustrate", "paint", "drawing",
                                    "diagram", "cartoon", "graphite", "watercolor", "watercolour", "illustration"])
            || (text.contains("background") && !words.isDisjoint(with: ["without", "remove", "no"]))
            || (hasDrawing && ["make ", "change ", "add ", "remove ", "show me the details",
                               "turn ", "modify ", "zoom ", "use "].contains(where: { text.hasPrefix($0) })) {
            return .draw
        }
        return .question
    }
}

public struct CameraTurn: Identifiable, Sendable {
    public let id = UUID()
    public let question: String
    public let answer: String
    public let generated: Bool
}

public enum CameraPhase: String, Sendable {
    case off = "Off"
    case starting = "Starting camera"
    case live = "Camera active"
    case paused = "Paused"
}

// Keep frame-rate updates out of the conversation, controls and drawing hierarchy.
@MainActor
public final class CameraPreview: ObservableObject {
    @Published public fileprivate(set) var frame: Data?
}

@MainActor
public final class CameraStudio: ObservableObject {
    @Published public private(set) var devices: [CameraDevice] = []
    @Published public private(set) var phase: CameraPhase = .off
    public let livePreview = CameraPreview()
    public var preview: Data? { livePreview.frame }
    @Published public private(set) var still: Data?
    @Published public private(set) var capturedAt: Date?
    @Published public private(set) var drawing: Data?
    @Published public private(set) var turns: [CameraTurn] = []
    @Published public private(set) var busy = false
    @Published public private(set) var problem: String?
    @Published public private(set) var showingLive = false

    private let camera: any CameraSource
    private let analyst: any SceneAnalyzing
    private let reader: any TextReading
    private let generator: any ImageDrawing
    private let imagination = ImaginationEngine()
    private var feed: Task<Void, Never>?
    private var work: Task<Void, Never>?
    private var timer: Task<Void, Never>?
    private var session = UUID()
    private var job = UUID()

    public init(camera: any CameraSource = MacCamera(), analyst: any SceneAnalyzing = OllamaProvider(),
                reader: any TextReading = CameraOCR(), generator: any ImageDrawing = LocalDiffusion()) {
        self.camera = camera
        self.analyst = analyst
        self.reader = reader
        self.generator = generator
    }

    deinit {
        feed?.cancel()
        timer?.cancel()
        work?.cancel()
        camera.stop()
    }

    public func refresh() async {
        devices = await camera.devices()
        problem = devices.isEmpty ? "No camera found. Connect a camera and refresh." : nil
    }

    public func start(_ id: String) {
        guard phase == .off || phase == .paused, !busy else { return }
        guard devices.contains(where: { $0.id == id }) else {
            problem = "Select an available camera."
            return
        }
        phase = .starting
        problem = nil
        session = UUID()
        feed = Task { [weak self, camera, session] in
            do {
                let stream = try await camera.preview(device: id)
                for try await frame in stream {
                    guard let self, self.session == session, !Task.isCancelled else { return }
                    if self.phase == .starting {
                        self.phase = .live
                        self.showingLive = true
                    }
                    self.livePreview.frame = frame
                }
                throw CameraFailure("Camera stream ended.")
            } catch {
                guard let self, self.session == session else { return }
                self.pause()
                self.problem = error.localizedDescription
            }
        }
    }

    public func pause() {
        session = UUID()
        feed?.cancel()
        feed = nil
        camera.stop()
        livePreview.frame = nil
        phase = .paused
        showingLive = false
    }

    public func stop() {
        pause()
        clear()
        phase = .off
    }

    public func clear() {
        cancel()
        still = nil
        capturedAt = nil
        drawing = nil
        turns = []
        showingLive = phase == .live
        problem = nil
    }

    public func selectLive(_ live: Bool) {
        guard !busy, live ? preview != nil : still != nil else { return }
        showingLive = live
    }

    public func capture() {
        guard !busy, phase == .live, let preview else { return }
        clear()
        still = preview
        capturedAt = Date()
        showingLive = false
    }

    /// Only a confirmed answer from this still may cross the Memory Engine boundary.
    public func approvedNote(id: UUID, confirmed: Bool) -> String? {
        guard confirmed else { return nil }
        return turns.first(where: { $0.id == id })?.answer
    }

    public func cancel() {
        job = UUID()
        work?.cancel()
        timer?.cancel()
        work = nil
        timer = nil
        busy = false
    }

    public func submit(_ text: String, route: VisionRoute, intent: CameraIntent? = nil) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !question.isEmpty, phase != .starting else { return }
        if showingLive { capture() }
        guard let still else { problem = "Start the camera and capture a subject first."; return }
        let action = intent ?? CameraIntent.classify(question, hasDrawing: drawing != nil)
        let history = turns.suffix(6).map { "Q: \($0.question)\nA: \($0.answer)" }.joined(separator: "\n")
        let direction = turns.filter(\.generated).suffix(3).map { turn in
            "Request: \(turn.question) — Result: \(turn.answer)"
        }.joined(separator: "\n")
        problem = nil
        busy = true
        job = UUID()
        timer = Task { [weak self, job] in
            try? await Task.sleep(for: .seconds(action == .draw ? 290 : 110))
            guard !Task.isCancelled, let self, self.job == job else { return }
            self.cancel()
            self.problem = "Request timed out. Check the provider and retry."
        }
        let selected: any SceneAnalyzing = route.configuration.usesGemini ? GeminiProvider() : analyst
        work = Task { [weak self, job, selected, generator, imagination, reader, drawing] in
            do {
                let answer: String
                var output: Data?
                switch action {
                case .ocr:
                    answer = try await reader.read(still)
                case .question:
                    answer = try await selected.answer(image: still, question: question, history: history, route: route)
                case .draw:
                    let subject = try await selected.answer(image: still,
                        question: "Briefly describe the subject, shape, colors and details for an artist. Focus: \(question)",
                        history: history, route: route)
                    try Task.checkCancellation()
                    output = try await imagination.illustrate(source: drawing ?? still, instruction: question,
                        description: subject, previous: direction, generator: generator)
                    answer = "Generated from \(drawing == nil ? "the captured still" : "the previous drawing"). \(subject)"
                }
                try Task.checkCancellation()
                guard let self, self.job == job else { return }
                if let output { self.drawing = output }
                self.turns.append(CameraTurn(question: question, answer: answer, generated: output != nil))
                if self.turns.count > 20 { self.turns.removeFirst() }
                self.complete()
            } catch {
                guard let self, self.job == job else { return }
                self.problem = error.localizedDescription
                self.complete()
            }
        }
    }

    private func complete() {
        timer?.cancel()
        timer = nil
        work = nil
        busy = false
    }
}
