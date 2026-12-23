import SwiftUI
import JARVISCore
import JARVISServices

struct SettingsView: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @AppStorage("jarvis.auroraMovie") private var auroraMovie = true
    @AppStorage("jarvis.space3d") private var space3D = true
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

    @AppStorage("jarvis.settings.category") private var category = SettingsCategory.interface
    @State private var query = ""
    @State private var advancedVoice = false

    private var results: [SettingsCategory] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = term.split(whereSeparator: \.isWhitespace).map(String.init)
        return SettingsCategory.allCases.filter { item in
            let index = item.title + " " + item.detail + " " + item.keywords
            return words.allSatisfy { index.localizedCaseInsensitiveContains($0) }
        }
    }

    var body: some View {
        GeometryReader { geometry in
            if geometry.size.width >= 640 {
                HStack(spacing: 0) {
                    sidebar
                    Divider()
                    detailPane
                }
            } else {
                VStack(spacing: 0) {
                    HStack {
                        searchField
                        if results.isEmpty {
                            Text("No matching categories").foregroundStyle(.secondary)
                        } else {
                            Picker("Category", selection: $category) {
                                ForEach(results) { item in Text(item.title).tag(item) }
                            }
                            .labelsHidden()
                            .onChange(of: category) { _, _ in runtime.sounds.play(.navigate) }
                        }
                    }
                    .padding(12)
                    Divider()
                    detailPane
                }
            }
        }
        .frame(idealWidth: 920, idealHeight: 620)
        .onChange(of: query) { _, _ in
            if !results.contains(category), let first = results.first { category = first }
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
            Task { await intelligence.refreshLocalModels() }
        }
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find a setting", text: $query).textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(9).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            searchField
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(results) { item in
                        Button {
                            runtime.sounds.play(.navigate)
                            category = item
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 14, weight: .medium))
                                    .frame(width: 20)
                                    .foregroundStyle(category == item ? CommandPalette.gold : Color.secondary)
                                Text(item.title).font(.system(size: 13, weight: category == item ? .semibold : .regular))
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 9).padding(.horizontal, 10)
                            .background(category == item ? CommandPalette.gold.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(category == item ? .isSelected : [])
                    }
                    if results.isEmpty { Text("No matching categories").font(.caption).foregroundStyle(.secondary).padding(8) }
                }
            }
            Spacer(minLength: 0)
            Text("J.A.R.V.I.S.  " + JARVISIdentity.version)
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary).padding(.horizontal, 9)
        }
        .padding(12).frame(width: 206)
        .background(.thinMaterial)
    }

    private var detailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label(category.title, systemImage: category.icon).font(.title2.weight(.semibold))
                Text(category.detail).font(.subheadline).foregroundStyle(.secondary)
                if let issue = runtime.preferenceSaveError {
                    Label(issue, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                }
                pageContent
                Label("Changes save automatically unless an Apply or Save button is shown.", systemImage: "checkmark.circle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: 680, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .id(category)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var pageContent: some View {
        switch category {
        case .interface: interfacePage
        case .sound: soundPage
        case .voice: voicePage
        case .provider: providerPage
        case .performance: performancePage; speedPage
        case .phone: phonePage
        case .ambient: AmbientSettings(section: .availability)
        case .devices: AmbientSettings(section: .devices)
        case .privacy: AmbientSettings(section: .privacy)
        case .briefing: AmbientSettings(section: .briefing)
        case .observer: AmbientSettings(section: .observer)
        case .hearing: AmbientSettings(section: .hearing)
        case .control: AmbientSettings(section: .control)
        case .council: AmbientSettings(section: .council)
        case .updates: updatesPage
        case .diagnostics: diagnosticsPage
        }
    }

    @ViewBuilder private var updatesPage: some View {
        GlassPanel(cornerRadius: 16, padding: 18, glowIntensity: 0.5) {
            SoftwareUpdatePanel(updater: runtime.updater)
        }
    }

    @ViewBuilder private var phonePage: some View {
        GlassPanel(cornerRadius: 16, padding: 18, glowIntensity: 0.5) {
            VStack(alignment: .leading, spacing: 18) {
                PhoneCallingPanel(workspace: runtime.workspace, bridge: runtime.sipPhone)
            }
        }
    }

    @ViewBuilder private var soundPage: some View {
        GlassPanel(cornerRadius: 16, padding: 18, glowIntensity: 0.5) {
            SoundSettingsView(sounds: runtime.sounds)
        }
    }

    @ViewBuilder private var interfacePage: some View {
        GlassPanel(cornerRadius: 16, padding: 18, glowIntensity: 0.5) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("3D space", isOn: $space3D)
                Toggle("Cinematic startup", isOn: $cinematicStartup)
                Toggle("Aurora movie · 4K / 120 fps", isOn: $auroraMovie)
                    .disabled(!cinematicStartup)
                if !auroraMovie {
                    Picker("Particle quality", selection: $particleQuality) {
                        ForEach(LaunchParticleQuality.allCases) { Text($0.displayName).tag($0) }
                    }
                    Toggle("Particle motion trails", isOn: $particleTrails)
                }
                Text("Turn off Aurora to use the live particle sequence. Reduce Motion skips both intros.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var providerPage: some View {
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
    }

    @ViewBuilder private var performancePage: some View {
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
                Picker("Short requests", selection: $intelligence.fastModel) {
                    Text("Use primary model").tag("")
                    ForEach(intelligence.providerAvailability.installedModels.filter { !$0.lowercased().contains("cloud") }, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .disabled(intelligence.isGenerating || intelligence.configuration.usesGemini)
                Text("Turbo and Fast can route short prompts to a second installed chat model. Complex requests use the primary model.")
                    .font(.system(size: 11))
                    .foregroundStyle(JARVISTheme.Colors.textTertiary)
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
    }

    @ViewBuilder private var speedPage: some View {
        GlassPanel(cornerRadius: 16, padding: 18, glowIntensity: 0.5) { SpeedPanel(speed: runtime.speed) }
    }

    @ViewBuilder private var voicePage: some View {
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
                DisclosureGroup("Advanced voice engines & credentials", isExpanded: $advancedVoice) {
                    VStack(alignment: .leading, spacing: 14) {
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
        
                    }.padding(.top, 10)
                }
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
    }

    @ViewBuilder private var diagnosticsPage: some View {
        Button("Open diagnostic log", systemImage: "doc.text.magnifyingglass") { diagnostics = true }
        Text("Private, rotating event log. No transcripts, pairing keys or credentials.").font(.caption).foregroundStyle(.secondary)
        if let error = intelligence.lastError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(JARVISTheme.Colors.statusError)
                .textSelection(.enabled)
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

private enum SettingsCategory: String, CaseIterable, Identifiable {
    case interface, observer, hearing, control, council, voice, sound, provider, performance, briefing, privacy, devices, phone, ambient, updates, diagnostics
    var id: String { rawValue }
    var title: String {
        switch self {
        case .interface: "Appearance"
        case .sound: "Sound"
        case .voice: "Voice & Mic"
        case .provider: "AI Provider"
        case .performance: "Performance"
        case .phone: "Calls & Messages"
        case .ambient: "Desktop & Wake"
        case .devices: "Devices"
        case .privacy: "Privacy & Data"
        case .briefing: "Briefing & Alerts"
        case .updates: "Software Update"
        case .observer: "Observer & Memory"
        case .hearing: "Listening"
        case .control: "Control & Approvals"
        case .council: "Council & Tools"
        case .diagnostics: "Diagnostics"
        }
    }
    var icon: String {
        switch self {
        case .interface: "sparkles"
        case .sound: "speaker.wave.2"
        case .voice: "mic"
        case .provider: "brain"
        case .performance: "gauge.with.dots.needle.67percent"
        case .phone: "phone.bubble"
        case .ambient: "macwindow"
        case .devices: "iphone"
        case .privacy: "lock.shield"
        case .briefing: "bell"
        case .updates: "arrow.down.circle"
        case .observer: "eye"
        case .hearing: "ear"
        case .control: "hand.raised"
        case .council: "person.3"
        case .diagnostics: "stethoscope"
        }
    }
    var detail: String {
        switch self {
        case .interface: "Startup animation, particles and visual quality."
        case .sound: "Cinematic startup, feedback and output testing."
        case .voice: "Live conversation, microphone, speech and voice engines."
        case .provider: "Choose local Ollama or configure Gemini."
        case .performance: "Model speed, memory and response quality."
        case .phone: "Set up your SIP account, trusted contacts, calls and messages."
        case .ambient: "Desktop panels, double-clap wake and launch at login."
        case .devices: "Pair an iPhone and see its latest battery report."
        case .privacy: "Control which connected data and services JARVIS can access."
        case .briefing: "Configure the daily briefing, reminders and quiet hours."
        case .updates: "Check and install new releases in place."
        case .observer: "What JARVIS may see, save and learn from."
        case .hearing: "What JARVIS may hear, and who gets the sound."
        case .control: "When JARVIS asks first, and what Gemini may see."
        case .council: "Models that debate, and tools JARVIS wrote."
        case .diagnostics: "Investigate issues using the local event log."
        }
    }
    var keywords: String {
        switch self {
        case .interface: "orb graphics cinematic animations motion display"
        case .sound: "music volume bass audio speaker wav preview mute click playback"
        case .voice: "continuous transcription listen speak fish kokoro whisper stt tts"
        case .provider: "api key host model local gemini ollama"
        case .performance: "warm model latency fast short requests secondary model"
        case .phone: "linphone sip sms text number phone"
        case .ambient: "hud float login clap sensitivity"
        case .devices: "battery pairing wifi network"
        case .privacy: "mail calendar music weather consent permissions"
        case .briefing: "alerts morning task notification"
        case .updates: "version download install release restart"
        case .observer: "rewind habits history screen focus night summary"
        case .hearing: "ear room sound mac audio interrupt gemma"
        case .control: "ghost mode approve gemini personal"
        case .council: "debate models forge javascript"
        case .diagnostics: "debug log error health troubleshoot"
        }
    }
}
