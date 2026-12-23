import Foundation
import Testing
@testable import JARVISCore
import JARVISServices

private let digestFixture = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

private func releaseFixture(_ tag: String, preview: Bool = false, draft: Bool = false,
                            architecture: String = "arm64", digest: String? = "sha256:" + digestFixture,
                            url: String? = nil, size: Int64 = 3) -> [String: Any] {
    let filename = "JARVIS-\(tag.dropFirst())-\(architecture).dmg"
    var asset: [String: Any] = [
        "name": filename, "size": size,
        "browser_download_url": url ?? "https://github.com/VargiBeast/JARVIS-Native/releases/download/\(tag)/\(filename)"
    ]
    if let digest { asset["digest"] = digest }
    return ["tag_name": tag, "draft": draft, "prerelease": preview, "assets": [asset]]
}

@Test func releaseVersionsCompareNumbersAndRejectNonReleaseTags() throws {
    let older = try #require(ReleaseVersion("v1.9.0"))
    let newer = try #require(ReleaseVersion("1.10.0"))
    #expect(newer > older)
    #expect(ReleaseVersion("v1.0.0-beta") == nil)
    #expect(ReleaseVersion("v1.0") == nil)
    #expect(ReleaseVersion("v01.0.0") == nil)
    #expect(ReleaseVersion("v-1.0.0") == nil)
    #expect(ReleaseVersion("v1..0") == nil)
}

@Test func releaseCatalogFiltersPreviewsDraftsAndOtherArchitectures() throws {
    let data = try JSONSerialization.data(withJSONObject: [
        releaseFixture("v2.0.0", draft: true),
        releaseFixture("v1.10.0", preview: true),
        releaseFixture("v1.9.0", architecture: "x86_64"),
        releaseFixture("v1.8.0"),
        releaseFixture("v1.1.0"),
        releaseFixture("v1.0.0")
    ])
    let installed = try #require(ReleaseVersion("1.0.0"))
    let stableCandidate = try ReleaseUpdateCatalog.latest(from: data, installed: installed, architecture: .arm64, includePreviews: false)
    let stable = try #require(stableCandidate)
    #expect(stable.version.description == "1.8.0")
    #expect(!stable.isPreview)
    let previewCandidate = try ReleaseUpdateCatalog.latest(from: data, installed: installed, architecture: .arm64, includePreviews: true)
    let preview = try #require(previewCandidate)
    #expect(preview.version.description == "1.10.0")
    #expect(preview.isPreview)
    #expect(preview.sha256 == digestFixture)
    #expect(preview.filename == "JARVIS-1.10.0-arm64.dmg")
}

@Test func releaseCatalogRejectsUntrustedURLsMissingDigestsAndDowngrades() throws {
    let data = try JSONSerialization.data(withJSONObject: [
        releaseFixture("v2.0.0", url: "https://github.com.example.org/releases/JARVIS.dmg"),
        releaseFixture("v1.9.0", url: "https://github.com/other/other/releases/download/v1.9.0/JARVIS-1.9.0-arm64.dmg"),
        releaseFixture("v1.8.0", digest: nil),
        releaseFixture("v1.7.0", digest: "sha256:not-a-hash"),
        releaseFixture("v1.6.0", size: 0),
        releaseFixture("v1.5.0", size: ReleaseUpdateCatalog.maximumInstallerBytes + 1),
        releaseFixture("v1.0.0"),
        releaseFixture("v0.9.0")
    ])
    let installed = try #require(ReleaseVersion("1.0.0"))
    let result = try ReleaseUpdateCatalog.latest(from: data, installed: installed, architecture: .arm64, includePreviews: true)
    #expect(result == nil)
}

@Test func updateInstallerVerificationRefusesTamperedBytesAndSize() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("jarvis-update-test-\(UUID().uuidString).dmg")
    defer { try? FileManager.default.removeItem(at: url) }
    try Data("abc".utf8).write(to: url)
    try GitHubUpdateService.validateInstaller(at: url, expectedBytes: 3, expectedSHA256: digestFixture)
    #expect(throws: UpdateDownloadError.self) {
        try GitHubUpdateService.validateInstaller(at: url, expectedBytes: 4, expectedSHA256: digestFixture)
    }
    try Data("xyz".utf8).write(to: url)
    #expect(throws: UpdateDownloadError.self) {
        try GitHubUpdateService.validateInstaller(at: url, expectedBytes: 3, expectedSHA256: digestFixture)
    }
}

@Test func softwareUpdatePreferencesPersist() throws {
    let suite = "jarvis.tests.updater.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let initial = NativePreferenceStore(defaults: defaults)
    #expect(initial.automaticUpdateChecks)
    initial.saveAutomaticUpdateChecks(false)
    #expect(!NativePreferenceStore(defaults: defaults).automaticUpdateChecks)
    #expect(!initial.includePreviewUpdates)
    let time = Date(timeIntervalSince1970: 1_700_000_000)
    initial.saveAutomaticUpdateChecks(true)
    initial.saveIncludePreviewUpdates(false)
    initial.saveLastUpdateCheck(time)
    let reloaded = NativePreferenceStore(defaults: defaults)
    #expect(reloaded.automaticUpdateChecks)
    #expect(!reloaded.includePreviewUpdates)
    #expect(reloaded.lastUpdateCheck == time)
}

