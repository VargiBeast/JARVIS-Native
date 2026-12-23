import AppKit
import AVFoundation
import SwiftUI
import JARVISCore

/// Keep the native particle sequence for machines without the movie resource.
struct AuroraLaunch: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    let url: URL
    let target: CGRect?
    @Binding var coreReady: Bool
    let finish: () -> Void
    @AppStorage("jarvis.space3d") private var space3D = true
    @State private var player: AVPlayer?
    @State private var docking = false
    @State private var revealing = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black
            if let player {
                GeometryReader { geometry in
                    let size = geometry.size
                    let pose = AuroraDock.pose(viewport: size, target: target,
                                               shellShare: space3D ? SpaceModel.shell : 0.62)
                    MovieSurface(player: player)
                        .frame(width: size.width, height: size.height)
                        .scaleEffect(docking ? pose.scale : 1)
                        .offset(x: docking ? pose.offset.width : 0,
                                y: docking ? pose.offset.height : 0)
                }
            }
            Button {
                player?.pause()
                finish()
            } label: {
                Label("Skip", systemImage: "forward.end")
                    .font(.caption.monospaced())
                    .foregroundStyle(.white.opacity(0.8))
                    .padding(24)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Skip intro")
        }
        .opacity(revealing ? 0 : 1)
        .task { await play() }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }

    @MainActor private func play() async {
        let movie = AVPlayer(url: url)
        movie.isMuted = true
        movie.actionAtItemEnd = .pause
        player = movie
        runtime.refreshSoundscape()
        runtime.sounds.attachMovie(movie)
        defer {
            movie.pause()
            runtime.sounds.detachMovie(movie)
        }
        movie.play()
        // AVFoundation owns presentation and A/V sync. Only sample its clock
        // for the final dissolve and to avoid waiting forever on a failed decoder.
        var last = 0.0
        var progress = ContinuousClock.now
        while !Task.isCancelled {
            let time = movie.currentTime().seconds
            if time > last {
                last = time
                runtime.space.movieEpoch = ProcessInfo.processInfo.systemUptime - time
                progress = .now
            }
            if movie.currentItem?.status == .failed || progress.duration(to: .now) > .seconds(3) {
                break
            }
            // Warm the live mesh before any part of the deck becomes visible.
            if time >= 12.4 && !coreReady { coreReady = true }
            if time >= 13.26 && !docking {
                withAnimation(.easeInOut(duration: max(0, 14.20 - time))) { docking = true }
            }
            if time >= 14.00 && !revealing {
                withAnimation(.easeInOut(duration: max(0, 14.78 - time))) { revealing = true }
            }
            if time >= 14.80 { break }
            do { try await Task.sleep(for: .milliseconds(25)) } catch { return }
        }
        if !Task.isCancelled { finish() }
    }
}

private struct MovieSurface: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> MovieView {
        let view = MovieView(frame: .zero)
        view.movie.player = player
        return view
    }

    func updateNSView(_ view: MovieView, context: Context) {
        if view.movie.player !== player { view.movie.player = player }
    }

    final class MovieView: NSView {
        let movie = AVPlayerLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.masksToBounds = true
            movie.videoGravity = .resizeAspect
            layer?.addSublayer(movie)
        }

        required init?(coder: NSCoder) { return nil }

        override func layout() {
            super.layout()
            // Only crop the peripheral star field, keeping the central square safe.
            let height = min(bounds.width, bounds.height)
            let width = height * 16 / 9
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            movie.frame = CGRect(x: bounds.midX - width/2, y: bounds.midY - height/2,
                                 width: width, height: height)
            CATransaction.commit()
        }
    }
}
