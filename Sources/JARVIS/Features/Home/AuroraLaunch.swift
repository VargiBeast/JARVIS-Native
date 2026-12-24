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
    @Binding var chrome: Bool
    let finish: () -> Void
    @AppStorage("jarvis.space3d") private var space3D = true
    @State private var player: AVPlayer?
    @State private var docking = false
    @State private var revealing = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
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
        .allowsHitTesting(!revealing)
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
        if space3D { chrome = false; runtime.space.beginIntro() }
        // AVFoundation owns presentation and A/V sync. Only sample its clock
        // for the final dissolve and to avoid waiting forever on a failed decoder.
        var last = 0.0
        var progress = ContinuousClock.now
        while !Task.isCancelled {
            let time = movie.currentTime().seconds
            if time > last {
                last = time
                if time <= SpaceIntro.fadeStart + SpaceIntro.fadeLength { runtime.space.movieEpoch = ProcessInfo.processInfo.systemUptime - time }
                progress = .now
            }
            // A cold start, such as right after login, can take a while to load the first frame.
            let patience: Duration = last > 0 ? .seconds(3) : .seconds(8)
            if movie.currentItem?.status == .failed || progress.duration(to: .now) > patience {
                trace("stopped", movie, time)
                break
            }
            // Warm the live core before any part of it becomes visible.
            if time >= (space3D ? 11 : 12.4) && !coreReady { coreReady = true }
            if space3D {
                // Nothing in the movie moves or shrinks here. The live core lies on top of the filmed one,
                // the movie fades, and the interface grows out of the core.
                if time >= SpaceIntro.fadeStart && !revealing {
                    withAnimation(.linear(duration: SpaceIntro.fadeLength)) { revealing = true }
                }
                if time >= SpaceIntro.chrome && !chrome {
                    withAnimation(.easeOut(duration: 1.1)) { chrome = true }
                }
            } else {
                if time >= 13.26 && !docking {
                    withAnimation(.easeInOut(duration: max(0, 14.20 - time))) { docking = true }
                }
                if time >= 14.00 && !revealing {
                    withAnimation(.easeInOut(duration: max(0, 14.78 - time))) { revealing = true }
                }
            }
            if time >= 14.80 { trace("complete", movie, time); break }
            do { try await Task.sleep(for: .milliseconds(25)) } catch { return }
        }
        if !Task.isCancelled { finish() }
    }
}

/// Only for the screen check, which starts the app with this flag.
@MainActor private func trace(_ event: String, _ movie: AVPlayer, _ time: Double) {
    guard UserDefaults.standard.bool(forKey: "jarvis.start.trace") else { return }
    let item = movie.currentItem
    let line = "startup movie \(event) at \(String(format: "%.2f", time)) s, status \(item?.status.rawValue ?? -1), \(item?.error?.localizedDescription ?? "no error")\n"
    FileHandle.standardError.write(Data(line.utf8))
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
