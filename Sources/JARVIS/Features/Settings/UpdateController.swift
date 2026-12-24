import AppKit
import SwiftUI
import JARVISCore
import JARVISServices

/// Finds, fetches and installs new versions. Checking never hides a version that was already found,
/// and every way an update can stop ends in a sentence and a button.
@MainActor
final class UpdateController: ObservableObject {
    enum Step: Int, CaseIterable {
        case download, check, restart
        var title: String { ["Download", "Safety check", "Restart"][rawValue] }
    }
    enum State {
        case idle, current, available(ReleaseUpdate), working(ReleaseUpdate, Step)
        /// This copy can't replace itself, so the installer is in Downloads.
        case downloaded(ReleaseUpdate, URL)
        case failed(String, ReleaseUpdate?)
    }
    private let store = NativePreferenceStore()
    private let service = GitHubUpdateService()
    private var task: Task<Void, Never>?
    private var checkTask: Task<Void, Never>?
    private var quietTask: Task<Void, Never>?
    private var automaticTask: Task<Void, Never>?
    private var revision = UUID()
    /// Saves everything and closes what keeps macOS from quitting the app.
    var beforeRestart: (@MainActor () async -> Void)?
    var onNewVersion: (@MainActor () -> Void)?

    @Published private(set) var state: State = .idle
    @Published private(set) var checking = false
    @Published private(set) var pace = TransferPace()
    /// The new version is on this Mac already, so installing takes seconds.
    @Published private(set) var fetched: String?
    @Published private(set) var lastCheck = NativePreferenceStore().lastUpdateCheck
    @Published private(set) var note: String?
    @Published var window = false
    /// Set after an update, until the user has seen what is new.
    @Published private(set) var finished: [ReleaseNotes]?

    @Published var automaticChecks = NativePreferenceStore().automaticUpdateChecks {
        didSet { store.saveAutomaticUpdateChecks(automaticChecks); if automaticChecks { checkAutomaticallyIfNeeded() } }
    }
    @Published var downloadsUpdates = NativePreferenceStore().downloadsUpdates {
        didSet { store.saveDownloadsUpdates(downloadsUpdates); if downloadsUpdates { fetchQuietly() } else { quietTask?.cancel(); quietTask = nil } }
    }
    @Published var includePreviews = NativePreferenceStore().includePreviewUpdates {
        didSet { store.saveIncludePreviewUpdates(includePreviews); if !working { state = .idle; check(showPrompt: false) } }
    }

    var working: Bool { if case .working = state { return true }; return false }
    var cancellable: Bool { if case .working(_, .download) = state { return true }; return false }
    var update: ReleaseUpdate? {
        switch state {
        case .available(let update), .working(let update, _), .downloaded(let update, _): return update
        case .failed(_, let update): return update
        case .idle, .current: return nil
        }
    }
    /// Shown in the top bar, unless the user skipped this version.
    var badge: String? {
        guard let update, update.version.description != store.skippedUpdate || working else { return nil }
        if case .working(_, let step) = state { return step == .download ? "\(Int(pace.share * 100))%" : "Updating…" }
        return fetched == update.version.description ? "Restart to update" : "Update \(update.version.description)"
    }
    var canAutoInstall: Bool { NativeUpdateInstaller.canInstall() }

    // MARK: Checking