@Test func automaticInstallerRestrictsDestinationToApplications() {
    let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
    #expect(NativeUpdateInstaller.acceptsDestination(URL(fileURLWithPath: "/Applications/JARVIS.app"), home: home))
    #expect(NativeUpdateInstaller.acceptsDestination(URL(fileURLWithPath: "/Users/tester/Applications/JARVIS.app"), home: home))
    #expect(!NativeUpdateInstaller.acceptsDestination(URL(fileURLWithPath: "/Applications/Other.app"), home: home))
    #expect(!NativeUpdateInstaller.acceptsDestination(URL(fileURLWithPath: "/Volumes/JARVIS/JARVIS.app"), home: home))
    #expect(!NativeUpdateInstaller.acceptsDestination(URL(fileURLWithPath: "/Users/tester/Downloads/JARVIS.app"), home: home))
    #expect(!NativeUpdateInstaller.acceptsDestination(URL(fileURLWithPath: "/Applications/Other/JARVIS.app"), home: home))
    #expect(!NativeUpdateInstaller.acceptsDestination(URL(string: "https://example.com/Applications/JARVIS.app")!, home: home))
}

@Test func updateCatalogPrefersMatchingSmallerDeltaAndKeepsFullFallback() throws {
    var fixture = releaseFixture("v1.0.6", size: 1000)
    var assets = try #require(fixture["assets"] as? [[String: Any]])
    func asset(_ name: String, size: Int64) -> [String: Any] {
        ["name": name, "size": size, "digest": "sha256:" + digestFixture,
         "browser_download_url": "https://github.com/VargiBeast/JARVIS-Native/releases/download/v1.0.6/" + name]
    }
    assets.append(asset("JARVIS-1.0.6-arm64.zip", size: 900))
    assets.append(asset("JARVIS-1.0.6-arm64-from-1.0.5.delta.zip", size: 200))
    fixture["assets"] = assets
    let data = try JSONSerialization.data(withJSONObject: [fixture])
    let installed = try #require(ReleaseVersion("1.0.5"))
    let result = try ReleaseUpdateCatalog.latest(from: data, installed: installed, architecture: .arm64, includePreviews: false)
    let update = try #require(result)
    #expect(update.preferred.filename.hasSuffix(".delta.zip"))
    #expect(update.fullArchive?.bytes == 900)
    let older = try #require(ReleaseVersion("1.0.4"))
    let other = try ReleaseUpdateCatalog.latest(from: data, installed: older, architecture: .arm64, includePreviews: false)
    #expect(other?.delta == nil)
    #expect(other?.preferred.filename == "JARVIS-1.0.6-arm64.zip")
}

@Test func deltaApplicationChangesOnlyListedFilesAndRefusesTraversal() throws {
    // Resolve /var -> /private/var on macOS before path validation.
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent(UUID().uuidString)
    let candidate = root.appendingPathComponent("candidate")
    let extracted = root.appendingPathComponent("delta")
    let fm = FileManager.default
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: candidate.appendingPathComponent("Contents"), withIntermediateDirectories: true)
    try fm.createDirectory(at: extracted.appendingPathComponent("files/Contents"), withIntermediateDirectories: true)
    for name in ["same", "change", "remove"] {
        try Data("old".utf8).write(to: candidate.appendingPathComponent("Contents/" + name))
    }
    try Data("new".utf8).write(to: extracted.appendingPathComponent("files/Contents/change"))
    let manifest = extracted.appendingPathComponent("manifest.json")
    try Data(#"{"base":"1.0.4","target":"1.0.5","removed":["Contents/remove"],"changed":["Contents/change"]}"#.utf8).write(to: manifest)
    try NativeUpdateInstaller.applyDelta(extracted: extracted, candidate: candidate, base: "1.0.4", version: "1.0.5")
    let unchanged = try Data(contentsOf: candidate.appendingPathComponent("Contents/same"))
    let changed = try Data(contentsOf: candidate.appendingPathComponent("Contents/change"))
    #expect(unchanged == Data("old".utf8))
    #expect(changed == Data("new".utf8))
    #expect(!fm.fileExists(atPath: candidate.appendingPathComponent("Contents/remove").path))
    try Data(#"{"base":"1.0.4","target":"1.0.5","removed":["Contents/../outside"],"changed":[]}"#.utf8).write(to: manifest)
    #expect(throws: NativeUpdateError.self) {
        try NativeUpdateInstaller.applyDelta(extracted: extracted, candidate: candidate, base: "1.0.4", version: "1.0.5")
    }
}
