import SwiftUI
import JARVISCore

struct RewindView: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    var body: some View { RewindPanel(center: runtime.rewind, runtime: runtime) }
}

private struct RewindPanel: View {
    @ObservedObject var center: RewindCenter
    @ObservedObject var runtime: AmbientRuntime
    @State private var days: [String] = []
    @State private var day = ""
    @State private var moments: [RewindMoment] = []
    @State private var position = 0.0
    @State private var query = ""
    @State private var results: [RewindMoment]?
    @State private var confirmDay = false
    @State private var confirmAll = false

    private var moment: RewindMoment? {
        guard !moments.isEmpty else { return nil }
        return moments[min(moments.count - 1, max(0, Int(position.rounded())))]
    }
    private func name(_ day: String) -> String {
        RewindTimeline.date(day)?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? day
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let problem = center.problem { Text(problem).foregroundStyle(.orange) }
                timeline
                if let note = center.book.notes.first(where: { $0.day == day }) {
                    section("The day in short") { Text(note.spoken).textSelection(.enabled) }
                }
                suggestions
                habits
                if !days.isEmpty || center.book != RewindBook() {
                    Button("Delete all history…", role: .destructive) { confirmAll = true }
                }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .task(id: center.revision) { await reload() }
        .onChange(of: day) { _, _ in Task { await loadDay() } }
        .confirmationDialog("Delete everything from \(name(day))?", isPresented: $confirmDay) {
            Button("Delete this day", role: .destructive) { center.removeDay(day) }
        } message: { Text("This can't be undone.") }
        .confirmationDialog("Delete all Rewind history, day notes, habits and routines?", isPresented: $confirmAll) {
            Button("Delete all", role: .destructive) { results = nil; center.removeAll() }
        } message: { Text("This can't be undone. Memories you chose to keep stay.") }
    }

    @ViewBuilder private var timeline: some View {
        if days.isEmpty {
            Text(runtime.preferences.rewindEnabled ? "Nothing saved yet" : "Rewind is off").font(.headline)
            Text(runtime.preferences.rewindEnabled ? "Moments show up here as you use the Mac." : "Turn on the Observer and Rewind in Settings to be able to look back through your day.")
                .foregroundStyle(.secondary)
            if !runtime.preferences.rewindEnabled {
                Button("Turn on the Observer and Rewind") { runtime.preferences.observerEnabled = true; runtime.preferences.rewindEnabled = true }.buttonStyle(.borderedProminent)
                Text("The Observer reads the text in the window in front, and Rewind keeps it encrypted on this Mac. Password managers, banking and private browsing are skipped.").font(.callout).foregroundStyle(.secondary)
            }
        } else {
            HStack {
                Picker("Day", selection: $day) { ForEach(days, id: \.self) { Text(name($0)).tag($0) } }.labelsHidden().fixedSize()
                TextField("Search all days", text: $query).textFieldStyle(.roundedBorder).onSubmit(search)
                if results != nil { Button("Clear") { query = ""; results = nil } }
            }
            if let results {
                if results.isEmpty { Text("Nothing found for “\(query)”.").foregroundStyle(.secondary) }
                ForEach(results) { item in
                    MomentCard(moment: item, query: query, showsDay: true) { removed in
                        center.remove(removed); self.results?.removeAll { $0.id == removed.id }
                    }
                }
            } else if let moment {
                if moments.count > 1 {
                    Slider(value: $position, in: 0...Double(moments.count - 1), step: 1) { Text("Time") } minimumValueLabel: {
                        Text(moments[0].at.formatted(date: .omitted, time: .shortened)).font(.caption)
                    } maximumValueLabel: {
                        Text(moments[moments.count - 1].until.formatted(date: .omitted, time: .shortened)).font(.caption)
                    }.labelsHidden()
                    .accessibilityValue("\(moment.at.formatted(date: .omitted, time: .shortened)), \(moment.app)")
                }
                MomentCard(moment: moment, query: "", showsDay: false) { center.remove($0) }
                Button("Delete this day…", role: .destructive) { confirmDay = true }
            }
        }
    }

    @ViewBuilder private var suggestions: some View {
        if !center.book.suggestions.isEmpty {
            section("Worth remembering?") {
                ForEach(center.book.suggestions) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.title).font(.headline)
                        Text(item.content)
                        HStack {
                            Button("Keep") { runtime.keep(item) }.buttonStyle(.borderedProminent)
                            Button("Discard") { center.removeSuggestion(item.id) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var habits: some View {
        let open = center.book.openHabits
        if !open.isEmpty || !center.book.routines.isEmpty {
            section("Habits") {
                ForEach(open) { habit in
                    HStack {
                        Text(habit.sentence)
                        Spacer()
                        Button("Take over") { center.takeOver(habit) }
                        Button("No thanks") { center.dismiss(habit.id) }
                    }
                }
                ForEach(center.book.routines) { routine in
                    HStack {
                        Toggle("Opens \(routine.habit.names) at \(routine.habit.clock)\(routine.habit.weekdaysOnly ? " on weekdays" : "")",
                               isOn: Binding(get: { routine.enabled }, set: { center.setRoutine(routine.id, enabled: $0) }))
                        Spacer()
                        Button("Remove", role: .destructive) { center.removeRoutine(routine.id) }
                    }
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.weight(.semibold))
            content()
        }
    }

    private func reload() async {
        days = await center.days()
        if !days.contains(day) { day = days.first ?? "" } else { await loadDay() }
    }
    private func loadDay() async {
        let wanted = day, loaded = await center.moments(wanted)
        guard wanted == day else { return }
        // Stay on the same moment when new ones arrive.
        let kept = moment.flatMap { old in loaded.firstIndex { $0.at == old.at } }
        moments = loaded
        position = Double(kept ?? max(0, loaded.count - 1))
    }
    private func search() {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { results = nil; return }
        Task { results = await center.search(query, day: query, limit: 20) }
    }
}

private struct MomentCard: View {
    let moment: RewindMoment
    let query: String
    let showsDay: Bool
    let remove: (RewindMoment) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(moment.title.isEmpty ? moment.app : moment.title).font(.headline)
                Spacer()
                Text((showsDay ? moment.at.formatted(.dateTime.weekday().day().month()) + " " : "") + moment.at.formatted(date: .omitted, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            Text(moment.app).font(.caption).foregroundStyle(.secondary)
            let text = query.isEmpty ? String(moment.text.prefix(1200)) : RewindSearch.excerpt(moment, query: query)
            if !text.isEmpty { Text(text).font(.callout).textSelection(.enabled) }
            HStack {
                if let page = moment.page, let url = URL(string: page) { Button("Open page") { openURL(url) } }
                Button("Delete moment", role: .destructive) { remove(moment) }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
}
