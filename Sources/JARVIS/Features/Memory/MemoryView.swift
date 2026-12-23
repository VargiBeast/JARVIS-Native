import SwiftUI
import JARVISCore
import JARVISServices

struct MemoryView: View {
    @EnvironmentObject private var intelligence: ApplicationCore
    @State private var deleting: MemoryItem?
    @State private var title = ""
    @State private var content = ""
    @State private var tier: MemoryTier = .longTerm
    @State private var query = ""
    @State private var showingImporter = false
    @State private var importMessage: String?
    @State private var editingMemory: MemoryItem?
    @State private var editTitle = ""
    @State private var editContent = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("MEMORY")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(1)
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                    Spacer()
                    Button("Import legacy jarvis.db") {
                        showingImporter = true
                    }
                    .buttonStyle(.bordered)
                }

                GlassPanel(
                    cornerRadius: 16,
                    padding: 16,
                    tint: JARVISTheme.Colors.blue.opacity(0.46),
                    glowIntensity: 0.85
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("SAVE MEMORY")
                            .font(.system(size: 11, weight: .semibold))
                            .tracking(0.8)
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        TextField("Title", text: $title)
                            .textFieldStyle(.roundedBorder)
                        TextEditor(text: $content)
                            .frame(minHeight: 90)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(Color.white.opacity(0.04))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Picker("Tier", selection: $tier) {
                            Text("Long-term").tag(MemoryTier.longTerm)
                            Text("Working").tag(MemoryTier.working)
                            Text("Conversation").tag(MemoryTier.conversation)
                        }
                        .pickerStyle(.segmented)
                        HStack {
                            Spacer()
                            Button("Save") {
                                let titleValue = title
                                let contentValue = content
                                let selectedTier = tier
                                Task {
                                    await intelligence.createMemory(
                                        title: titleValue,
                                        content: contentValue,
                                        tier: selectedTier
                                    )
                                    if intelligence.memoryError == nil {
                                        title = ""
                                        content = ""
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                                      content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }

                GlassPanel(
                    cornerRadius: 16,
                    padding: 16,
                    tint: JARVISTheme.Colors.cyan.opacity(0.38),
                    glowIntensity: 0.75
                ) {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Search memories and conversations", text: $query)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: query) { _, newValue in
                                Task { await intelligence.searchMemory(newValue) }
                            }
                            .onSubmit {
                                Task { await intelligence.searchMemory(query) }
                            }
                        if !intelligence.memorySearchResults.isEmpty {
                            ForEach(intelligence.memorySearchResults) { result in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(result.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(JARVISTheme.Colors.textPrimary)
                                    Text(result.snippet)
                                        .font(.system(size: 11))
                                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                                        .lineLimit(3)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("No matches.")
                                .font(.system(size: 12))
                                .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        }
                    }
                }

                if let error = intelligence.memoryError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(JARVISTheme.Colors.statusError)
                }

                if let importMessage {
                    Label(importMessage, systemImage: "arrow.down.doc.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                }

                Text("Long-term notes are recalled automatically when they match the current request. Turn automatic memory off in Settings → Privacy to require the per-note switch. Editing or deleting a note changes what can be recalled. Prior replies may still contain details.")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(MemoryTier.allCases, id: \.self) { tier in
                    memorySection(tier)
                }
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .confirmationDialog("Delete this note permanently?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { item in
            Button("Delete note", role: .destructive) {
                Task { await intelligence.deleteMemory(id: item.id) }
            }
        }
        .fileImporter(
            isPresented: $showingImporter,
            allowedContentTypes: [.data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                guard url.startAccessingSecurityScopedResource() else {
                    importMessage = "The selected database could not be accessed."
                    return
                }
                Task {
                    defer { url.stopAccessingSecurityScopedResource() }
                    if let imported = await intelligence.importLegacyDatabase(at: url) {
                        importMessage = "Imported \(imported.importedConversations) conversations and \(imported.importedMessages) messages; skipped \(imported.skippedDuplicates) duplicates."
                    }
                }
            case .failure(let error):
                importMessage = "Import failed: \(error.localizedDescription)"
            }
        }
    }

    private func memorySection(_ tier: MemoryTier) -> some View {
        let items = intelligence.memories.filter { $0.tier == tier }
        return GlassPanel(
            cornerRadius: 16,
            padding: 16,
            tint: JARVISTheme.Colors.blue.opacity(0.35),
            glowIntensity: 0.72
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text(tierTitle(tier).uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
                if items.isEmpty {
                    Text("No saved items.")
                        .font(.system(size: 12))
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                } else {
                    ForEach(items) { memory in
                        if tier == .longTerm {
                            Toggle("Allow recall · " + memory.title, isOn: Binding(
                                get: { intelligence.approvedNotes.contains(memory.id) },
                                set: { intelligence.setRecall(memory.id, enabled: $0) }
                            ))
                        }
                        MemoryRowView(
                            memory: memory,
                            isEditing: Binding(
                                get: { editingMemory?.id == memory.id },
                                set: { if !$0 { editingMemory = nil } }
                            ),
                            editTitle: $editTitle,
                            editContent: $editContent,
                            onEdit: {
                                editTitle = memory.title
                                editContent = memory.content
                                editingMemory = memory
                            },
                            onSave: {
                                guard var updated = editingMemory else { return }
                                updated.title = editTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                updated.content = editContent.trimmingCharacters(in: .whitespacesAndNewlines)
                                editingMemory = nil
                                Task { await intelligence.updateMemory(updated) }
                            },
                            onDelete: {
                                deleting = memory
                            }
                        )
                    }
                }
            }
        }
    }

    private func tierTitle(_ tier: MemoryTier) -> String {
        switch tier {
        case .conversation: "Conversation memory"
        case .working: "Working memory"
        case .longTerm: "Long-term memory"
        }
    }
}


private struct MemoryRowView: View {
    let memory: MemoryItem
    @Binding var isEditing: Bool
    @Binding var editTitle: String
    @Binding var editContent: String
    let onEdit: () -> Void
    let onSave: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(memory.title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(JARVISTheme.Colors.textPrimary)
            Text(memory.content)
                .font(.system(size: 11.5))
                .foregroundStyle(JARVISTheme.Colors.textSecondary)
            HStack {
                Spacer()
                Button("Edit", action: onEdit)
                    .buttonStyle(.borderless)
                Button("Delete", role: .destructive, action: onDelete)
                    .buttonStyle(.borderless)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .alert("Edit memory", isPresented: $isEditing) {
            TextField("Title", text: $editTitle)
            TextField("Content", text: $editContent)
            Button("Cancel", role: .cancel) {}
            Button("Save", action: onSave)
        }
    }
}
