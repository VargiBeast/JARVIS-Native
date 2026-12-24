import Foundation
import Testing
@testable import JARVISCore

@Test func releaseTextBecomesPlainNews() {
    let body = """
    **Signed with the persistent JARVIS identity. Not Apple-notarized. Updates keep the same designated requirement.**

    # JARVIS 3.2.0: Aware

    Steered in code.
    - **Draws for real.** See [the guide](https://example.com/x) and ![pic](https://example.com/p.png)
    ## More
    1. One <script>x</script>
    ```
    rm -rf
    ```
    """
    let notes = ReleaseNotes(version: "3.2.0", body: body)
    #expect(notes.title == "Aware" && notes.lines.map(\.kind) == [.text, .bullet, .heading, .bullet])
    #expect(notes.lines[1].text == "**Draws for real.** See the guide and" && notes.lines[3].text == "One x", "\(notes.lines)")
    #expect(ReleaseNotes(version: "1.0.0", body: "").lines.isEmpty)
}

@Test func skippedVersionsAreAllInTheNews() throws {
    func release(_ version: String, preview: Bool = false) -> [String: Any] {
        let name = "JARVIS-\(version)-arm64.dmg"
        return ["tag_name": "v" + version, "draft": false, "prerelease": preview, "body": "# JARVIS \(version): T\(version)\n- New in \(version)", "assets": [["name": name, "size": 5, "digest": "sha256:" + String(repeating: "a", count: 64),
            "browser_download_url": "https://github.com/VargiBeast/JARVIS-Native/releases/download/v\(version)/\(name)"]]]
    }
    let data = try JSONSerialization.data(withJSONObject: [release("3.1.0"), release("3.3.0"), release("3.4.0", preview: true), release("3.2.0"), release("3.0.0")])
    let installed = try #require(ReleaseVersion("3.1.0"))
    let found = try ReleaseUpdateCatalog.latest(from: data, installed: installed, architecture: .arm64, includePreviews: false)
    let update = try #require(found)
    #expect(update.version.description == "3.3.0" && update.notes.map(\.version) == ["3.3.0", "3.2.0"])
}

@Test func transfersShowSpeedAndTimeLeft() {
    var pace = TransferPace()
    for second in 0...10 { pace.note(Int64(second) * 2_000_000, of: 92_000_000, at: Double(second)) }
    #expect(abs(pace.speed - 2_000_000) < 1 && abs(pace.share - 20.0 / 92) < 0.001 && pace.secondsLeft == 36)
    #expect(pace.line == "20.0 of 92.0 MB · 2.0 MB/s · 36 s left", "\(pace.line)")
    // Starting over does not give a negative speed.
    pace.note(0, of: 92_000_000, at: 11); pace.note(1_000_000, of: 92_000_000, at: 12)
    #expect(pace.speed > 0)
}

@Test func failedUpdatesAndSpokenRequestsAreUnderstood() {
    #expect(UpdateFailure.read(["JARVIS", "--jarvis-update-failed", "launch"]) == .launch && UpdateFailure.read(["JARVIS", "--jarvis-update-failed", "<b>"]) == nil && UpdateFailure.read(["JARVIS", "--jarvis-update-failed"]) == nil)
    for text in ["check for updates", "update yourself", "can you update jarvis", "oppdater deg selv", "er det noen oppdateringer", "is there a new version"] { #expect(RequestBrief.asksForUpdate(text), "\(text)") }
    for text in ["update my calendar", "update the essay", "check for updates in my mail", "open the app store"] { #expect(!RequestBrief.asksForUpdate(text), "\(text)") }
}
