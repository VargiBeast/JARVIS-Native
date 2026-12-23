import SwiftUI
import JARVISCore

enum HomeSection: String, CaseIterable, Identifiable {
    case space, chat, missions, rewind
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .space: "circle.hexagongrid"
        case .chat: "bubble.left.and.bubble.right"
        case .missions: "scope"
        case .rewind: "clock.arrow.circlepath"
        }
    }
    var key: KeyEquivalent {
        switch self { case .space: "1"; case .chat: "2"; case .missions: "3"; case .rewind: "4" }
    }
    static var start: HomeSection { UserDefaults.standard.string(forKey: "jarvis.start.section").flatMap(HomeSection.init) ?? .space }
}

struct PaletteItem: Identifiable {
    let title: String
    let icon: String
    var keywords = ""
    var keys = ""
    let run: () -> Void
    var id: String { title }
}

/// One place to get anywhere: ⌘K, a few letters, Return.
struct CommandPaletteView: View {
    let items: [PaletteItem]
    let ask: (String) -> Void
    let close: () -> Void
    @State private var query = ""
    @State private var selected = 0
    @FocusState private var focused: Bool

    private var results: [PaletteItem] {
        PaletteSearch.rank(query, in: items.map { ($0.title, $0.keywords) }).prefix(9).map { items[$0] }
    }
    private var words: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var count: Int { results.count + (words.isEmpty ? 0 : 1) }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture(perform: close)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(CommandPalette.muted)
                    TextField("Go to, turn on or ask", text: $query)
                        .textFieldStyle(.plain).font(.system(size: 18)).focused($focused)
                        .onSubmit(runSelected)
                        .onKeyPress(.downArrow) { selected = min(max(0, count - 1), selected + 1); return .handled }
                        .onKeyPress(.upArrow) { selected = max(0, selected - 1); return .handled }
                        .onKeyPress(.escape) { close(); return .handled }
                }.padding(16)
                Rectangle().fill(CommandPalette.divider).frame(height: 1)
                VStack(spacing: 2) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                        row(item.title, item.icon, item.keys, index) { close(); item.run() }
                    }
                    if !words.isEmpty { row("Ask JARVIS: \(words)", "sparkles", "", results.count) { close(); ask(words) } }
                }.padding(8)
            }
            .frame(width: 560)
            .background(CommandPalette.elevated, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(CommandPalette.divider))
            .shadow(color: .black.opacity(0.5), radius: 30, y: 12)
            .padding(.top, 90)
        }
        .onAppear { focused = true }
        .onChange(of: query) { _, _ in selected = 0 }
        .accessibilityAddTraits(.isModal)
    }

    private func row(_ title: String, _ icon: String, _ keys: String, _ index: Int, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundStyle(CommandPalette.gold).frame(width: 20)
                Text(title).lineLimit(1)
                Spacer()
                Text(keys).font(.caption).foregroundStyle(CommandPalette.muted)
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(index == selected ? CommandPalette.gold.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { selected = index } }
        .accessibilityAddTraits(index == selected ? .isSelected : [])
    }
    private func runSelected() {
        if selected < results.count { let item = results[selected]; close(); item.run() }
        else if !words.isEmpty { close(); ask(words) }
    }
}

/// Everything new is off until it is chosen here or in Settings.
struct FeatureGuide: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Pick what JARVIS may do. You can change all of it later in Settings.").foregroundStyle(.secondary)
                choice("Observer", "eye", "Follows the window in front, so “that” and “what did I just do” make sense. Private windows are skipped.", $runtime.preferences.observerEnabled)
                choice("Rewind", "clock.arrow.circlepath", "Saves the text you saw, encrypted on this Mac, so you can find it again. Needs the Observer.", $runtime.preferences.rewindEnabled)
                    .disabled(!runtime.preferences.observerEnabled)
                choice("Habits", "repeat", "Notices what you open at the same time every day and offers to do it. Needs the Observer.", $runtime.preferences.habitsEnabled)
                    .disabled(!runtime.preferences.observerEnabled)
                choice("Room listener", "ear", "Knows what a sound was when you ask. The last 20 seconds, never saved.", $runtime.preferences.earsEnabled)
                choice("iPhone and Apple Watch", "iphone", "See missions and ask questions from your paired iPhone.", $runtime.preferences.everywhereEnabled)
                choice("Ghost Mode", "hand.raised", "Shows every action and asks before it happens.", $runtime.preferences.ghostMode)
                Text("Try: “keep an eye on the weather and tell me if it will rain”, “help me focus on the essay for 45 minutes” or “ask the council if I should learn Swift first”. Press ⌘K to get anywhere.")
                    .foregroundStyle(.secondary)
            }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private func choice(_ title: String, _ icon: String, _ text: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon).foregroundStyle(CommandPalette.gold).frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
            }
        }.toggleStyle(.switch)
    }
}

/// Medians measured by this version next to what the user timed in 2.0.1.
struct SpeedPanel: View {
    let speed: SpeedLog
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Speed on this Mac").font(.headline)
            ForEach(["Understanding", "Whole request", "First word"], id: \.self) { SpeedRow(name: $0, median: speed.median($0).map { $0 / 1000 }) }
            Text("Times are the middle of the last 100. Version 2.0.1 had no timer, so time it yourself and type the seconds here to compare. First word counts from the moment you stop talking.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct SpeedRow: View {
    let name: String
    let median: Double?
    @AppStorage private var before: String
    init(name: String, median: Double?) {
        self.name = name; self.median = median
        _before = AppStorage(wrappedValue: "", "jarvis.speed.before." + name)
    }
    private var ratio: String {
        guard let median, median > 0, let old = Double(before.replacingOccurrences(of: ",", with: ".")), old > 0 else { return "—" }
        return String(format: "%.1f×", old / median)
    }
    var body: some View {
        HStack {
            Text(name).frame(width: 120, alignment: .leading)
            Text(median.map { String(format: "%.2f s", $0) } ?? "Not measured yet").monospacedDigit().frame(width: 120, alignment: .leading)
            TextField("2.0.1, seconds", text: $before).textFieldStyle(.roundedBorder).frame(width: 120)
            Text(ratio).monospacedDigit().font(.headline)
        }
    }
}
