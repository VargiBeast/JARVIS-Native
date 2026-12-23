import Foundation
import JARVISCore
import JARVISServices

/// Keeps the timeline, habits and day notes. It only listens to the Observer, so the same
/// light, pause and blocked windows apply.
@MainActor
final class RewindCenter: ObservableObject {
    @Published private(set) var book = RewindBook()
    @Published private(set) var problem: String?
    /// Changes whenever something is written or deleted, so an open view can reload.
    @Published private(set) var revision = 0

    private let vault: RewindVault
    private var current: RewindMoment?
    private var tail: Task<Void, Never>?
    private var loaded = false
    private var lastSeen: [String: Date] = [:]
    private var sorting = false

    init(vault: RewindVault = RewindVault()) { self.vault = vault }

    func load(keeping: Int) async {
        await tail?.value
        await vault.prune(keeping: keeping, now: .now)
        if !loaded {
            do { book = try await vault.book() ?? RewindBook(); loaded = true; problem = nil }
            catch { problem = error.localizedDescription; return }
        }
        let before = book
        book.prune(keeping: keeping, now: .now)
        if book != before { save() }
        revision += 1
    }

    // MARK: Timeline

    func saw(_ screen: ScreenContext, page: String?) {
        let now = Date()
        let text = RewindPrivacy.clean(screen.lines), title = RewindPrivacy.hideNumbers(screen.windowTitle), address = RewindPrivacy.page(page)
        if var moment = current, moment.bundleID == screen.bundleID, moment.title == title, moment.page == address, moment.text == text,
           RewindTimeline.dayKey(moment.at) == RewindTimeline.dayKey(now) {
            moment.until = now
            guard now.timeIntervalSince(moment.at) >= 120 else { current = moment; return }
            write(moment)
            moment.id = UUID(); moment.at = now
            current = moment
            return
        }
        flush(until: now)
        current = RewindMoment(at: now, until: now, app: screen.appName, bundleID: screen.bundleID, title: title, page: address, text: text)
    }

    /// Ends the current moment. Without a time it ends when it was last seen.
    func flush(until end: Date? = nil) {
        guard var moment = current else { return }
        current = nil
        // Long gaps mean nobody was looking.
        if let end, end.timeIntervalSince(moment.until) < 60 { moment.until = end }
        write(moment)
    }

    private func write(_ moment: RewindMoment) {
        queue { try await $0.append(moment, day: RewindTimeline.dayKey(moment.at)) }
    }

    private func queue(_ work: @escaping @Sendable (RewindVault) async throws -> Void) {
        let previous = tail, vault = vault
        tail = Task { [weak self] in
            await previous?.value
            do { try await work(vault); self?.revision += 1 }
            catch { self?.problem = error.localizedDescription }
        }
    }

    func days() async -> [String] { await tail?.value; return await vault.days().reversed() }
    func moments(_ day: String) async -> [RewindMoment] {
        await tail?.value
        return (try? await vault.moments(day)) ?? []
    }
    func search(_ query: String, day: String?, limit: Int = 8) async -> [RewindMoment] {
        flush(until: .now)
        await tail?.value
        let all = (try? await vault.moments(from: RewindSearch.interval(day, now: .now))) ?? []
        return RewindSearch.rank(query, in: all, limit: limit)
    }

    /// Text for the main AI.
    func recall(_ query: String, day: String?) async -> String? {
        let found = await search(query, day: day, limit: 6)
        guard !found.isEmpty else { return nil }
        var lines: [String] = []
        if let start = RewindSearch.interval(day, now: .now)?.start, let note = book.notes.first(where: { $0.day == RewindTimeline.dayKey(start) }) {
            lines.append("That day in short: " + note.spoken)
        }
        return (lines + found.map { RewindSearch.describe($0, query: query) }).joined(separator: "\n")
    }

