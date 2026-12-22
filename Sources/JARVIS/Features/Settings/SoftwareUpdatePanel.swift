import AppKit
import SwiftUI
import JARVISCore
import JARVISServices

@MainActor
final class UpdateController: ObservableObject {
    enum State {
        case idle, checking, current, available(ReleaseUpdate), downloading(ReleaseUpdate)
        case downloaded(ReleaseUpdate, URL), failed(String)
    }
    private let store = NativePreferenceStore()
    private let service = GitHubUpdateService()
    private var task: Task<Void, Never>?
    private var revision = UUID()
    @Published private(set) var state: State = .idle
    @Published var automaticChecks = NativePreferenceStore().automaticUpdateChecks {
        didSet { store.saveAutomaticUpdateChecks(automaticChecks) }
    }
    @Published var includePreviews = NativePreferenceStore().includePreviewUpdates {
        didSet {
            store.saveIncludePreviewUpdates(includePreviews)
            if !busy { state = .idle }
        }
    }

    var busy: Bool {
        switch state {
        case .checking, .downloading: true
        default: false
        }
    }
    var availableVersion: String? {
        if case .available(let release) = state { return release.version.description }
        return nil
    }
    func checkAutomaticallyIfNeeded() {
        guard automaticChecks, !busy,
              store.lastUpdateCheck.map({ Date().timeIntervalSince($0) >= 86_400 }) ?? true else { return }
        check()
    }
    func check() {
        guard !busy else { return }
        revision = UUID()
        let token = revision, previews = includePreviews, service = service
        state = .checking
        store.saveLastUpdateCheck(.now)
        task = Task { [weak self] in
            do {
                let update = try await service.latest(includePreviews: previews)
                guard let self, !Task.isCancelled, self.revision == token else { return }
                if let update { self.state = .available(update) } else { self.state = .current }
                self.task = nil
            } catch {
                guard let self, !Task.isCancelled, self.revision == token else { return }
                self.state = .failed(error.localizedDescription)
                self.task = nil
            }
        }
    }
    func download(_ update: ReleaseUpdate) {
        guard case .available(let offered) = state, offered == update else { return }
        revision = UUID()
        let token = revision, service = service
        state = .downloading(update)
        task = Task { [weak self] in
            do {
                let url = try await service.download(update)
                guard let self, !Task.isCancelled, self.revision == token else { return }
                self.state = .downloaded(update, url)
                self.task = nil
                // Mount the verified DMG only after the user's explicit request.
                self.mountInstaller(url)
            } catch {
                guard let self, !Task.isCancelled, self.revision == token else { return }
                self.state = .failed(error.localizedDescription)
                self.task = nil
            }
        }
    }
    func cancel() {
        guard busy else { return }
        let cancelled = state
        revision = UUID(); task?.cancel(); task = nil
        if case .downloading(let update) = cancelled { state = .available(update) }
        else { state = .idle }
    }
    func openInstaller(_ url: URL) {
        guard case .downloaded(let release, let path) = state, path == url else { return }
        revision = UUID()
        let token = revision
        state = .downloading(release)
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

struct SoftwareUpdatePanel: View {
    @ObservedObject var updater: UpdateController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("JARVIS \(JARVISIdentity.version)").font(.headline)
                    Text("GitHub Releases · \(ReleaseArchitecture.current.rawValue)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if updater.busy {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { updater.cancel() }.buttonStyle(.borderless)
                } else {
                    Button("Check for updates", systemImage: "arrow.triangle.2.circlepath") { updater.check() }
                        .buttonStyle(.borderedProminent)
                }
            }
            switch updater.state {
            case .idle:
                Text("Check for a newer verified installer.").font(.caption).foregroundStyle(.secondary)
            case .checking:
                Text("Checking the official JARVIS repository…").font(.caption).foregroundStyle(.secondary)
            case .current:
                Label("No newer verified installer found for this Mac.", systemImage: "checkmark.circle")
                    .font(.caption).foregroundStyle(.green)
            case .available(let update):
                Label("Version \(update.version.description) available\(update.isPreview ? " · Preview" : "")", systemImage: "arrow.down.circle")
                    .font(.callout.weight(.medium)).foregroundStyle(.cyan)
                HStack {
                    Button("Download & open installer", systemImage: "arrow.down.to.line") { updater.download(update) }
                        .buttonStyle(.borderedProminent)
                    Link("Release notes", destination: update.releaseURL)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: update.bytes, countStyle: .file))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("JARVIS verifies the download's SHA-256 checksum. To install, quit JARVIS and replace the app in Applications.")
                    .font(.caption).foregroundStyle(.secondary)
            case .downloading(let update):
                Text("Preparing and verifying \(update.version.description)…").font(.caption).foregroundStyle(.secondary)
            case .downloaded(let update, let url):
                Label("Verified installer \(update.version.description) downloaded", systemImage: "checkmark.shield")
                    .font(.caption).foregroundStyle(.green)
                Text("Quit JARVIS, drag the new app into Applications, and relaunch. Settings and Keychain use the same app identity.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Open installer") { updater.openInstaller(url) }
                    Button("Show in Finder") { updater.showInstaller(url) }
                }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange).textSelection(.enabled)
            }
            Divider()
            Toggle("Check at launch (at most once a day)", isOn: $updater.automaticChecks)
            Toggle("Include preview releases", isOn: $updater.includePreviews).disabled(updater.busy)
            HStack {
                Text("Only the public release list is checked; no chat, credentials or device data is uploaded.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Link("All releases", destination: ReleaseUpdateCatalog.releasesPage).font(.caption)
            }
        }
    }
}
