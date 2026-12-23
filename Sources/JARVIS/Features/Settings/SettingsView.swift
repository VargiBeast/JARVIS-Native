import SwiftUI
import JARVISCore
import JARVISServices

struct SettingsView: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @AppStorage("jarvis.cinematicStartup") private var cinematicStartup = true
    @AppStorage("jarvis.particleQuality") private var particleQuality = LaunchParticleQuality.adaptive
    @AppStorage("jarvis.particleTrails") private var particleTrails = true
    @State private var host = "http://localhost:11434"
    @State private var model = "qwen3.5:9b"
    @State private var geminiKey = ""
    @State private var geminiKeyStatus: String?
    @State private var isApplying = false
    @State private var isWarming = false
    @State private var fishVoiceID = JARVISVoiceIDs.fishPrimary
    @State private var fishAPIKeyDraft = ""
    @State private var keySaveMessage: String?
    @State private var confirmRemoval = false
    @State private var diagnostics = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Settings").font(.title2.weight(.semibold))
                if let issue = runtime.preferenceSaveError {
                    Label(issue, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                } else {
                    Text("Preferences save automatically on this Mac. Apply provider changes and save API keys explicitly.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                sectionHeader("SOFTWARE UPDATE")
                GlassPanel(cornerRadius: 16, padding: 18, glowIntensity: 0.5) {
                    SoftwareUpdatePanel(updater: runtime.updater)
                }
                sectionHeader("PHONE CALLING")
                GlassPanel(cornerRadius: 16, padding: 18, glowIntensity: 0.5) {
                    VStack(alignment: .leading, spacing: 18) {
                        PhoneCallingPanel(workspace: runtime.workspace, bridge: runtime.sipPhone)
                    }
                }
                sectionHeader("SOUND")
                GlassPanel(cornerRadius: 16, padding: 18, glowIntensity: 0.5) {
                    SoundSettingsView(sounds: runtime.sounds)
                }
                sectionHeader("INTERFACE")
                GlassPanel(cornerRadius: 16, padding: 18, glowIntensity: 0.5) {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("Cinematic startup", isOn: $cinematicStartup)
                        Picker("Particle quality", selection: $particleQuality) {
                            ForEach(LaunchParticleQuality.allCases) { Text($0.displayName).tag($0) }
                        }
                        Toggle("Particle motion trails", isOn: $particleTrails)
                        Text("Adaptive targets display refresh; Ultra begins with more particles. Reduce Motion always skips the intro.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text("Ambient & connected ecosystem").font(.title2.weight(.semibold))
                AmbientSettings()
                Divider()
                sectionHeader("AI PROVIDER")
                GlassPanel(cornerRadius: 16, padding: 18, tint: JARVISTheme.Colors.blue.opacity(0.5), glowIntensity: 0.85) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(intelligence.configuration.displayName)
                            .font(.headline)
                        Text("Gemini sends chat messages and recent conversation history to Google. Camera images require separate consent.")
                            .font(.caption)
                        HStack {
                            SecureField("Gemini API key", text: $geminiKey)
                                .textFieldStyle(.roundedBorder)
                            Button("Save key") { updateGeminiKey(remove: false) }
                                .disabled(geminiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isApplying)
                            Button("Remove saved key") { updateGeminiKey(remove: true) }
                                .disabled(isApplying)
                        }
                        if let geminiKeyStatus {
                            Text(geminiKeyStatus).font(.caption).foregroundStyle(.secondary)
                        }
                        Button("Use Gemini 3.1 Flash-Lite") {
                            isApplying = true
                            Task {
                                await intelligence.configure(.gemini)
                                isApplying = false
                            }
                        }
                        .disabled(isApplying)
                        if intelligence.configuration.usesGemini, let issue = intelligence.providerAvailability.errorMessage {
                            Text(issue).font(.caption).foregroundStyle(.orange)
                        }
                        Divider()
                        configurationField("Host URL", text: $host)
                        configurationField("Model name", text: $model)
                        Text("Use a loopback URL and an installed local tag from ollama list.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        HStack {
                            Spacer()
                            Button {
                                isApplying = true
                                Task {
                                    await intelligence.configure(host: host, model: model)
                                    await intelligence.warmModel()
                                    isApplying = false
                                }
                            } label: {
                                if isApplying { ProgressView().controlSize(.small) }
                                else { Text("Use Ollama") }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isApplying || host.isEmpty || model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }

                sectionHeader("PERFORMANCE")
                GlassPanel(cornerRadius: 16, padding: 18, tint: JARVISTheme.Colors.cyan.opacity(0.4), glowIntensity: 0.8) {
                    VStack(alignment: .leading, spacing: 12) {
                        Picker("Profile", selection: $intelligence.performanceProfile) {
                            ForEach(PerformanceProfile.allCases) { profile in
                                Text(profile.displayName).tag(profile)
                            }
                        }
                        .pickerStyle(.segmented)
                        Text(intelligence.performanceProfile.description)
                            .font(.system(size: 11))
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        Button {
                            isWarming = true
                            Task {
                                await intelligence.warmModel()
                                isWarming = false
                            }
                        } label: {
                            if isWarming { ProgressView().controlSize(.small) }
                            else { Label("Warm model (keep in memory)", systemImage: "bolt.fill") }
                        }
                        .disabled(isWarming || intelligence.configuration.usesGemini)
                    }
                }

                sectionHeader("VOICE")
                GlassPanel(cornerRadius: 16, padding: 18, tint: JARVISTheme.Colors.cyan.opacity(0.35), glowIntensity: 0.85) {
                    VStack(alignment: .leading, spacing: 14) {
                        Toggle("Speak responses automatically", isOn: $voice.configuration.autoSpeakEnabled)
                        Toggle("Prefer live conversation", isOn: $runtime.prefersContinuousVoice)
                        Toggle("Recognize environmental sounds locally", isOn: $voice.soundAwarenessEnabled)
                        Text("Live mic uses Apple's on-device sound classifier for likely speech, music, laughter and other sounds. Ask ‘What can you hear?’ for recent estimates. No audio scene data is saved or sent to the AI provider. Changes take effect on the next listening turn.")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("Start via the orb or Continuous talk in the composer. JARVIS speaks and listens again after each reply. End the session at any time; the microphone never resumes automatically after lock, sleep or relaunch.")
                            .font(.caption).foregroundStyle(.secondary)

                        Toggle("Allow Fish Audio (remember consent)", isOn: $voice.allowCloudSpeech)
                        Text("Fish sends spoken replies, including any recalled details, to api.fish.audio and may incur charges. This preference is saved; you can revoke it here. When disabled, local Kokoro is tried before system speech.")
                            .font(.caption).foregroundStyle(.secondary)
                        if let ms = voice.status.metrics.transcriptionMs {
                            Text(String(format: "Transcription %.0f ms", ms)).monospacedDigit()
                        }
                        if let ms = voice.status.metrics.timeToFirstAudioMs {
                            Text(String(format: "First audio buffer %.0f ms", ms)).monospacedDigit()
                        }
                        if let ms = voice.status.metrics.playbackMs {
                            Text(String(format: "Playback service %.0f ms", ms)).monospacedDigit()
                        }
                        Button("Test selected voice", systemImage: "speaker.wave.2") {
                            voice.speak("Good evening, boss. JARVIS is online.")
                        }
                        if voice.status.phase == .speaking {
                            Button("Stop test") { voice.stopSpeaking() }
                        }
                        Button("Check microphone permission") { Task { await voice.refreshMicrophonePermission() } }
                        if let health = voice.microphoneHealth {
                            Text("\(health.device) · \(health.sampleRate) Hz · \(health.channels) ch · \(health.frames) frames")
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        } else { Text("Input uses the device selected in macOS Sound → Input. Start listening to verify audio frames.").font(.caption).foregroundStyle(.secondary) }
                        configurationField("Recognition language (auto, en, no, …)", text: $voice.configuration.whisperLanguage)
                        configurationField("Whisper executable", text: $voice.configuration.whisperCLIPath)
                        configurationField("Whisper model path", text: $voice.configuration.whisperModelPath)
                        configurationField("Kokoro Python (optional absolute path)", text: $voice.configuration.kokoroPythonPath)
                        configurationField("Kokoro voice", text: $voice.configuration.kokoroVoice)
                        Text("Provision Kokoro once using scripts/setup-kokoro.sh. Runtime synthesis stays offline.").font(.caption).foregroundStyle(.secondary)
                        Button("Test local Kokoro", systemImage: "waveform") { voice.testKokoro() }
                        Picker("Speech-to-text", selection: $voice.configuration.primarySTT) {
                            ForEach(STTEngineKind.allCases) { engine in
                                Text(engine.displayName).tag(engine)
                            }
                        }

                        Picker("Primary TTS", selection: $voice.configuration.primaryTTS) {
                            ForEach(TTSEngineKind.allCases) { engine in
                                Text(engine.displayName).tag(engine)
                            }
                        }

                        Picker("Fallback TTS", selection: $voice.configuration.fallbackTTS) {
                            ForEach(TTSEngineKind.allCases) { engine in
                                Text(engine.displayName).tag(engine)
                            }
                        }

                        configurationField("Fish model", text: $voice.configuration.fishModel)
                        configurationField("Fish Audio voice ID (reference_id)", text: $fishVoiceID)
                            .onChange(of: fishVoiceID) { _, value in
                                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                                voice.configuration.fishVoiceID = trimmed.isEmpty ? JARVISVoiceIDs.fishPrimary : trimmed
                            }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Fish Audio API key (saved to Keychain)")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(JARVISTheme.Colors.textSecondary)
                            SecureField("Paste key — never committed", text: $fishAPIKeyDraft)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 12))
                            HStack {
                                Button("Save to Keychain") {
                                    saveFishKey()
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(fishAPIKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                                Button("Remove saved key", role: .destructive) { confirmRemoval = true }
                                    .confirmationDialog("Remove this app’s saved Fish key?", isPresented: $confirmRemoval) {
                                        Button("Remove from Keychain", role: .destructive) {
                                            voice.allowCloudSpeech = false
                                            FishAudioCredentialStore.deleteAPIKey()
                                            voice.refreshCredentialStatus()
                                            keySaveMessage = voice.configuration.hasFishAPIKey
                                                ? "A key is still available. Check Keychain and environment overrides."
                                                : "No Fish key is available."
                                        }
                                    }
                                Button("Clear draft") {
                                    fishAPIKeyDraft = ""
                                }
                                .buttonStyle(.bordered)
                            }
                            if let keySaveMessage {
                                Text(keySaveMessage)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                            }
                        }

                        Text("Voice \(JARVISVoiceIDs.fishPrimary). Keychain service: \(FishAudioCredentialStore.service) / account \(FishAudioCredentialStore.preferredAccount). Key value is never logged.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(JARVISTheme.Colors.textTertiary)

                        HStack(spacing: 12) {
                            statusPill(title: fishKeyPillTitle, ok: voice.configuration.hasFishAPIKey)
                            statusPill(title: "Mic", ok: voice.status.microphonePermissionGranted == true)
                            if let engine = voice.status.activeEngine ?? voice.status.metrics.engineUsed {
                                statusPill(title: engine, ok: !voice.status.usingFallback)
                            } else if voice.status.usingFallback {
                                statusPill(title: "Fallback TTS", ok: true)
                            }
                        }

                        if let err = voice.status.lastError {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(JARVISTheme.Colors.statusError)
                                .textSelection(.enabled)
                        }
                    }
                }

                sectionHeader("DIAGNOSTICS")
                Button("Open diagnostic log", systemImage: "doc.text.magnifyingglass") { diagnostics = true }
                Text("Private, rotating event log. No transcripts, pairing keys or credentials.").font(.caption).foregroundStyle(.secondary)
                if let error = intelligence.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(JARVISTheme.Colors.statusError)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .sheet(isPresented: $diagnostics) { DiagnosticLogView() }
        .onAppear {
            host = intelligence.localConfiguration.host
            model = intelligence.localConfiguration.model
            let id = voice.configuration.fishVoiceID
            fishVoiceID = id.isEmpty ? JARVISVoiceIDs.fishPrimary : id
            if voice.configuration.fishVoiceID.isEmpty {
                voice.configuration.fishVoiceID = JARVISVoiceIDs.fishPrimary
            }
            voice.refreshCredentialStatus()
        }
    }

    private func updateGeminiKey(remove: Bool) {
        do {
            if remove {
                try GeminiCredentialStore.remove()
                geminiKeyStatus = "Saved key removed. JARVIS returns to your local provider; a launch environment key may still be available."
            } else {
                try GeminiCredentialStore.save(geminiKey)
                geminiKeyStatus = "Gemini key saved to macOS Keychain."
            }
            geminiKey = ""
            if intelligence.configuration.usesGemini {
                Task {
                    if remove { await intelligence.configure(intelligence.localConfiguration) }
                    else { await intelligence.refreshAvailability() }
                }
            }
        } catch { geminiKeyStatus = error.localizedDescription }
    }

    private var fishKeyPillTitle: String {
        switch voice.configuration.fishAPIKeySource {
        case .environment: return "Fish key (env)"
        case .keychain: return "Fish key (Keychain)"
        case .missing: return "Fish key missing"
        }
    }

    private func saveFishKey() {
        do {
            try FishAudioCredentialStore.saveAPIKey(fishAPIKeyDraft)
            fishAPIKeyDraft = ""
            voice.refreshCredentialStatus()
            keySaveMessage = "Saved to Keychain (\(FishAudioCredentialStore.service))."
        } catch {
            keySaveMessage = error.localizedDescription
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .tracking(1)
            .foregroundStyle(JARVISTheme.Colors.textSecondary)
    }

    private func configurationField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(JARVISTheme.Colors.textSecondary)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
        }
    }

    private func statusPill(title: String, ok: Bool) -> some View {
        HStack(spacing: 6) {
            Circle().fill(ok ? JARVISTheme.Colors.statusOnline : JARVISTheme.Colors.statusError).frame(width: 6, height: 6)
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(JARVISTheme.Colors.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(0.06)))
    }
}