    func remove(_ moment: RewindMoment) {
        let start = moment.at, end = moment.until
        queue { try await $0.remove({ $0.at <= end && $0.until >= start && $0.bundleID == moment.bundleID && $0.title == moment.title }, day: RewindTimeline.dayKey(start)) }
    }
    func removeDay(_ day: String) {
        if let current, RewindTimeline.dayKey(current.at) == day { self.current = nil }
        book.notes.removeAll { $0.day == day }; book.suggestions.removeAll { $0.day == day }
        save()
        queue { try await $0.removeDay(day) }
    }
    /// Removes the timeline, day notes, habits and routines.
    func removeAll() {
        current = nil; lastSeen = [:]; book = RewindBook(); loaded = true; problem = nil
        queue { try await $0.removeAll() }
    }

    private func save() {
        guard loaded else { return }
        let book = book
        queue { try await $0.save(book) }
    }

    // MARK: Habits

    func used(_ app: String, bundleID: String, at now: Date = .now) {
        guard loaded else { return }
        let last = lastSeen[bundleID]
        lastSeen[bundleID] = now
        // Going back and forth is one visit. A new one starts after an hour away.
        guard last.map({ now.timeIntervalSince($0) >= 3600 }) ?? true else { return }
        let visit = HabitVisit(app: app, bundleID: bundleID, at: now)
        guard !book.visits.contains(where: { $0.bundleID == bundleID && $0.day == visit.day && abs($0.minute - visit.minute) < 60 }) else { return }
        book.visits.append(visit); save()
    }
    func takeOver(_ habit: Habit) {
        guard !book.routines.contains(where: { $0.id == habit.id }) else { return }
        // The user has usually opened these already today.
        book.routines.append(.init(habit: habit, lastRun: RewindTimeline.dayKey(.now))); save()
    }
    func dismiss(_ id: String) { book.dismissed.insert(id); save() }
    func setRoutine(_ id: String, enabled: Bool) {
        guard let index = book.routines.firstIndex(where: { $0.id == id }) else { return }
        book.routines[index].enabled = enabled; save()
    }
    func removeRoutine(_ id: String) { book.routines.removeAll { $0.id == id }; dismiss(id) }
    func dueRoutine(_ now: Date = .now) -> Routine? {
        guard let index = book.routines.firstIndex(where: { $0.isDue(now) }) else { return nil }
        book.routines[index].lastRun = RewindTimeline.dayKey(now); save()
        return book.routines[index]
    }

    // MARK: Night sorting

    /// Sorts the latest finished day once. The model runs on this Mac only.
    func sortDay(using model: ((String) async -> String?)?) async {
        guard loaded, !sorting else { return }
        sorting = true
        defer { sorting = false }
        await tail?.value
        let today = RewindTimeline.dayKey(.now)
        guard let day = await vault.days().last(where: { $0 < today }), !book.notes.contains(where: { $0.day == day }) else { return }
        let moments = (try? await vault.moments(day)) ?? []
        let digest = NightSort.digest(moments)
        var result: (note: DayNote, suggestions: [MemorySuggestion])?
        if let model, !digest.isEmpty, let reply = await model(digest) { result = NightSort.parse(reply, day: day) }
        guard !Task.isCancelled else { return }
        let note = result?.note ?? NightSort.plain(moments, day: day) ?? DayNote(day: day, summary: "Not much happened on the Mac.", shown: true)
        // The day may have been deleted while the model was working.
        guard await vault.days().contains(day), !book.notes.contains(where: { $0.day == day }) else { return }
        book.notes.append(note)
        let known = Set(book.suggestions.map { $0.title.lowercased() })
        book.suggestions += (result?.suggestions ?? []).filter { !known.contains($0.title.lowercased()) }
        save()
    }
    var unseenNote: DayNote? { book.notes.last { !$0.shown } }
    func markNotesSeen() {
        guard book.notes.contains(where: { !$0.shown }) else { return }
        for index in book.notes.indices { book.notes[index].shown = true }
        save()
    }
    func removeSuggestion(_ id: UUID) { book.suggestions.removeAll { $0.id == id }; save() }
}
