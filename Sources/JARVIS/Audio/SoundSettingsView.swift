import SwiftUI
import AppKit
import JARVISCore

struct SoundSettingsView: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @ObservedObject var sounds: Soundscape
    @State private var selectedSound = "startup"

    private let samples = ["startup", "ambient"] + InterfaceSoundCue.allCases.map(\.rawValue)

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: $sounds.preferences.enabled) {
                Label("Interface audio", systemImage: "speaker.wave.2.fill").font(.headline)
            }
            volume("Master volume", value: $sounds.preferences.masterVolume)
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Startup score", isOn: $sounds.preferences.startupEnabled)
                volume("Startup", value: $sounds.preferences.startupVolume)
                Toggle("Interface feedback", isOn: $sounds.preferences.effectsEnabled)
                volume("Effects", value: $sounds.preferences.effectsVolume)
                Toggle("Idle ambient score", isOn: $sounds.preferences.ambienceEnabled)
                volume("Ambient", value: $sounds.preferences.ambienceVolume)
            }.disabled(!sounds.preferences.enabled)
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Label("Listen & test output", systemImage: "headphones").font(.headline)
                Picker("Sound", selection: $selectedSound) {
                    ForEach(samples, id: \.self) { name in Text(name.capitalized).tag(name) }
                }
                HStack {
                    Button("Play preview", systemImage: "play.fill") {
                        runtime.refreshSoundscape()
                        sounds.audition(selectedSound)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!sounds.preferences.enabled)
                    Button("Stop", systemImage: "stop.fill") { sounds.stopPreview() }
                        .disabled(sounds.activePreview == nil)
                    Spacer()
                    Button("Reset levels") {
                        let defaults = InterfaceSoundPreferences()
                        var p = sounds.preferences
                        p.masterVolume = defaults.masterVolume
                        p.startupVolume = defaults.startupVolume
                        p.effectsVolume = defaults.effectsVolume
                        p.ambienceVolume = defaults.ambienceVolume
                        sounds.preferences = p
                    }
                }
                if let active = sounds.activePreview {
                    Label("Preview: " + active.capitalized, systemImage: "waveform")
                        .foregroundStyle(.cyan)
                }
                Text(sounds.playbackStatus).font(.callout).textSelection(.enabled)
                if let reason = sounds.previewBlockedReason {
                    Text(reason).font(.caption).foregroundStyle(.orange)
                }
                HStack {
                    Text(sounds.assetStatus).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                    Button("Verify files") { sounds.verifyAssets() }.controlSize(.small)
                }
                Button("Open macOS Sound settings", systemImage: "speaker.wave.2") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }.buttonStyle(.link)
                Text("If the preview says Playing but you hear nothing, check the selected output device and system volume. Sound pauses for live mic, speech, calls and double-clap monitoring.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { runtime.refreshSoundscape(); sounds.verifyAssets() }
        .onDisappear { sounds.stopPreview() }
    }
    private func volume(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title).frame(width: 105, alignment: .leading)
            Slider(value: value, in: 0...1).accessibilityLabel(title + " volume")
            Text("\(Int(value.wrappedValue * 100))%")
                .font(.caption.monospacedDigit()).frame(width: 39, alignment: .trailing)
        }
    }
}
