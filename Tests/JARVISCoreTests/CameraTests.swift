import AppKit
import AVFoundation
import Foundation
import Testing
import JARVISCore
@testable import JARVISServices

private struct FixtureCamera: CameraSource {
    let available: Bool
    let feed = AsyncThrowingStream<Data, Error>.makeStream()
    init(available: Bool = true) { self.available = available }
    func devices() async -> [CameraDevice] {
        available ? [CameraDevice(id: "usb", name: "USB")] : []
    }
    @MainActor func preview(device: String) async throws -> AsyncThrowingStream<Data, Error> {
        guard device == "usb" else { throw CameraFailure("wrong input") }
        return feed.stream
    }
    func stop() { feed.continuation.finish() }
}

private actor FixtureVision: SceneAnalyzing, ImageDrawing {
    var received: [Data] = []
    var histories: [String] = []
    var references: [Data] = []
    var prompts: [String] = []
    var fail = false
    var hold = false
    func failNext() { fail = true }
    func delayNext() { hold = true }

    func answer(image: Data, question: String, history: String, route: VisionRoute) async throws -> String {
        received.append(image)
        histories.append(history)
        if fail { fail = false; throw CameraFailure("offline") }
        if hold {
            hold = false
            try? await Task.sleep(for: .seconds(5))
        }
        return history.isEmpty ? "An apple" : "Uncertain variety"
    }

    func render(source: Data, prompt: String) async throws -> Data {
        references.append(source)
        prompts.append(prompt)
        return Data([UInt8(references.count + 10)])
    }
}

private struct FixtureOCR: TextReading {
    func read(_ image: Data) async throws -> String { "Label \(image.count)" }
}

@MainActor private func eventually(_ condition: () -> Bool) async throws {
    for _ in 0..<200 {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(10))
    }
    throw CameraFailure("Timed out waiting for test state")
}

private let route = VisionRoute(ModelConfiguration())

@MainActor private func started(_ camera: FixtureCamera, _ model: FixtureVision) async throws -> CameraStudio {
    let studio = CameraStudio(camera: camera, analyst: model, reader: FixtureOCR(), generator: model)
    await studio.refresh()
    #expect(studio.phase == .off)
    #expect(studio.preview == nil)
    studio.start("usb")
    camera.feed.continuation.yield(Data([1]))
    try await eventually { studio.phase == .live }
    #expect(studio.still == nil)
    return studio
}

@Test func cameraAuthorizationOnlyPromptsWhenUndetermined() async throws {
    try await MacCamera.authorize(.authorized) { Issue.record("Unexpected permission request"); return false }
    try await MacCamera.authorize(.notDetermined) { true }
    for status in [AVAuthorizationStatus.denied, .restricted, .notDetermined] {
        do {
            try await MacCamera.authorize(status) {
                #expect(status == .notDetermined)
                return false
            }
            Issue.record("Expected camera permission denial")
        } catch is CameraFailure {}
    }
}

@Test @MainActor func cameraUnavailableAndDisconnected() async throws {
    let empty = CameraStudio(camera: FixtureCamera(available: false))
    await empty.refresh()
    empty.start("missing")
    #expect(empty.problem != nil)
    #expect(empty.phase == .off)
    let source = FixtureCamera()
    let studio = try await started(source, FixtureVision())
    source.feed.continuation.finish(throwing: CameraFailure("unplugged"))
    try await eventually { studio.phase == .paused }
    #expect(studio.problem == "unplugged")
    #expect(studio.preview == nil)
}

@Test @MainActor func cameraFollowUpKeepsFrozenEvidenceAndRequiresApproval() async throws {
    let source = FixtureCamera()
    let model = FixtureVision()
    let studio = try await started(source, model)
    studio.submit("What is this?", route: route)
    try await eventually { !studio.busy }
    let turn = try #require(studio.turns.first)
    #expect(turn.answer == "An apple")
    #expect(studio.approvedNote(id: turn.id, confirmed: false) == nil)
    #expect(studio.approvedNote(id: turn.id, confirmed: true) == turn.answer)
    source.feed.continuation.yield(Data([2]))
    try await eventually { studio.preview == Data([2]) }
    studio.submit("What kind?", route: route)
    try await eventually { !studio.busy }
    #expect(studio.turns.last?.answer == "Uncertain variety")
    #expect(await model.received == [Data([1]), Data([1])])
    let histories = await model.histories
    #expect(histories.last?.contains("An apple") == true)
    #expect(OllamaProvider.cameraPolicy.contains("Admit uncertainty"))
    studio.selectLive(true)
    studio.submit("Compare both", route: route)
    try await eventually { !studio.busy }
    #expect(studio.still == Data([2]))
    #expect(studio.turns.count == 1)
    #expect(await model.histories.last == "")
    #expect(studio.approvedNote(id: turn.id, confirmed: true) == nil)
    studio.pause()
    #expect(studio.preview == nil)
    #expect(studio.still == Data([2]))
    studio.stop()
    #expect(studio.turns.isEmpty && studio.still == nil && studio.capturedAt == nil)
}

@Test @MainActor func cameraOCRNeverCallsVisionProvider() async throws {
    let model = FixtureVision()
    let studio = try await started(FixtureCamera(), model)
    studio.capture()
    studio.pause()
    studio.submit("Read the text", route: route)
    try await eventually { !studio.busy }
    #expect(studio.turns.last?.answer == "Label 1")
    #expect(await model.received.isEmpty)
    studio.stop()
}

