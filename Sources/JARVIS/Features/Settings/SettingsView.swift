import SwiftUI
import JARVISCore
import JARVISServices

struct SettingsView: View {
    /// Set inside a core, where only the settings that belong there are shown.
    var area: SpaceCore?
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @AppStorage("jarvis.auroraMovie") private var auroraMovie = true
    @AppStorage("jarvis.space3d") private var space3D = true
    @AppStorage("jarvis.cinematicStartup") private var cinematicStartup = true
    @AppStorage("jarvis.particleQuality") private var particleQuality = LaunchParticleQuality.adaptive
    @AppStorage("jarvis.particleTrails") private var particleTrails = true
    @AppStorage(GeminiStrength.key) private var geminiStrength = GeminiStrength.automatic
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

    @AppStorage("jarvis.settings.group") private var chosen = SettingsGroup.general
    @State private var query = ""
    @State private var advancedVoice = false
    @State private var open: Set<SettingsCategory> = []

    private var group: SettingsGroup { area.map(SettingsGroup.init) ?? chosen }
    private var searching: Bool { area == nil && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// A search looks through every group at once.
    private var parts: [SettingsCategory] {
        guard searching else { return group.parts }
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        return SettingsGroup.allCases.flatMap(\.parts).filter { item in
            let index = item.title + " " + item.detail + " " + item.keywords
            return words.allSatisfy { index.localizedCaseInsensitiveContains($0) }
        }
    }

    var body: some View {
        Group {
            if area != nil { detailPane }
            else {
                HStack(spacing: 0) {
                    sidebar
                    Divider()
                    detailPane
                }.frame(idealWidth: 920, idealHeight: 620)
            }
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
            open = Set(group.parts.prefix(1))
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
            VStack(alignment: .leading, spacing: 4) {
                ForEach(SettingsGroup.allCases) { item in
                    let picked = !searching && chosen == item
                    Button {
                        runtime.sounds.play(.navigate)
                        query = ""; chosen = item; open = Set(item.parts.prefix(1))
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.icon).font(.system(size: 14, weight: .medium)).frame(width: 22)
                                .foregroundStyle(picked ? CommandPalette.gold : Color.secondary)
                            Text(item.title).font(.system(size: 14, weight: picked ? .semibold : .regular))
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 9).padding(.horizontal, 10)
                        .background(picked ? CommandPalette.gold.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(picked ? .isSelected : [])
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
            VStack(alignment: .leading, spacing: 10) {
                if area == nil {
                    Text(searching ? "Results" : group.title).font(.title2.weight(.semibold)).padding(.bottom, 4)
                }
                if let issue = runtime.preferenceSaveError {
                    Label(issue, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                }
                if parts.isEmpty { Text("No setting matches “\(query)”.").foregroundStyle(.secondary) }
                ForEach(parts) { part in
                    // A single part needs no lid.
                    if parts.count > 1 { lid(part) }
                    if parts.count == 1 || searching || open.contains(part) { page(part).padding(.bottom, 8) }
                }
            }
            .frame(maxWidth: 700, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .id(searching ? "search" : group.rawValue)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func lid(_ part: SettingsCategory) -> some View {
        let shown = searching || open.contains(part)
        return Button {
            if open.contains(part) { open.remove(part) } else { open.insert(part) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: part.icon).foregroundStyle(CommandPalette.gold).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(part.title).font(.headline)
                    Text(part.detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if !searching { Image(systemName: "chevron.right").rotationEffect(.degrees(shown ? 90 : 0)).foregroundStyle(.secondary) }
            }
            .padding(12)
            .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(shown ? "Open" : "Closed")
    }

    @ViewBuilder private func page(_ part: SettingsCategory) -> some View {
        switch part {
        case .graphics: graphicsPage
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

    @ViewBuilder private var graphicsPage: some View {
        GlassPanel(cornerRadius: 16, padding: 18, glowIntensity: 0.5) {
            VStack(alignment: .leading, spacing: 16) {
                Button("Adjust beside the live space") { runtime.showSettings = false; runtime.showGraphics = true }.disabled(!space3D)
                GraphicsControls(space: runtime.space, compact: true)
            }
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
                    .font(.callout).foregroundStyle(.secondary)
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
                    Text(geminiKeyStatus).font(.callout).foregroundStyle(.secondary)
                }
                Picker("Which Gemini", selection: $geminiStrength) { ForEach(GeminiStrength.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                Text("Automatic uses the quick 3.5 Flash-Lite, and 3.8 Flash for drawing, long tasks and second tries. 3.8 Flash costs more per word if your key is billed. If it is full, the light one takes over.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Use Gemini") {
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
                    .font(.callout)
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
                    .font(.callout)
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                Picker("Short requests", selection: $intelligence.fastModel) {
                    Text("Use primary model").tag("")
                    ForEach(intelligence.providerAvailability.installedModels.filter { !$0.lowercased().contains("cloud") }, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .disabled(intelligence.isGenerating || intelligence.configuration.usesGemini)
                Text("Turbo and Fast can route short prompts to a second installed chat model. Complex requests use the primary model.")
                    .font(.callout)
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
                    .font(.callout).foregroundStyle(.secondary)
                Text("Start via the orb or Continuous talk in the composer. JARVIS speaks and listens again after each reply. End the session at any time; the microphone never resumes automatically after lock, sleep or relaunch.")
                    .font(.callout).foregroundStyle(.secondary)

                Toggle("Allow Fish Audio (remember consent)", isOn: $voice.allowCloudSpeech)
                Text("Fish sends spoken replies, including any recalled details, to api.fish.audio and may incur charges. This preference is saved; you can revoke it here. When disabled, local Kokoro is tried before system speech.")
                    .font(.callout).foregroundStyle(.secondary)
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
                        .font(.callout).foregroundStyle(.secondary).monospacedDigit()
                } else { Text("Input uses the device selected in macOS Sound → Input. Start listening to verify audio frames.").font(.callout).foregroundStyle(.secondary) }
                DisclosureGroup("Advanced voice engines & credentials", isExpanded: $advancedVoice) {
                    VStack(alignment: .leading, spacing: 14) {
                        configurationField("Recognition language (auto, en, no, …)", text: $voice.configuration.whisperLanguage)
                        configurationField("Whisper executable", text: $voice.configuration.whisperCLIPath)
                        configurationField("Whisper model path", text: $voice.configuration.whisperModelPath)
                        configurationField("Kokoro Python (optional absolute path)", text: $voice.configuration.kokoroPythonPath)
                        configurationField("Kokoro voice", text: $voice.configuration.kokoroVoice)
                        Text("Provision Kokoro once using scripts/setup-kokoro.sh. Runtime synthesis stays offline.").font(.callout).foregroundStyle(.secondary)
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
                                    .font(.callout)
                                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                            }
                        }
        
                        Text("Voice \(JARVISVoiceIDs.fishPrimary). Keychain service: \(FishAudioCredentialStore.service) / account \(FishAudioCredentialStore.preferredAccount). Key value is never logged.")
                            .font(.callout)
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
                        .font(.callout)
                        .foregroundStyle(JARVISTheme.Colors.statusError)
                        .textSelection(.enabled)
                }
            }
        }
    }

    @ViewBuilder private var diagnosticsPage: some View {
        Button("Open diagnostic log", systemImage: "doc.text.magnifyingglass") { diagnostics = true }
        Text("Private, rotating event log. No transcripts, pairing keys or credentials.").font(.callout).foregroundStyle(.secondary)
        if let error = intelligence.lastError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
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

/// Seven places, with the same names as the cores in the space.
private enum SettingsGroup: String, CaseIterable, Identifiable {
    case general, today, memory, devices, missions, mind, voice
    var id: String { rawValue }
    init(_ area: SpaceCore) { self = SettingsGroup(rawValue: area.rawValue) ?? .general }
    var title: String { rawValue.capitalized }
    var icon: String { SpaceCore(rawValue: rawValue)?.icon ?? "gearshape" }
    var parts: [SettingsCategory] {
        switch self {
        case .general: [.updates, .graphics, .interface, .ambient, .diagnostics]
        case .today: [.briefing, .privacy]
        case .memory: [.observer]
        case .devices: [.devices, .phone]
        case .missions: [.control]
        case .mind: [.provider, .council, .performance]
        case .voice: [.voice, .hearing, .sound]
        }
    }
}

private enum SettingsCategory: String, CaseIterable, Identifiable {
    case graphics, interface, observer, hearing, control, council, voice, sound, provider, performance, briefing, privacy, devices, phone, ambient, updates, diagnostics
    var id: String { rawValue }
    var title: String {
        switch self {
        case .graphics: "Graphics"
        case .interface: "Appearance"
        case .sound: "Sound"
        case .voice: "Voice & Mic"
        case .provider: "AI Model"
        case .performance: "Speed"
        case .phone: "Calls & Messages"
        case .ambient: "Startup & Wake"
        case .devices: "iPhone & Watch"
        case .privacy: "Mail, Calendar & Sources"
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
        case .graphics: "cube.transparent"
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
        case .graphics: "Light, shadows, reflections and quality of the 3D space."
        case .interface: "Startup animation and the 3D space."
        case .sound: "Cinematic startup, feedback and output testing."
        case .voice: "Live conversation, microphone, speech and voice engines."
        case .provider: "Choose local Ollama or configure Gemini."
        case .performance: "Model speed, memory and response quality."
        case .phone: "Set up your SIP account, trusted contacts, calls and messages."
        case .ambient: "Desktop panels, double-clap wake and launch at login."
        case .devices: "Pair your iPhone, reach JARVIS away from home and approve steps."
        case .privacy: "Which of your data JARVIS may read."
        case .briefing: "The daily briefing, notices and quiet hours."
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
        case .graphics: "quality ultra custom resolution frame rate fps glow bloom blur stars nebula"
        case .interface: "orb cinematic animations motion display"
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
