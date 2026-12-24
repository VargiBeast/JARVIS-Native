import SwiftUI
import AppKit
import JARVISCore

enum AmbientSettingsSection { case availability, devices, privacy, briefing, observer, hearing, control, council }

struct AmbientSettings: View {
    var section: AmbientSettingsSection
    @EnvironmentObject private var runtime: AmbientRuntime
    @State private var city = ""
    @State private var cityNote = ""
    @State private var findingCity = false

    private func saveCity() {
        let name = city.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !findingCity else { return }
        findingCity = true
        Task {
            do { cityNote = try await runtime.setHome(name); city = "" } catch { cityNote = error.localizedDescription }
            findingCity = false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            switch section {
            case .availability:
                GlassPanel(cornerRadius: 20, padding: 19, glowIntensity: 0.5) {
                VStack(alignment: .leading, spacing: 13) {
                    Toggle("Listen for a local double-clap", isOn: Binding(get: { runtime.preferences.wakeEnabled }, set: { runtime.enableClap($0) }))
                    Toggle("Also float contextual cards on desktop", isOn: $runtime.floatCards)
                    Text(runtime.wakeStatus).font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Text("Sensitivity"); Slider(value: $runtime.preferences.sensitivity, in: 0.2...1)
                        Text(runtime.preferences.sensitivity.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit().font(.caption)
                    }
                    HStack {
                        Text("Clap interval"); Slider(value: $runtime.preferences.clapGap, in: 0.35...1.2, step: 0.05)
                        Text(String(format: "%.2fs", runtime.preferences.clapGap)).monospacedDigit().font(.caption)
                    }
                    Text("Detection is local. The wake microphone pauses while recording, processing, or speaking. It cannot wake a sleeping or powered-off Mac.").font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Text("Start at login"); Spacer()
                        Text(runtime.loginStatus).font(.callout).foregroundStyle(.secondary)
                        Button("Enable") { runtime.setLogin(true) }
                        Button("Disable") { runtime.setLogin(false) }
                    }
                }
            }
            case .devices:
                GlassPanel(cornerRadius: 20, padding: 19, glowIntensity: 0.5) {
                VStack(alignment: .leading, spacing: 13) {
                    Toggle("Accept encrypted iPhone battery reports on local network", isOn: $runtime.preferences.phoneSharing)
                    Toggle("JARVIS Everywhere: missions and questions from the paired iPhone", isOn: $runtime.preferences.everywhereEnabled)
                    Toggle("Let the enrolled iPhone and Apple Watch approve steps", isOn: $runtime.preferences.remoteApprovals)
                        .disabled(!runtime.preferences.everywhereEnabled)
                    Text("The iPhone asks for Face ID before every yes. Away from home, install Tailscale on this Mac and the iPhone, then enter this Mac's Tailscale name in the iPhone app. Never open port \(String(RemoteWire.port)) to the internet.").font(.callout).foregroundStyle(.secondary)
                    BatterySettings(link: runtime.battery, enabled: runtime.preferences.phoneSharing, revoke: {
                        runtime.preferences.phoneSharing = false; runtime.battery.revoke()
                    })
                }
            }
            case .privacy:
                GlassPanel(cornerRadius: 20, padding: 19, glowIntensity: 0.5) {
                VStack(alignment: .leading, spacing: 13) {
                    Toggle("Read Apple Mail when requested", isOn: $runtime.preferences.appleMail)
                    Toggle("Summarize mail with the local Ollama model", isOn: $runtime.preferences.localEmailSummary)
                    Toggle("AI-generated panels for connected data (local Ollama)", isOn: $runtime.generatedHUDEnabled)
                    Text("JARVIS composes whole layouts and charts from validated components. Private source data stays on the Mac. Without an installed local model, source-only cards are labeled as fallback.").font(.callout).foregroundStyle(.secondary)
                    Toggle("Recall matching long-term notes automatically", isOn: $runtime.preferences.automaticMemory)
                    Toggle("Allow contextual information in cloud voice", isOn: $runtime.preferences.cloudContextSpeech)
                    Text("When disabled, connected personal information is spoken with a local voice. Contextual snapshots are not saved into chat history or sent to Gemini.").font(.callout).foregroundStyle(.secondary)
                    Toggle("Read Apple Music playback on request", isOn: $runtime.preferences.musicEnabled)
                    Toggle("Weather for my city", isOn: $runtime.preferences.weatherEnabled)
                    if runtime.preferences.weatherEnabled {
                        HStack {
                            TextField("City, for example Oslo", text: $city).onSubmit { saveCity() }
                            Button(findingCity ? "Finding…" : "Use this city") { saveCity() }
                                .disabled(findingCity || city.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                        Text(cityNote.isEmpty ? (runtime.preferences.latitude.isEmpty ? "No city chosen yet." : "Now: " + (runtime.preferences.weatherLabel.isEmpty ? "saved coordinates" : runtime.preferences.weatherLabel)) : cityNote).font(.callout)
                        Text("Only the place you ask about is sent to Open-Meteo, and only when you ask for the weather.").font(.callout).foregroundStyle(.secondary)
                    }
                }.textFieldStyle(.roundedBorder)
            }
            case .briefing:
                GlassPanel(cornerRadius: 20, padding: 19, glowIntensity: 0.5) {
                VStack(alignment: .leading, spacing: 13) {
                    Toggle("Show once per day on startup outside quiet hours", isOn: $runtime.preferences.morningBriefing)
                    Toggle("Speak startup briefing", isOn: $runtime.preferences.spokenBriefing)
                    Toggle("Include Calendar", isOn: $runtime.preferences.briefingCalendar)
                    Toggle("Include mail", isOn: $runtime.preferences.briefingMail)
                    Toggle("Include phone battery", isOn: $runtime.preferences.briefingPhone)
                    Toggle("Include configured weather", isOn: $runtime.preferences.briefingWeather)
                    HStack {
                        Picker("Quiet from", selection: $runtime.preferences.quietStart) { ForEach(0..<24) { Text(String(format: "%02d:00", $0)).tag($0) } }
                        Picker("until", selection: $runtime.preferences.quietEnd) { ForEach(0..<24) { Text(String(format: "%02d:00", $0)).tag($0) } }
                    }
                    Divider()
                    Toggle("Enable silent proactive panels", isOn: $runtime.preferences.proactive)
                    Toggle("Notify if a paired phone stops reporting", isOn: $runtime.preferences.proactiveDevice)
                    Toggle("Notify if the configured AI provider disconnects", isOn: $runtime.preferences.proactiveProvider)
                    Toggle("Remind me about upcoming Calendar events", isOn: $runtime.preferences.proactiveCalendar)
                    Toggle("Notify about unread Gmail important or starred messages", isOn: $runtime.preferences.proactiveMail)
                    Text("Uses existing Gmail authorization only. No email contents are sent to an AI model for alerts.").font(.callout).foregroundStyle(.secondary)
                    Toggle("Show completed computer tasks", isOn: $runtime.preferences.proactiveTask)
                    Divider()
                    Toggle("Awareness: speak up when something needs you", isOn: $runtime.preferences.awarenessEnabled)
                    Toggle("Calendar and meetings", isOn: $runtime.preferences.awarenessCalendar)
                    Toggle("Important mail", isOn: $runtime.preferences.awarenessMail)
                    Toggle("Screen and foreground app", isOn: $runtime.preferences.awarenessScreen)
                    Toggle("Mac memory, disk and load", isOn: $runtime.preferences.awarenessSystem)
                    Toggle("iPhone companion reports", isOn: $runtime.preferences.awarenessPhone)
                    Toggle("Repeated task failures", isOn: $runtime.preferences.awarenessActivity)
                    Text("Awareness stays quiet in calendar meetings, JARVIS screen sharing and quiet hours. Say yes to act, no to decline, or “ikke nå” to snooze. Learning stays on this Mac.").font(.callout).foregroundStyle(.secondary)
                    Button("Reset awareness learning") { runtime.resetAwarenessLearning() }
                    Button("Show recent awareness") { runtime.showAwareness = true }
                    Button("Show briefing now") { runtime.present([.briefing], speak: false) }
                }
            }
            case .observer:
                GlassPanel(cornerRadius: 20, padding: 19, glowIntensity: 0.5) {
                VStack(alignment: .leading, spacing: 13) {
                    Toggle("Observer: let a local AI follow what is on screen", isOn: $runtime.preferences.observerEnabled)
                    Picker("Observer model", selection: $runtime.preferences.observerModel) {
                        Text("None, app and window names only").tag("")
                        ForEach(runtime.intelligence.localModels, id: \.self) { Text($0).tag($0) }
                        if !runtime.preferences.observerModel.isEmpty, !runtime.intelligence.localModels.contains(runtime.preferences.observerModel) {
                            Text(runtime.preferences.observerModel + " (not found)").tag(runtime.preferences.observerModel)
                        }
                    }
                    Toggle("Observer may read chats and mail windows", isOn: $runtime.preferences.observerReadsChats)
                    Text("An eye in the menu bar shows when it is watching. Click it to pause. Password managers, banking and private browsing are skipped. Notes disappear when JARVIS closes, unless you turn on Rewind. Needs Accessibility permission.").font(.callout).foregroundStyle(.secondary)
                    Group {
                        Toggle("Rewind: save the text I see so I can look back", isOn: $runtime.preferences.rewindEnabled)
                        Picker("Delete Rewind history after", selection: $runtime.preferences.rewindDays) {
                            ForEach(Array(Set([1, 3, 7, 14, 30, runtime.preferences.rewindDays])).sorted(), id: \.self) { Text($0 == 1 ? "1 day" : "\($0) days").tag($0) }
                        }
                        Toggle("Sort each day into a short summary with the Observer model", isOn: $runtime.preferences.nightSorting).disabled(!runtime.preferences.rewindEnabled)
                        Toggle("Notice habits and offer to take them over", isOn: $runtime.preferences.habitsEnabled)
                    }.disabled(!runtime.preferences.observerEnabled)
                    Text("Rewind follows the Observer, including its light, pause and skipped windows. If chats are allowed above, they are saved too. It keeps text, not pictures, encrypted on this Mac and out of backups. Turning it off keeps what is saved until it expires. Delete it any time in Rewind. Habits keep app names and times only, for four weeks. For focus sessions, make two shortcuts named “JARVIS Focus On” and “JARVIS Focus Off” to silence other apps too.").font(.callout).foregroundStyle(.secondary)
                }
            }
            case .hearing:
                GlassPanel(cornerRadius: 20, padding: 19, glowIntensity: 0.5) {
                VStack(alignment: .leading, spacing: 13) {
                    Toggle("Room listener: notice sounds while JARVIS is open", isOn: $runtime.preferences.earsEnabled)
                    Toggle("Hear sound from other apps on this Mac", isOn: $runtime.preferences.macSoundEnabled)
                    Picker("Local listening model", selection: $runtime.preferences.hearingModel) {
                        Text("None, sound labels and measurements only").tag("")
                        ForEach(runtime.intelligence.localModels, id: \.self) { Text($0).tag($0) }
                        if !runtime.preferences.hearingModel.isEmpty, !runtime.intelligence.localModels.contains(runtime.preferences.hearingModel) {
                            Text(runtime.preferences.hearingModel + " (not found)").tag(runtime.preferences.hearingModel)
                        }
                    }
                    Toggle("Let Gemini hear the sound itself, including your voice", isOn: $runtime.preferences.cloudAudio)
                    Toggle("Interrupt JARVIS by talking during Live mic", isOn: $runtime.preferences.interruptByTalking)
                    Text("The last 20 seconds stay in memory and are overwritten, never saved. macOS shows its microphone or recording indicator while this is on. It can hear other people too, so tell them. Mac sound needs Screen Recording permission. A local listening model must accept sound, for example gemma4:e2b in Ollama.").font(.callout).foregroundStyle(.secondary)
                }
            }
            case .control:
                GlassPanel(cornerRadius: 20, padding: 19, glowIntensity: 0.5) {
                VStack(alignment: .leading, spacing: 13) {
                    Toggle("Ghost Mode: show every action and ask before it happens", isOn: $runtime.preferences.ghostMode)
                    Toggle("Let Gemini use screen notes and personal results", isOn: $runtime.preferences.cloudPersonalContext)
                    Text("When off, Gemini still understands requests and runs steps, but never receives screen text, calendar, mail, clipboard, file or command results. With a local main model nothing leaves the Mac.").font(.callout).foregroundStyle(.secondary)
                }
            }
            case .council:
                GlassPanel(cornerRadius: 20, padding: 19, glowIntensity: 0.5) {
                VStack(alignment: .leading, spacing: 13) {
                    Text("Say “ask the council” and these models debate, then give you one answer. Pick two to four.").foregroundStyle(.secondary)
                    ForEach(runtime.intelligence.localModels, id: \.self) { name in Toggle(name, isOn: member(name)) }
                    Toggle("Gemini (your question goes to Google)", isOn: member(AmbientRuntime.geminiMember))
                    Text(runtime.preferences.councilModels.isEmpty ? "None picked. JARVIS uses: " + (runtime.councilMembers.isEmpty ? "no models yet" : runtime.councilMembers.joined(separator: ", ")) + "." : "A local model that is not in memory takes a while to load.").font(.callout).foregroundStyle(.secondary)
                    Divider()
                    ForgedToolList(forge: runtime.forge)
                }
            }
            }
        }.onAppear { runtime.updateLoginStatus() }
    }
}

private extension AmbientSettings {
    func member(_ name: String) -> Binding<Bool> {
        Binding(get: { runtime.preferences.councilModels.contains(name) }, set: { on in
            var chosen = runtime.preferences.councilModels.filter { $0 != name }
            if on && chosen.count < 4 { chosen.append(name) }
            runtime.preferences.councilModels = chosen
        })
    }
}

private struct ForgedToolList: View {
    @ObservedObject var forge: ToolForge
    var body: some View {
        Text("Tools JARVIS wrote").font(.headline)
        Text("They only turn text into text, without internet, files or control of the Mac. JARVIS asks before it keeps one.").font(.callout).foregroundStyle(.secondary)
        if forge.tools.isEmpty { Text("None yet.").foregroundStyle(.secondary) }
        ForEach(forge.tools) { tool in
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Toggle(tool.name, isOn: Binding(get: { tool.enabled }, set: { forge.setEnabled(tool.name, $0) }))
                    Spacer()
                    Button("Delete", role: .destructive) { forge.remove(tool.name) }
                }
                Text(tool.purpose).font(.callout).foregroundStyle(.secondary)
                DisclosureGroup("Code") { Text(tool.code).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
    }
}

private struct BatterySettings: View {
    @ObservedObject var link: BatteryLink
    let enabled: Bool
    let revoke: () -> Void
    @State private var reveal = false
    @State private var confirm = false
    @State private var pendingRemoval: DeviceRegistration?
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(link.status).font(.callout).foregroundStyle(.secondary)
            if enabled {
                if let key = link.secret {
                    Toggle("Reveal one-device enrollment key", isOn: $reveal)
                    if reveal {
                        Text(key).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        Button("Copy key", systemImage: "doc.on.doc") {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(key, forType: .string)
                        }
                        Text("Paste this key into the iPhone companion. It binds to the first authenticated installation; keep it private.").font(.callout).foregroundStyle(.secondary)
                    }
                } else {
                    Button("Enroll another iPhone", systemImage: "plus") { reveal = false; link.addEnrollment() }
                }
                TimelineView(.periodic(from: .now, by: 5)) { timeline in
                    ForEach(link.registrations) { row in
                        HStack {
                            Label(row.name, systemImage: "iphone")
                            Spacer()
                            if let id = row.deviceID, let phone = link.devices[id] {
                                let fresh = link.sharingActive && phone.isCurrent(at: timeline.date)
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text("\(phone.percent)% · " + (phone.charging ? "Charging" : "Not charging"))
                                        .monospacedDigit().foregroundStyle(fresh ? Color.green : .secondary)
                                    Text((fresh ? "Current" : "Last known · stale") + " · " + phone.observedAt.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            } else { Text(row.deviceID == nil ? "Awaiting pairing" : "No report yet").font(.callout).foregroundStyle(.secondary) }
                            Button("Remove", systemImage: "xmark.circle") { pendingRemoval = row }
                                .labelStyle(.iconOnly).buttonStyle(.plain).help("Revoke this device")
                        }
                    }
                }
                Button("Revoke all device pairings", role: .destructive) { confirm = true }
                    .confirmationDialog("Revoke all devices and rotate pairing access?", isPresented: $confirm) { Button("Revoke", role: .destructive, action: revoke) }
            }
            Text("The companion sends automatically while active and during iOS-permitted background refresh. Mac Ethernet works on the same LAN. Readings older than 45 seconds are retained as last known, not current.").font(.callout).foregroundStyle(.secondary)
        }
        .confirmationDialog("Revoke this device?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
            Button("Revoke device", role: .destructive) {
                if let row = pendingRemoval { link.revoke(row.id) }
                pendingRemoval = nil
            }
        }
    }
}
