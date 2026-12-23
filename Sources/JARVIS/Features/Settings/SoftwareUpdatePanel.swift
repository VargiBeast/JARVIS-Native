import AppKit
import SwiftUI
import JARVISCore
import JARVISServices

@MainActor
final class UpdateController: ObservableObject {
    enum State {
        case idle, checking, current, available(ReleaseUpdate), downloading(ReleaseUpdate)
        case preparing(ReleaseUpdate), restarting(ReleaseUpdate)
        case downloaded(ReleaseUpdate, URL), failed(String)
    }
    private let store = NativePreferenceStore()
    private let service = GitHubUpdateService()
    private var task: Task<Void, Never>?
    private var automaticTask: Task<Void, Never>?
    private var revision = UUID()
    private var lastPresentedVersion: String?
    private var prompt: NSPanel?
    var beforeRestart: (@MainActor () async -> Void)?
    @Published private(set) var state: State = .idle
    @Published private(set) var progress: Double = 0
    @Published private(set) var transferLabel = ""
    private var transferToken = UUID()
    @Published private(set) var installNote: String?
    @Published private(set) var lastInstallation: String? = UserDefaults.standard.string(forKey: "jarvis.update.lastInstalled")
    func recordSuccessfulInstallation() {
        let receipt = "Installed and relaunched v" + JARVISIdentity.version + " · " + Date().formatted(date: .abbreviated, time: .shortened)
        UserDefaults.standard.set(receipt, forKey: "jarvis.update.lastInstalled")
        lastInstallation = receipt
        installNote = receipt
    }
    @Published var automaticChecks = NativePreferenceStore().automaticUpdateChecks {
        didSet {
            store.saveAutomaticUpdateChecks(automaticChecks)
            if automaticChecks { checkAutomaticallyIfNeeded() }
        }
    }
    @Published var includePreviews = NativePreferenceStore().includePreviewUpdates {
        didSet {
            store.saveIncludePreviewUpdates(includePreviews)
            if !busy { state = .idle; lastPresentedVersion = nil }
        }
    }

    var busy: Bool {
        switch state {
        case .checking, .downloading, .preparing, .restarting: true
        default: false
        }
    }
    var cancellable: Bool {
        switch state {
        case .checking, .downloading: true
        default: false
        }
    }
    var availableVersion: String? {
        if case .available(let release) = state { return release.version.description }
        return nil
    }
    var canAutoInstall: Bool { NativeUpdateInstaller.canInstall() }