    func startAutomaticChecks() {
        guard automaticTask == nil else { return }
        NativeUpdateInstaller.cleanLeftovers()
        checkAutomaticallyIfNeeded(always: true)
        automaticTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(900), tolerance: .seconds(60)) } catch { break }
                guard let self else { break }
                self.checkAutomaticallyIfNeeded()
            }
        }
    }
    func stopAutomaticChecks() {
        automaticTask?.cancel(); automaticTask = nil
        checkTask?.cancel(); checkTask = nil; checking = false
        quietTask?.cancel(); quietTask = nil
        cancel()
    }
    func checkAutomaticallyIfNeeded(always: Bool = false) {
        let due = store.lastUpdateCheck.map { Date().timeIntervalSince($0) >= 3600 || $0 > Date() } ?? true
        guard automaticChecks, !working, due || always && update == nil else { return }
        if case .downloaded = state { return }
        check(showPrompt: false, automatic: true)
    }
    func check(showPrompt: Bool = true, automatic: Bool = false) {
        if showPrompt { window = true }
        guard !working, !checking else { return }
        checking = true; note = nil
        let previews = includePreviews, service = service
        checkTask = Task { [weak self] in
            do {
                // The screen check pretends to be an older version, to see the news page. Installing still checks the real one.
                let pretend = UserDefaults.standard.string(forKey: "jarvis.start.pretendVersion")
                let found = try await service.latest(installed: pretend ?? JARVISIdentity.version, architecture: pretend == nil ? .current : .arm64, includePreviews: previews)
                guard let self, !Task.isCancelled else { return }
                self.checking = false; self.checkTask = nil
                self.store.saveLastUpdateCheck(.now); self.lastCheck = .now
                guard !self.working else { return }
                guard let found else { self.state = .current; self.fetched = nil; GitHubUpdateService.cleanCache(); return }
                // Asking for updates by hand brings a skipped version back.
                if !automatic, self.store.skippedUpdate != nil { self.store.saveSkippedUpdate(nil) }
                self.state = .available(found)
                Self.trace("found \(found.version), \(found.preferred.filename), can install: \(self.canAutoInstall)")
                let version = found.version.description
                if self.store.skippedUpdate != version {
                    if self.store.announcedUpdate != version { self.store.saveAnnouncedUpdate(version); self.onNewVersion?() }
                    self.fetchQuietly()
                }
            } catch {
                Self.trace("check failed: \(error)")
                guard let self, !Task.isCancelled else { return }
                self.checking = false; self.checkTask = nil
                // A missed connection must not erase a version that was already found, or nag about it.
                if self.working || self.update != nil { self.note = automatic ? nil : Self.explain(error) }
                else if !automatic { self.state = .failed(Self.explain(error), nil) }
            }
        }
    }

    /// Fetches the new version ahead of time, so the user only has to say when.
    private func fetchQuietly() {
        guard downloadsUpdates, canAutoInstall, quietTask == nil, case .available(let update) = state else { return }
        let version = update.version.description, artifact = update.preferred, service = service
        guard fetched != version else { return }
        quietTask = Task { [weak self] in
            // Reading a large file to check it is not work for the interface.
            let done = await Task.detached(priority: .utility) { () -> Bool in
                GitHubUpdateService.cleanCache(keeping: [artifact.filename])
                do { _ = try await service.download(artifact, quiet: true) { done, total in if done == total { Self.trace("fetched \(done) bytes") } }; return true }
                catch { Self.trace("download failed: \(error)"); return false }
            }.value
            guard let self, !Task.isCancelled else { return }
            self.quietTask = nil
            if done, self.update?.version == update.version { self.fetched = version }
        }
    }

    // MARK: Installing

    func install(_ update: ReleaseUpdate) {
        guard !working else { return }
        revision = UUID(); quietTask?.cancel(); quietTask = nil
        let token = revision, service = service, automatic = canAutoInstall
        pace = TransferPace(); note = nil
        state = .working(update, .download)
        let artifacts = automatic ? [update.delta, update.fullArchive, update.fullArchive == nil ? update.installer : nil].compactMap { $0 } : [update.installer]
        task = Task { [weak self] in
            for (index, artifact) in artifacts.enumerated() {
                guard let self, !Task.isCancelled, self.revision == token else { return }
                self.pace = TransferPace()
                self.state = .working(update, .download)
                do {
                    let url = try await service.download(artifact, privateCache: automatic) { [weak self] received, total in
                        let now = ProcessInfo.processInfo.systemUptime
                        Task { @MainActor [weak self] in
                            guard let self, self.revision == token, self.cancellable else { return }
                            self.pace.note(received, of: total, at: now)
                        }
                    }
                    guard !Task.isCancelled, self.revision == token else { return }
                    if !automatic { self.state = .downloaded(update, url); self.task = nil; return }
                    self.state = .working(update, .check)
                    let target = Bundle.main.bundleURL
                    let prepared = try await Task.detached(priority: .userInitiated) {
                        try NativeUpdateInstaller.prepare(installer: url, release: update, target: target, artifact: artifact)
                    }.value
                    self.state = .working(update, .restart)
                    self.store.savePendingUpdateNotes(update.notes)
                    self.window = false
                    await self.beforeRestart?()
                    try prepared.launchHelper()
                    self.quit()
                    return
                } catch {
                    guard !Task.isCancelled, self.revision == token else { return }
                    // The small package is a shortcut. The full one always works.
                    if index + 1 < artifacts.count { self.note = "The small update didn't fit this copy, so I'm getting the full one."; continue }
                    self.state = .failed(Self.explain(error), update)
                    self.task = nil
                }
            }
        }
    }

    /// An open sheet makes macOS refuse to quit, and then the update never happens.
    private func quit() {
        for window in NSApp.windows {
            for sheet in window.sheets { sheet.preventsApplicationTerminationWhenModal = false; window.endSheet(sheet) }
            window.preventsApplicationTerminationWhenModal = false
        }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            NSApp.terminate(nil)
            // Everything is saved, and the helper is waiting for this process to end.
            try? await Task.sleep(for: .seconds(5))
            exit(0)
        }
    }

    func cancel() {
        guard cancellable, let update else { return }
        revision = UUID(); task?.cancel(); task = nil
        state = .available(update)
    }
    func skip() {
        guard let update, !working else { return }
        store.saveSkippedUpdate(update.version.description)
        window = false
        objectWillChange.send()
    }
    func openInstaller(_ url: URL) {
        if !NSWorkspace.shared.open(url) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
    /// Puts this copy in Applications and continues from there.
    func moveToApplications() {
        guard !working else { return }
        note = "Moving JARVIS to Applications…"
        Task { [weak self] in
            do {
                let target = try await Task.detached(priority: .userInitiated) { try NativeUpdateInstaller.moveToApplications() }.value
                guard let self else { return }
                await self.beforeRestart?()
                let options = NSWorkspace.OpenConfiguration()
                options.createsNewApplicationInstance = true
                _ = try await NSWorkspace.shared.openApplication(at: target, configuration: options)
                self.quit()
            } catch { self?.note = "I couldn't move JARVIS. Drag it to Applications in Finder instead. (\(error.localizedDescription))" }
        }
    }

    // MARK: After the restart

    func recordSuccessfulInstallation() {
        finished = store.pendingUpdateNotes
        store.savePendingUpdateNotes([]); store.saveSkippedUpdate(nil)
        GitHubUpdateService.cleanCache()
        state = .current
    }
    func recordFailedInstallation(_ failure: UpdateFailure) {
        store.savePendingUpdateNotes([])
        state = .failed(failure.message + " Nothing was lost, and you are still on \(JARVISIdentity.version).", nil)
        window = true
    }
    func seen() { finished = nil }

    /// Only for the update test, which starts the app with this flag.
    nonisolated private static func trace(_ text: String) {
        guard UserDefaults.standard.bool(forKey: "jarvis.start.trace") else { return }
        FileHandle.standardError.write(Data(("update " + text + "\n").utf8))
    }

    static func explain(_ error: Error) -> String {
        if let known = error as? URLError {
            switch known.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: return "There is no internet connection right now."
            case .timedOut: return "The connection was too slow. Try again in a moment."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return "GitHub, where updates come from, can't be reached right now."
            default: return "The download was interrupted. Try again."
            }
        }
        if case .serviceStatus(let code)? = error as? UpdateDownloadError, code == 403 || code == 429 { return "GitHub has had too many questions from this network. Try again in an hour." }
        return error.localizedDescription
    }
}
