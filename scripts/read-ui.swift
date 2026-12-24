// Reads the text in a picture of the screen and where it stands, so a check without eyes can still find cut-off or missing parts.
import AppKit
import Vision

let path = CommandLine.arguments[1]
guard let image = NSImage(contentsOfFile: path), let picture = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("unreadable picture"); exit(1) }
print("picture \(picture.width)x\(picture.height)")
if CommandLine.arguments.contains("light") {
    // How bright each part of the screen is, for finding out why text went missing.
    let small = CGContext(data: nil, width: 32, height: 18, bitsPerComponent: 8, bytesPerRow: 128, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    small.interpolationQuality = .high
    small.draw(picture, in: CGRect(x: 0, y: 0, width: 32, height: 18))
    let bytes = small.data!.assumingMemoryBound(to: UInt8.self)
    for row in 0..<18 { print((0..<32).map { x in let i = row * 128 + x * 4; return String(format: "%3d", (Int(bytes[i]) + Int(bytes[i + 1]) + Int(bytes[i + 2])) / 3) }.joined(separator: " ")) }
    exit(0)
}
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false
try VNImageRequestHandler(cgImage: picture).perform([request])
for line in request.results ?? [] {
    guard let text = line.topCandidates(1).first else { continue }
    let box = line.boundingBox
    print(String(format: "%5d %5d %5d  %@", Int(box.minX * Double(picture.width)), Int((1 - box.maxY) * Double(picture.height)), Int(box.maxX * Double(picture.width)), text.string))
}
