import Foundation
import CoreGraphics
import ImageIO
import Testing
@testable import JARVISCore
@testable import JARVISServices

@Test func requestsAreReadBeforeAnyModelSeesThem() throws {
    func draws(_ text: String) -> RequestBrief? { RequestBrief.read(text).flatMap { $0.kind == .draw ? $0 : nil } }
    for (text, subject) in [("draw a dog", "dog"), ("open chrome and draw a dog", "dog"), ("open chrome, find a website to drw and make a dog", "dog"), ("can you draw me a red sports car please", "red sports car"),
                            ("tegn en katt", "katt"), ("kan du tegne et hus med rød dør i chrome", "hus med rød dør"), ("lag et bilde av en båt på havet", "båt på havet"), ("make me a picture of a dragon with green wings", "dragon with green wings"),
                            ("draw a man sitting on a chair in the park", "man sitting on a chair in the park")] {
        #expect(draws(text)?.subject == subject && draws(text)?.alone == true, "\(text): \(String(describing: draws(text)))")
    }
    for text in ["how do i draw a dog", "what can you draw", "draw a conclusion from this", "i want to paint the wall", "dont draw anything", "i love to draw"] { #expect(draws(text) == nil, "\(text)") }
    #expect(draws("draw a dog")?.place == .here && draws("open safari and draw a dog")?.place == .browser("com.apple.Safari"))
    #expect(draws("open chrome, find a website to drw and make a dog")?.place == .site("excalidraw.com") && draws("open chrome, find a website to drw and make a dog")?.browser == "com.google.Chrome")
    #expect(draws("go to canvas.apps.chrome and draw a plane")?.place == .site("canvas.apps.chrome"))
    #expect(draws("draw a logo like youtube.com")?.place == .here)
    #expect(draws("tegn et hus med rød dør")?.colors == ["red"])
    // More than a picture needs a plan.
    #expect(draws("draw a dog and email it to mom")?.alone == false && draws("check my mail and draw a dog")?.alone == false)
    #expect(RequestBrief.read("no make the ears longer", afterDrawing: true)?.kind == .redraw && RequestBrief.read("make it bigger")?.kind != .redraw)
    #expect(RequestBrief.read("add milk to my shopping list", afterDrawing: true)?.kind != .redraw)
    #expect(RequestBrief.read("who won the match yesterday")?.kind == .lookUp && RequestBrief.read("hva koster en iphone nå")?.kind == .lookUp)
    #expect(RequestBrief.read("what's on my calendar today") == nil && RequestBrief.read("why is the sky blue") == nil && RequestBrief.read("write a poem about rain") == nil)
    #expect(RequestBrief.read("åpne notater")?.kind == .open && RequestBrief.read("click the blue button")?.kind == .act)
}

@MainActor private final class Actor {
    var replies: [String], performed: [AgentStep] = [], messages: [AgentMessage] = [], fails: Set<AgentTool> = [], share = true, looks = 0
    init(_ replies: [String]) { self.replies = replies }
    func engine(_ request: String) -> AgentEngine {
        var engine = AgentEngine(decide: { self.messages = $0; return self.replies.count > 1 ? self.replies.removeFirst() : self.replies[0] },
            needsApproval: { AgentGate.needsApproval($0, request: request, screen: nil) },
            perform: { self.performed.append($0); return self.fails.contains($0.tool) ? .init("no", succeeded: false) : .init("ok") }, mayShare: { _ in self.share })
        engine.brief = RequestBrief.read(request)
        engine.look = { self.looks += 1; return "App: Chrome" }
        return engine
    }
    func run(_ request: String) async -> AgentRunState { await engine(request).advance(.init(request: request, prompt: "p")) }
}

@Test @MainActor func aModelCanNotTalkItsWayOutOfTheJob() async {
    // It chats, searches and claims success. Only a drawing counts.
    let lazy = Actor([#"{"mode":"chat","say":""}"#, #"{"mode":"act","say":"","actions":[{"tool":"browser","arguments":{"target":"dog drawing"}}]}"#, #"{"mode":"done","say":"I drew a dog!"}"#,
                      #"{"mode":"act","say":"","actions":[{"tool":"draw","arguments":{"subject":"a dog"}}]}"#, #"{"mode":"done","say":"I drew a dog."}"#])
    let drawn = await lazy.run("open chrome and draw a dog")
    #expect(drawn.status == .done && lazy.performed.map(\.tool) == [.browser, .draw])
    let liar = Actor([#"{"mode":"done","say":"I drew a dog!"}"#])
    let caught = await liar.run("draw a dog")
    #expect(caught.status == .failed && !caught.reply.contains("I drew") && liar.performed.isEmpty)
    let guess = Actor([#"{"mode":"chat","say":""}"#, #"{"mode":"act","say":"","actions":[{"tool":"webRead","arguments":{"target":"match result"}}]}"#, #"{"mode":"done","say":"2-1"}"#])
    #expect(await guess.run("who won the match yesterday").reply == "2-1" && guess.performed.count == 1)
    let quitter = Actor([#"{"mode":"stuck","say":"I can't"}"#, #"{"mode":"act","say":"","actions":[{"tool":"openApp","arguments":{"app":"Notes"}}],"finish":true}"#])
    #expect(await quitter.run("open notes").status == .done)
}

@Test @MainActor func brokenStepsAreSentBackAndTheScreenIsReadByItself() async {
    let vague = Actor([#"{"mode":"act","say":"","actions":[{"tool":"openApp","arguments":{}}]}"#, #"{"mode":"act","say":"Pressed.","actions":[{"tool":"axClick","arguments":{"label":"Next"}}],"finish":true}"#, #"{"mode":"done","say":"It moved on."}"#])
    let result = await vague.run("click next")
    // The empty step never ran, and "finish" had to wait until the screen was seen.
    #expect(vague.performed.map(\.tool) == [.axClick] && vague.looks == 1 && result.reply == "It moved on.")
    #expect(vague.messages.contains { $0.content.contains("screen now: App: Chrome") })
    let failing = Actor([#"{"mode":"act","say":"","actions":[{"tool":"openApp","arguments":{"app":"Nope"}}]}"#, #"{"mode":"done","say":"Opened."}"#])
    failing.fails = [.openApp]
    #expect(await failing.run("open nope").status == .failed)
}

@Test @MainActor func aCloudModelAsksOnceBeforeItSeesTheScreen() async {
    let script = Actor([#"{"mode":"act","say":"","actions":[{"tool":"observe","arguments":{}}]}"#, #"{"mode":"act","say":"","actions":[{"tool":"axClick","arguments":{"label":"Send"}}]}"#, #"{"mode":"done","say":"ok"}"#])
    script.share = false
    var engine = script.engine("press send")
    engine.mayAskForScreen = true
    let waiting = await engine.advance(.init(request: "press send", prompt: "p"))
    #expect(waiting.status == .needsApproval && waiting.asksForScreen == true && script.performed.isEmpty && waiting.stepToken?.isEmpty == false)
    // Yes to the screen is not yes to pressing Send.
    let next = await engine.advance(waiting, approved: true)
    #expect(next.status == .needsApproval && next.asksForScreen != true && script.performed.map(\.tool) == [.observe])
    let done = await engine.advance(next, approved: true)
    #expect(done.status == .done && script.performed.count == 2)
}

@Test func vectorPathsAreReadLikeABrowserDoes() throws {
    func ends(_ d: String) -> [SIMD2<Double>]? { VectorPath.lines(d)?.compactMap(\.points.last) }
    #expect(ends("M10 10L20 30h5v-5z") == [SIMD2(10, 10)] && ends("m10,10 l10-5.5.5") == nil)
    #expect(ends("M0 0 10 10 20 0") == [SIMD2(20, 0)] && ends("M1e1 10l5 0m5 5l1 1") == [SIMD2(15, 10), SIMD2(21, 16)])
    #expect(ends("hello") == nil && ends("L 5 5") == nil && ends("M 5") == nil && ends("M0 0 L 1 1 <script>") == nil)
    // Two half circles, with the flags written together.
    let circle = try #require(VectorPath.lines("M100 50a50 50 0 01-100 0a50 50 0 01100 0z")?.first)
    #expect(circle.closed && circle.points.allSatisfy { abs(hypot($0.x - 50, $0.y - 50) - 50) < 0.01 } && abs(circle.length - 314) < 3)
    let curve = try #require(VectorPath.lines("M0 0C0 100 100 100 100 0S200-100 200 0")?.first)
    #expect(curve.points.contains { abs($0.x - 50) < 0.01 && abs($0.y - 75) < 0.01 } && curve.points.contains { abs($0.x - 150) < 0.01 && abs($0.y + 75) < 0.01 })
    #expect(VectorPath.lines("M0 0Q50 100 100 0T200 0")?.first?.points.contains { abs($0.x - 150) < 0.01 && abs($0.y + 50) < 0.01 } == true)
}

private func house(_ extra: String = "") -> String {
    ##"{"background":"#cfe8ff","shapes":[{"part":"grass","d":"M0 450L600 450L600 600L0 600Z","fill":"#6fbf5f","fill2":"#3d8a3a","stroke":"none","width":0},{"part":"wall","d":"M150 300L450 300L450 500L150 500Z","fill":"#f2dcb3","stroke":"#b08a4a","width":4},{"part":"roof","d":"M120 300L300 140L480 300Z","fill":"red","stroke":"#7a1010","width":4},{"part":"broken","d":"M1 1 <b>","fill":"#000000","stroke":"none","width":1}\##(extra)]}"##
}

@Test func picturesAreCheckedAndRepairedInCode() throws {
    let picture = try #require(Picture.decode("Here you go: " + house()))
    #expect(picture.shapes.count == 3 && picture.shapes[2].fill == "#e03131" && picture.background == "#cfe8ff")
    let faults = picture.problems(colors: ["red", "blue"])
    #expect(faults.contains { $0.contains("only 3 shapes") } && faults.contains { $0.contains("blue") && !$0.contains("red") })
    #expect(Picture(shapes: [.init(part: "dot", d: "M10 10L20 20L10 20Z", fill: "#112233")]).problems().contains { $0.contains("Make the subject large") })
    let page = picture.page
    #expect(page.contains("linearGradient") && !page.contains("<b>") && !page.contains("grass") && page.contains("default-src 'none'"))
    let names = ["#e03131": "red", "#1971c2": "blue", "#2f9e44": "green", "#ffd43b": "yellow", "#f76707": "orange", "#8b5a2b": "brown", "#7048e8": "purple", "#ffffff": "white", "#101010": "black", "#868e96": "gray"]
    for (hex, name) in names { #expect(Picture.family(hex) == name, "\(hex) \(Picture.family(hex) ?? "-")") }
}

@Test func thePictureJARVISLooksAtIsTheOneItPlanned() throws {
    let picture = try #require(Picture.decode(house())), png = try #require(PictureRenderer.png(picture, side: 300))
    let source = try #require(CGImageSourceCreateWithData(png as CFData, nil)), image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    var bytes = [UInt8](repeating: 0, count: 300 * 300 * 4)
    let context = try #require(CGContext(data: &bytes, width: 300, height: 300, bitsPerComponent: 8, bytesPerRow: 1200, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: 300, height: 300))
    func color(_ x: Int, _ y: Int) -> [Int] { let i = (y * 300 + x) * 4; return (0..<3).map { Int(bytes[i + $0]) } }
    let sky = color(20, 20), roof = color(150, 110), grass = color(20, 290), wall = color(150, 200)
    #expect(sky[2] > 240 && sky[0] < 220, "\(sky)")
    #expect(roof[0] > 200 && roof[1] < 80, "\(roof)")
    #expect(grass[1] > grass[0] + 40 && grass[1] < 170, "\(grass)")
    #expect(wall[0] > 230 && wall[2] < 200, "\(wall)")
}

@Test @MainActor func theArtistFixesWhatIsWrongAndSaysWhatItSaw() async throws {
    let window = (0..<12).map { ##",{"part":"window \##($0)","d":"M\##(170 + $0 * 20) 340L\##(182 + $0 * 20) 340L\##(182 + $0 * 20) 380L\##(170 + $0 * 20) 380Z","fill":"#3b6ea5","stroke":"none","width":0}"## }.joined()
    var asked: [String] = [], looked = 0, answers = [house(), house(window), house(window)], verdicts = [#"{"seen":"a barn","matches":false,"fixes":"add a door"}"#, #"{"seen":"a house","matches":true,"fixes":""}"#]
    let artist = DrawingArtist(canLook: true) { _, text, schema, image, _ in
        if schema == DrawingPrompt.reviewSchema { looked += 1; #expect(image != nil); return verdicts.removeFirst() }
        asked.append(text); return answers.removeFirst()
    }
    let result = try await artist.draw(.init(subject: "a house")) { _ in }
    // Too few shapes was measured, "a barn" was seen, then it was right.
    #expect(asked.count == 3 && asked[1].contains("only 3 shapes") && asked[2].contains("a barn") && looked == 2)
    #expect(result.confirmed && result.seen == "a house" && result.picture.shapes.count == 15)
    var none = 0
    let blind = DrawingArtist(canLook: false) { _, _, _, _, _ in none += 1; return "sorry" }
    await #expect(throws: (any Error).self) { try await blind.draw(.init(subject: "a cat")) { _ in } }
    #expect(none == 3)
}

@Test func geminiGetsAStrictShapeAndAFallback() throws {
    let schema = try JSONSerialization.jsonObject(with: Data(AgentSchema.decision.utf8)) as? [String: Any]
    #expect((schema?["required"] as? [String]) == ["mode", "say"])
    for text in [DrawingPrompt.schema, DrawingPrompt.reviewSchema] { #expect((try? JSONSerialization.jsonObject(with: Data(text.utf8))) != nil) }
    let request = ModelRequest(configuration: .geminiStrong, messages: [.init(role: .user, content: "say \"responseJsonSchema\":\"JARVIS_SCHEMA_SLOT\"")], options: .init(temperature: 0.2, numPredict: 100, numContext: 100), outputFormat: .json, system: "rules", schema: AgentSchema.decision)
    let body = try GeminiProvider.body(request, model: .geminiStrong, schema: true), object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    let generation = try #require(object["generationConfig"] as? [String: Any])
    #expect((generation["responseJsonSchema"] as? [String: Any])?["type"] as? String == "object" && object["systemInstruction"] != nil)
    // The strong model refuses the lowest level.
    #expect((generation["thinkingConfig"] as? [String: String]) == ["thinkingLevel": "LOW"] && (generation["maxOutputTokens"] as? Int ?? 0) >= 2000)
    #expect(String(decoding: body, as: UTF8.self).range(of: "\"mode\"")!.lowerBound < String(decoding: body, as: UTF8.self).range(of: "\"finish\"")!.lowerBound)
    let plain = try JSONSerialization.jsonObject(with: GeminiProvider.body(request, model: .gemini, schema: false)) as? [String: Any]
    #expect((plain?["generationConfig"] as? [String: Any])?["responseJsonSchema"] == nil)
    #expect(GeminiProvider.next(after: 400, model: .geminiStrong, schema: true)?.1 == false && GeminiProvider.next(after: 429, model: .geminiStrong, schema: true)?.0 == .gemini)
    #expect(GeminiProvider.next(after: 429, model: .gemini, schema: true) == nil && GeminiProvider.next(after: 400, model: .gemini, schema: false) == nil)
    #expect(GeminiStrength.automatic.configuration(hard: false) == .gemini && GeminiStrength.automatic.configuration(hard: true) == .geminiStrong && GeminiStrength.light.configuration(hard: true) == .gemini)
}

@Test func ordinarySearchesAreNotHeldBack() {
    func leaks(_ target: String, _ request: String) -> Bool { AgentGate.mayLeak(.init(tool: .browser, arguments: ["target": target]), request: request, readPersonal: true) }
    #expect(!leaks("https://www.youtube.com/results?search_query=funny+dogs", "open youtube and search funny dogs"))
    #expect(leaks("https://www.youtube.com/results?search_query=meeting+with+anna", "open youtube and search funny dogs"))
}