    func startAutomaticChecks() {
        guard automaticTask == nil else { return }
        checkAutomaticallyIfNeeded()
        automaticTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(900)) } catch { break }
                guard let self else { break }
                self.checkAutomaticallyIfNeeded()
            }
        }
    }
    func stopAutomaticChecks() {
        automaticTask?.cancel(); automaticTask = nil
        cancel()
    }
    func checkAutomaticallyIfNeeded() {
        guard automaticChecks, !busy,
              store.lastUpdateCheck.map({ Date().timeIntervalSince($0) >= 900 || $0 > Date() }) ?? true else { return }
        // Preserve an already verified manual fallback until explicitly checked.
        if case .downloaded = state { return }
        check(showPrompt: false, automatic: true)
    }
    func check(showPrompt: Bool = true, automatic: Bool = false) {
        guard !busy else {
            if showPrompt { presentUpdateWindow() }
            return
        }
        revision = UUID()
        let token = revision, previews = includePreviews, service = service
        let previous = state
        state = .checking; installNote = nil
        store.saveLastUpdateCheck(.now)
        if showPrompt { presentUpdateWindow() }
        task = Task { [weak self] in
            do {
                let update = try await service.latest(includePreviews: previews)
                guard let self, !Task.isCancelled, self.revision == token else { return }
                if let update {
                    self.state = .available(update)
                    if automatic && self.lastPresentedVersion != update.version.description {
                        self.lastPresentedVersion = update.version.description
                        self.presentUpdateWindow(automatic: true)
                    } else if showPrompt {
                        self.lastPresentedVersion = update.version.description
                    }
                } else { self.state = .current }
                self.task = nil
            } catch {
                guard let self, !Task.isCancelled, self.revision == token else { return }
                // An intermittent connection must not erase a known update.
                if automatic, case .available = previous { self.state = previous }
                else { self.state = .failed(error.localizedDescription) }
                self.task = nil
            }
        }
    }

    func presentUpdateWindow(automatic: Bool = false) {
        let window: NSPanel
        if let prompt { window = prompt }
        else {
            window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 500, height: 330),
                             styleMask: [.titled, .closable, .utilityWindow],
                             backing: .buffered, defer: false)
            window.title = "J.A.R.V.I.S. Software Update"
            window.isReleasedWhenClosed = false
            window.hidesOnDeactivate = false
            window.contentViewController = NSHostingController(rootView: UpdatePromptView(updater: self))
            window.center()
            prompt = window
        }
        if automatic && !NSApp.isActive {
            window.orderFrontRegardless()
            NSApp.requestUserAttention(.informationalRequest)
        } else {
            window.makeKeyAndOrderFront(nil)
            if !automatic { NSApp.activate() }
        }
    }
    func dismissUpdateWindow() { prompt?.orderOut(nil) }

    func download(_ update: ReleaseUpdate) {
        guard case .available(let offered) = state, offered == update else { return }
        revision = UUID()
        let token = revision, service = service, autoInstall = canAutoInstall
        progress = 0; installNote = nil
        state = .downloading(update)
        task = Task { [weak self] in
            guard let self else { return }
            let artifacts = autoInstall ? [update.delta, update.fullArchive, update.fullArchive == nil ? update.installer : nil].compactMap { $0 } : [update.installer]
            for artifact in artifacts {
                guard !Task.isCancelled, self.revision == token else { return }
                self.transferToken = UUID()
                let attempt = self.transferToken
                self.progress = 0
                self.transferLabel = artifact.filename.hasSuffix(".delta.zip") ? "Downloading changed files" : "Downloading update archive"
                self.state = .downloading(update)
                var downloaded: URL?
                do {
                    let url = try await service.download(artifact, privateCache: autoInstall) { [weak self] received, total in
                        Task { @MainActor [weak self] in
                            guard let self, self.revision == token, self.transferToken == attempt,
                                  case .downloading = self.state, total > 0 else { return }
                            self.progress = max(self.progress, min(1, Double(received) / Double(total)))
                        }
                    }
                    downloaded = url
                    guard !Task.isCancelled, self.revision == token else {
                        if autoInstall { try? FileManager.default.removeItem(at: url) }
                        return
                    }
                    self.progress = 1
                    if !autoInstall {
                        self.state = .downloaded(update, url)
                        self.installNote = "Move JARVIS to a writable Applications folder once to enable automatic updates."
                        self.task = nil
                        return
                    }
                    self.state = .preparing(update)
                    let target = Bundle.main.bundleURL
                    let prepared = try await Task.detached(priority: .userInitiated) {
                        try NativeUpdateInstaller.prepare(installer: url, release: update, target: target, artifact: artifact)
                    }.value
                    try? FileManager.default.removeItem(at: url)
                    self.state = .restarting(update)
                    await self.beforeRestart?()
                    try prepared.launchHelper()
                    self.task = nil
                    NSApp.terminate(nil)
                    return
                } catch {
                    if autoInstall, let downloaded { try? FileManager.default.removeItem(at: downloaded) }
                    guard !Task.isCancelled, self.revision == token else { return }
                    if artifact == update.delta, update.fullArchive != nil {
                        self.installNote = "Incremental update could not be verified. Using the full update archive instead."
                        continue
                    }
                    self.state = .failed(error.localizedDescription)
                    self.task = nil
                    return
                }
            }
        }
    }

    func cancel() {
        guard cancellable else { return }
        let cancelled = state
        revision = UUID(); task?.cancel(); task = nil
        if case .downloading(let update) = cancelled { state = .available(update) }
        else { state = .idle }
    }
    func openInstaller(_ url: URL) {
        guard case .downloaded(let release, let path) = state, path == url else { return }
        revision = UUID()
        let token = revision
        state = .preparing(release)
        task = Task { [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) {
                    try GitHubUpdateService.validateInstaller(at: url, expectedBytes: release.bytes, expectedSHA256: release.sha256)
                }.value
                guard let self, !Task.isCancelled, self.revision == token else { return }
                self.state = .downloaded(release, url); self.task = nil
                self.mountInstaller(url)
            } catch {
                guard let self, !Task.isCancelled, self.revision == token else { return }
                self.state = .failed(error.localizedDescription); self.task = nil
            }
        }
    }
    private func mountInstaller(_ url: URL) {
        if !NSWorkspace.shared.open(url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
    func showInstaller(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

private struct UpdatePromptView: View {
    @ObservedObject var updater: UpdateController
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 40, weight: .light)).foregroundStyle(CommandPalette.gold)
                VStack(alignment: .leading, spacing: 3) {
                    Text(updater.availableVersion == nil ? "Software Update" : "A newer JARVIS is available")
                        .font(.title2.weight(.semibold))
                    Text("Your installed version: \(JARVISIdentity.version)")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            SoftwareUpdatePanel(updater: updater, showPreferences: false)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(updater.availableVersion == nil ? "Close" : "Later") { updater.dismissUpdateWindow() }
                    .disabled(updater.busy)
            }
        }
        .padding(24)
        .frame(width: 500, height: 330)
        .preferredColorScheme(.dark)
    }
}

