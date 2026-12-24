// Reads the text in a picture of the screen and where it stands, so a check without eyes can still find cut-off or missing parts.
import AppKit
import Vision

let path = CommandLine.arguments[1]
guard let image = NSImage(contentsOfFile: path), let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("unreadable picture"); exit(1) }
print("picture \(picture.width)x\(picture.height)")
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false
try VNImageRequestHandler(cgImage: picture).perform([request])
for line in request.results ?? [] {
    guard let text = line.topCandidates(1).first else { continue }
    let box = line.boundingBox
    print(String(format: "%5d %5d %5d  %@", Int(box.minX * Double(picture.width)), Int((1 - box.maxY) * Double(picture.height)), Int(box.maxX * Double(picture.width)), text.string))
}
