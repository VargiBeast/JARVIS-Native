import SwiftUI
import JARVISCore
import JARVISServices

/// Everything about updating, the same in its own window and in Settings.
struct SoftwareUpdatePanel: View {
    @ObservedObject var updater: UpdateController
    var showPreferences = true

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            status
            if let note = updater.note { Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if showPreferences {
                Divider()
                Toggle("Look for updates by itself", isOn: $updater.automaticChecks)
                Toggle("Download new versions ahead of time", isOn: $updater.downloadsUpdates).disabled(!updater.automaticChecks)
                Toggle("Include unfinished test versions", isOn: $updater.includePreviews).disabled(updater.working)
                Text("JARVIS only reads the public list of versions on GitHub. Nothing about you or this Mac is sent, and nothing is installed until you say so. Downloading ahead waits when you are on a phone hotspot.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch updater.state {
        case .idle, .current:
            HStack(spacing: 14) {
                Image(systemName: updater.checking ? "arrow.triangle.2.circlepath" : "checkmark.circle.fill").font(.system(size: 30, weight: .light))
                    .foregroundStyle(updater.checking ? CommandPalette.gold : .green).frame(width: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(updater.checking ? "Looking for updates…" : isCurrent ? "JARVIS is up to date" : "JARVIS \(JARVISIdentity.version)").font(.title3.weight(.semibold))
                    Text("Version \(JARVISIdentity.version)" + (updater.lastCheck.map { " · checked \($0.formatted(.relative(presentation: .named)))" } ?? "")).font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                if updater.checking { ProgressView().controlSize(.small) } else { Button("Check now") { updater.check(showPrompt: false) } }
            }
            if !updater.canAutoInstall { move }
        case .available(let update):
            headline(update, detail: updater.fetched == update.version.description ? "Already downloaded. Installing takes a few seconds." : size(update))
            notes(update.notes)
            if updater.canAutoInstall {
                HStack {
                    Button { updater.install(update) } label: { Text("Update and restart").padding(.horizontal, 8) }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(showPreferences ? nil : .defaultAction)
                    Spacer()
                    Button("Skip this version") { updater.skip() }.buttonStyle(.borderless).foregroundStyle(.secondary)
                }
                Text("Your conversations, settings and keys stay as they are.").font(.callout).foregroundStyle(.secondary)
            } else {
                move
                Button("Download the installer instead") { updater.install(update) }.buttonStyle(.borderless)
            }
        case .working(let update, let step):
            headline(update, detail: step == .download ? updater.pace.line : step == .check ? "Making sure the download is genuine and complete" : "JARVIS closes and comes back by itself")
            HStack(spacing: 0) {
                ForEach(UpdateController.Step.allCases, id: \.rawValue) { each in
                    HStack(spacing: 6) {
                        Image(systemName: each.rawValue < step.rawValue ? "checkmark.circle.fill" : each == step ? "circle.inset.filled" : "circle").foregroundStyle(each.rawValue <= step.rawValue ? CommandPalette.gold : .secondary)
                        Text(each.title).font(.callout).foregroundStyle(each == step ? .primary : .secondary)
                    }
                    if each != UpdateController.Step.allCases.last { Rectangle().fill(.white.opacity(0.14)).frame(height: 1).padding(.horizontal, 10) }
                }
            }.accessibilityElement(children: .combine)
            if step == .download {
                HStack(spacing: 14) {
                    ProgressView(value: updater.pace.share).tint(CommandPalette.gold)
                    Text("\(Int(updater.pace.share * 100))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                    Button("Cancel") { updater.cancel() }
                }
            } else { ProgressView().progressViewStyle(.linear).tint(CommandPalette.gold) }
        case .downloaded(_, let url):
            Label("The installer is in Downloads", systemImage: "checkmark.circle.fill").font(.title3.weight(.semibold))
            Text("Quit JARVIS, open the installer and drag JARVIS to Applications.").foregroundStyle(.secondary)
            Button("Open the installer") { updater.openInstaller(url) }.buttonStyle(.borderedProminent)
        case .failed(let message, let update):
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 26)).foregroundStyle(.orange).frame(width: 38)
                VStack(alignment: .leading, spacing: 4) {
                    Text(update == nil ? "The update didn't go through" : "Version \(update?.version.description ?? "") didn't install").font(.title3.weight(.semibold))
                    Text(message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            }
            HStack {
                Button("Try again") { if let update { updater.install(update) } else { updater.check(showPrompt: false) } }.buttonStyle(.borderedProminent).disabled(updater.checking)
                Link("Download by hand", destination: ReleaseUpdateCatalog.releasesPage)
            }
        }
    }

    private var isCurrent: Bool { if case .current = updater.state { return true }; return false }
    private func size(_ update: ReleaseUpdate) -> String {
        "You have \(JARVISIdentity.version) · " + ByteCountFormatter.string(fromByteCount: updater.canAutoInstall ? update.preferred.bytes : update.bytes, countStyle: .file) + (update.isPreview ? " · test version" : "")
    }
    private func headline(_ update: ReleaseUpdate, detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.down.circle.fill").font(.system(size: 34, weight: .light)).foregroundStyle(CommandPalette.gold).frame(width: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text("JARVIS \(update.version.description)" + (update.notes.first.map { $0.title.isEmpty ? "" : " · " + $0.title } ?? "")).font(.title3.weight(.semibold))
                Text(detail).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
    @ViewBuilder private func notes(_ notes: [ReleaseNotes]) -> some View {
        if !notes.isEmpty {
            ScrollView { ReleaseNotesView(notes: notes).padding(14) }
                .frame(maxHeight: showPreferences ? 240 : .infinity)
                .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
        }
    }
    private var move: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("JARVIS can only update itself from the Applications folder.").foregroundStyle(.secondary)
            Button("Move to Applications and reopen") { updater.moveToApplications() }.buttonStyle(.borderedProminent)
        }
    }
}

struct ReleaseNotesView: View {
    let notes: [ReleaseNotes]
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(notes) { version in
                VStack(alignment: .leading, spacing: 8) {
                    if notes.count > 1 { Text(version.version + (version.title.isEmpty ? "" : " · " + version.title)).font(.headline).foregroundStyle(CommandPalette.gold) }
                    ForEach(Array(version.lines.enumerated()), id: \.offset) { _, line in
                        switch line.kind {
                        case .heading: Text(Self.words(line.text)).font(.headline)
                        case .text: Text(Self.words(line.text)).fixedSize(horizontal: false, vertical: true)
                        case .bullet:
                            HStack(alignment: .firstTextBaseline, spacing: 9) {
                                Circle().fill(CommandPalette.gold).frame(width: 5, height: 5).offset(y: -2)
                                Text(Self.words(line.text)).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    /// Bold and code only. Anything that could be pressed is plain text.
    private static func words(_ text: String) -> AttributedString {
        guard var result = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) else { return AttributedString(text) }
        for run in result.runs where run.link != nil { result[run.range].link = nil }
        return result
    }
}

/// The update window over the main one.
struct UpdateSheet: View {
    @ObservedObject var updater: UpdateController
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Software Update").font(.title2.weight(.semibold))
                Spacer()
                Button(updater.working ? "Hide" : "Later") { updater.window = false }.keyboardShortcut(.cancelAction)
            }
            SoftwareUpdatePanel(updater: updater, showPreferences: false)
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(width: 560, height: updater.update?.notes.isEmpty == false ? 520 : 260)
        .background(.regularMaterial)
    }
}

/// Greets the user once in the new version.
struct UpdatedSheet: View {
    let notes: [ReleaseNotes]
    let close: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 34, weight: .light)).foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 3) {
                    Text("JARVIS is now \(JARVISIdentity.version)").font(.title2.weight(.semibold))
                    Text("Here is what's new.").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            }
            ScrollView { ReleaseNotesView(notes: notes).padding(14) }.background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(24).frame(width: 560, height: 480).background(.regularMaterial)
    }
}