struct SoftwareUpdatePanel: View {
    @ObservedObject var updater: UpdateController
    var showPreferences = true

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("JARVIS \(JARVISIdentity.version)").font(.headline)
                    Text("GitHub Releases · \(ReleaseArchitecture.current.rawValue)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if updater.busy {
                    if updater.cancellable {
                        Button("Cancel") { updater.cancel() }.buttonStyle(.borderless)
                    }
                } else {
                    Button("Check for updates", systemImage: "arrow.triangle.2.circlepath") { updater.check(showPrompt: false) }
                        .buttonStyle(.bordered)
                }
            }
            switch updater.state {
            case .idle:
                Text("Check for a newer verified release.").font(.caption).foregroundStyle(.secondary)
            case .checking:
                ProgressView("Checking for updates…").controlSize(.small)
            case .current:
                Label("You're up to date.", systemImage: "checkmark.circle")
                    .font(.callout).foregroundStyle(.green)
            case .available(let update):
                Label("Version \(update.version.description) available\(update.isPreview ? " · Preview" : "")", systemImage: "arrow.down.circle")
                    .font(.callout.weight(.medium)).foregroundStyle(CommandPalette.gold)
                Text(updater.canAutoInstall ? "Install in place and restart. Your documents, settings and Keychain entries stay where they are." : "This copy cannot install itself. Download the verified installer to update manually.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button(updater.canAutoInstall ? "Update & Restart" : "Download installer", systemImage: "arrow.down.to.line") { updater.download(update) }
                        .buttonStyle(.borderedProminent)
                    Link("Release notes", destination: update.releaseURL)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: updater.canAutoInstall ? update.preferred.bytes : update.bytes, countStyle: .file))
                        .font(.caption).foregroundStyle(.secondary)
                }
            case .downloading(let update):
                HStack {
                    Text("\(updater.transferLabel) · \(update.version.description)…").font(.callout)
                    Spacer()
                    Text("\(Int(updater.progress * 100))%").monospacedDigit().font(.callout.weight(.medium))
                }
                ProgressView(value: updater.progress).tint(CommandPalette.gold)
                Text(updater.installNote ?? "Verifying downloaded files before installation.").font(.caption).foregroundStyle(.secondary)
            case .preparing(let update):
                ProgressView(value: 1.0).tint(CommandPalette.gold)
                ProgressView("Verifying and preparing \(update.version.description)…").controlSize(.small)
                Text("Download complete. Please keep JARVIS open.").font(.caption).foregroundStyle(.secondary)
            case .restarting(let update):
                ProgressView(value: 1.0).tint(.green)
                Label("Restarting to install \(update.version.description)…", systemImage: "checkmark.shield")
                    .foregroundStyle(.green)
                Text("Your settings and conversations remain in place. macOS may ask again for permissions on unsigned builds.").font(.caption).foregroundStyle(.secondary)
            case .downloaded(let update, let url):
                Label("Verified installer \(update.version.description) downloaded", systemImage: "checkmark.shield")
                    .font(.caption).foregroundStyle(.green)
                if let note = updater.installNote {
                    Text(note).font(.caption).foregroundStyle(.orange).lineLimit(4)
                }
                Text("Quit JARVIS, replace it in Applications, and relaunch.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Open installer") { updater.openInstaller(url) }
                    Button("Show in Finder") { updater.showInstaller(url) }
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange).textSelection(.enabled)
                Link("Manual installation (if needed)", destination: ReleaseUpdateCatalog.releasesPage)
            }
            if let receipt = updater.lastInstallation {
                Label(receipt, systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary)
            }
            if showPreferences {
                Divider()
                Toggle("Automatically check every 15 minutes", isOn: $updater.automaticChecks)
                Toggle("Include pre-releases", isOn: $updater.includePreviews).disabled(updater.busy)
                HStack {
                    Text("Only the public release list is checked; no chat, credentials or device data is uploaded.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Link("All releases", destination: ReleaseUpdateCatalog.releasesPage).font(.caption)
                }
            }
        }
    }
}
