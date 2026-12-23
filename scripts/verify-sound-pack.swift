import Foundation
import AVFoundation

/// Run the SAME lookup as the application, and decode PCM using AVFoundation.
@main
struct VerifySoundPack {
    static func main() throws {
        let app = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        guard let movie = InterfaceSoundAssets.aurora("mp4", appURL: app, resourceURL: nil, executableURL: nil),
              let score = InterfaceSoundAssets.aurora("mp3", appURL: app, resourceURL: nil, executableURL: nil) else {
            fatalError("Missing Aurora movie or score in the packaged app")
        }
        let asset = AVURLAsset(url: movie)
        let preview = try AVAudioPlayer(contentsOf: score)
        guard let video = asset.tracks(withMediaType: .video).first,
              video.naturalSize == CGSize(width: 3840, height: 2160),
              abs(video.nominalFrameRate - 120) < 0.01,
              !asset.tracks(withMediaType: .audio).isEmpty,
              abs(asset.duration.seconds - 14.817) < 0.05,
              abs(preview.duration - asset.duration.seconds) < 0.1 else {
            fatalError("Invalid Aurora 4K120 master or soundtrack")
        }
        print("Verified Aurora 3840 × 2160, 120 fps and matching preview")
        for name in InterfaceSoundAssets.names {
            guard let url = InterfaceSoundAssets.locate(name, appURL: app, resourceURL: nil,
                executableURL: app.appendingPathComponent("Contents/MacOS/JARVIS")) else {
                fatalError("App playback resolver cannot locate \(name)")
            }
            let file = try AVAudioFile(forReading: url)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 4096) else {
                fatalError("Audio decoder buffer allocation failed")
            }
            try file.read(into: buffer)
            guard file.fileFormat.sampleRate == 48000, file.fileFormat.channelCount == 2,
                  file.length > 0, buffer.frameLength > 0 else { fatalError("Invalid master: \(name)") }
            // AVAudioPlayer is the playback class used in JARVIS. A headless CI
            // host is not an acoustic speaker test; decoding/duration must work.
            let player = try AVAudioPlayer(contentsOf: url)
            guard player.duration > 0, player.numberOfChannels == 2 else { fatalError("Player cannot open \(name)") }
            print("App resolver + AVFoundation player verified: \(name), \(player.duration)s")
        }
    }
}
