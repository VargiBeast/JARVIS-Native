import SwiftUI
import JARVISCore

struct SoundSettingsView: View {
    @ObservedObject var sounds: Soundscape

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Interface audio", isOn: $sounds.preferences.enabled)
            volume("Master", value: $sounds.preferences.masterVolume)
            Group {
                Toggle("Cinematic startup soundtrack", isOn: $sounds.preferences.startupEnabled)
                volume("Startup", value: $sounds.preferences.startupVolume)
                Toggle("Clicks and interface feedback", isOn: $sounds.preferences.effectsEnabled)
                volume("Effects", value: $sounds.preferences.effectsVolume)
                Toggle("Idle ambient music", isOn: $sounds.preferences.ambienceEnabled)
                volume("Ambient music", value: $sounds.preferences.ambienceVolume)
                HStack {
                    Button("Startup", systemImage: "play.circle") { sounds.audition("startup") }
                    Button("Ambient", systemImage: "music.note") { sounds.audition("ambient") }
                    Button("Feedback", systemImage: "speaker.wave.2") { sounds.audition("complete") }
                    Button("Stop", systemImage: "stop.circle") { sounds.stopPreview() }
                }.buttonStyle(.bordered).controlSize(.small)
            }.disabled(!sounds.preferences.enabled)
            Text(sounds.assetStatus)
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Text("Original, offline soundscape. Music fades when JARVIS is working or in the background. Audio is paused during speech, continuous listening, phone calls and double-clap monitoring, to avoid microphone feedback.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onDisappear { sounds.stopPreview() }
    }
    private func volume(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title).frame(width: 105, alignment: .leading)
            Slider(value: value, in: 0...1)
                .accessibilityLabel(title + " volume")
            Text("\(Int(value.wrappedValue * 100))%")
                .font(.caption.monospacedDigit()).frame(width: 39, alignment: .trailing)
        }
    }
}