@Test @MainActor func cameraDrawsAndRevisesImage() async throws {
    let model = FixtureVision()
    let studio = try await started(FixtureCamera(), model)
    for style in DrawingStyle.allCases {
        #expect(CameraIntent.classify("Make it a \(style.rawValue)", hasDrawing: false) == .draw)
    }
    studio.submit("Draw this apple", route: route)
    try await eventually { !studio.busy }
    #expect(studio.drawing == Data([11]))
    studio.submit("Make it look like a pencil sketch", route: route)
    try await eventually { !studio.busy }
    #expect(studio.drawing == Data([12]))
    #expect(studio.still == Data([1]))
    #expect(await model.references == [Data([1]), Data([11])])
    let prompts = await model.prompts
    #expect(prompts.last?.contains("An apple") == true)
    #expect(prompts.last?.contains("pencil sketch") == true)
    studio.stop()
    #expect(studio.drawing == nil)
}

@Test @MainActor func cameraFailureRetryAndLateCompletion() async throws {
    let model = FixtureVision()
    let source = FixtureCamera()
    let studio = try await started(source, model)
    await model.failNext()
    studio.submit("Identify", route: route)
    try await eventually { !studio.busy }
    #expect(studio.problem == "offline")
    #expect(studio.turns.isEmpty)
    studio.submit("Retry", route: route)
    try await eventually { !studio.busy }
    #expect(studio.problem == nil)
    #expect(studio.turns.count == 1)
    await model.delayNext()
    studio.submit("Draw this", route: route)
    for _ in 0..<100 {
        let count = await model.received.count
        if count == 3 { break }
        try await Task.sleep(for: .milliseconds(5))
    }
    #expect(await model.received.count == 3)
    studio.stop()
    source.feed.continuation.yield(Data([3]))
    try await Task.sleep(for: .milliseconds(25))
    #expect(studio.phase == .off && studio.preview == nil && studio.drawing == nil)
    #expect(studio.turns.isEmpty && !studio.busy)
    #expect(await model.references.isEmpty)
}

@Test func cameraRejectsUnapprovedServersAndInvalidImages() throws {
    let remote = ModelConfiguration(host: "https://example.org")
    #expect(throws: CameraFailure.self) { try VisionRoute(remote).endpoint() }
    #expect(throws: CameraFailure.self) {
        try VisionRoute(ModelConfiguration(host: "http://example.org"), allowRemote: true).endpoint()
    }
    #expect(throws: CameraFailure.self) { try VisionRoute(ModelConfiguration(model: "test:cloud")).endpoint() }
    #expect(try VisionRoute(remote, allowRemote: true).endpoint().host == "example.org")
    #expect(throws: CameraFailure.self) { try LocalDiffusion.dimensions(Data([0])) }
}

@MainActor private func labelFixture() throws -> Data {
    let image = NSImage(size: NSSize(width: 800, height: 300))
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 800, height: 300).fill()
    ("APPLE 123" as NSString).draw(at: NSPoint(x: 90, y: 100), withAttributes: [
        .font: NSFont.boldSystemFont(ofSize: 90), .foregroundColor: NSColor.black
    ])
    image.unlockFocus()
    let tiff = try #require(image.tiffRepresentation)
    return try #require(NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]))
}

@Test @MainActor func cameraAppleVisionRecognizesRealText() async throws {
    let text = try await CameraOCR().read(labelFixture())
    #expect(text.uppercased().contains("APPLE"))
    #expect(text.contains("123"))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["JARVIS_CAMERA_PROVIDERS"] == "1"))
@MainActor func cameraLocalProvidersWithSyntheticImage() async throws {
    let png = try labelFixture()
    let model = ProcessInfo.processInfo.environment["JARVIS_CAMERA_MODEL"] ?? "gemma3:4b"
    let description = try await OllamaProvider().answer(image: png, question: "Read the printed word.",
        history: "", route: VisionRoute(ModelConfiguration(model: model)))
    #expect(description.uppercased().contains("APPLE"))
    let generated = try await LocalDiffusion().render(source: png, prompt: "Pencil sketch of an apple label")
    #expect(generated != png)
    #expect(NSImage(data: generated) != nil)
}

@Test @MainActor func cameraStopDuringStartupCannotPublishLateFrame() async throws {
    let source = FixtureCamera()
    let studio = CameraStudio(camera: source)
    await studio.refresh()
    studio.start("usb")
    #expect(studio.phase == .starting)
    studio.stop()
    source.feed.continuation.yield(Data([9]))
    try await Task.sleep(for: .milliseconds(20))
    #expect(studio.phase == .off)
    #expect(studio.preview == nil && studio.still == nil && studio.problem == nil)
}

@Test func cameraIntentDistinguishesDescriptionsFromEdits() {
    #expect(CameraIntent.classify("What color is the drawing?", hasDrawing: true) == .question)
    #expect(CameraIntent.classify("Draw only the object, without the background.", hasDrawing: false) == .draw)
    #expect(CameraIntent.classify("Show me the details.", hasDrawing: true) == .draw)
    #expect(CameraIntent.classify("Compare the two objects", hasDrawing: false) == .question)
}
