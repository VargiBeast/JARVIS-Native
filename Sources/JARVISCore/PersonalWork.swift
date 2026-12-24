import Foundation

/// Local commands with explicit, bounded effects. Provider text never enters this parser.
public enum PersonalWorkIntent: Equatable, Sendable {
    case remember(String), recall(String)
    case saveRoutine(String, String), runRoutine(String), routines, removeRoutine(String)
    case reminder(Int, String), watchFile(String), watchCurrent, tasks, cancelTasks, cancelJob(String)
    case meetingBrief, draftMail(String), organizeDownloads, applyDownloads
    case screenHelp

    public static func parse(_ raw: String, now: Date = .now) -> Self? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= 2500 else { return nil }
        text = TextPattern.withoutAddress(text).trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        let command = lower.trimmingCharacters(in: CharacterSet(charactersIn: ".!?"))
        func tail(_ prefix: String) -> String? {
            guard lower.hasPrefix(prefix) else { return nil }
            let value = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        // "Remember when we talked about Oslo?" is a question, not a note.
        if let note = tail("remember that ") ?? tail("remember ") ?? tail("husk at "), !lower.hasSuffix("?"),
           !["remember when ", "remember how ", "remember me"].contains(where: { lower.hasPrefix($0) }) { return .remember(note) }
        if let query = tail("what do you remember about ") ?? tail("hva husker du om ") ?? tail("recall ") {
            return .recall(query.trimmingCharacters(in: CharacterSet(charactersIn: "?")))
        }
        if ["my routines", "show routines", "list routines"].contains(command) { return .routines }
        if let name = tail("forget routine ") ?? tail("delete routine ") { return .removeRoutine(name) }
        if let definition = tail("save routine "), let colon = definition.firstIndex(of: ":") {
            return .saveRoutine(String(definition[..<colon]), String(definition[definition.index(after: colon)...]))
        }
        if let name = tail("start routine ") ?? tail("run routine ") { return .runRoutine(name) }
        if command == "start work mode" || command == "work mode" { return .runRoutine("work") }
        if ["show tasks", "my tasks", "background tasks", "what are you working on", "my reminders", "show my reminders", "what are my reminders", "mine påminnelser", "vis påminnelser", "vis påminnelsene mine"].contains(command) { return .tasks }
        if ["watch this task", "watch this task and tell me when it’s finished", "watch this task and tell me when it's finished", "notify me when this task is finished", "tell me when this task is done"].contains(command) { return .watchCurrent }
        if ["cancel background tasks", "clear pending tasks", "cancel all reminders", "cancel my reminders", "avbryt alle påminnelser", "slett alle påminnelser"].contains(command) { return .cancelTasks }
        if let name = tail("cancel task ") { return .cancelJob(name) }
        if let name = tail("watch downloads for ") ?? tail("watch my downloads for ") { return .watchFile(name) }
        if let match = text.range(of: #"^remind me in [0-9]{1,4} (?:seconds?|minutes?|hours?|days?) to "#, options: [.regularExpression, .caseInsensitive]) {
            let parts = text[match].lowercased().split(separator: " ")
            if parts.count >= 6, let n = Int(parts[3]), n > 0 {
                let unit = parts[4]
                let seconds = n * (unit.hasPrefix("second") ? 1 : unit.hasPrefix("minute") ? 60 : unit.hasPrefix("hour") ? 3600 : 86400)
                let task = String(text[match.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if seconds <= 2_592_000, !task.isEmpty, task.count <= 300 { return .reminder(seconds, task) }
            }
        }
        // "minn meg på å ringe mamma om 20 minutter", "minn meg om 20 minutter på å ringe mamma"
        let units = "(sekund(?:er)?|minutt(?:er)?|min|timer?|dag(?:er)?|seconds?|minutes?|hours?|days?)"
        let spoken = text.trimmingCharacters(in: CharacterSet(charactersIn: ".!? "))
        var spokenReminder: (task: String, amount: String, unit: String)?
        if let m = TextPattern.captures("^minn meg (?:på )?om ([0-9]{1,4}) " + units + " (?:på )?(?:at |å )?(.+)$", in: spoken) {
            spokenReminder = (m[3], m[1], m[2])
        } else if let m = TextPattern.captures("^(?:minn meg på (?:at |å )?|remind me to )(.+) (?:om|in) ([0-9]{1,4}) " + units + "$", in: spoken) {
            spokenReminder = (m[1], m[2], m[3])
        }
        if let found = spokenReminder, let seconds = TextPattern.seconds(found.amount, unit: found.unit),
           seconds <= 2_592_000, found.task.count <= 300 { return .reminder(seconds, found.task) }
        if let timed = ReminderRequest.parse(text, now: now) { return .reminder(timed.seconds, timed.task) }
        if ["organize my downloads", "organize my downloads folder", "organise my downloads", "organise my downloads folder", "preview downloads organization"].contains(command) { return .organizeDownloads }
        if ["apply downloads plan", "organize downloads now"].contains(command) { return .applyDownloads }
        if ["help with my screen", "help me with what's on my screen", "help me with my screen", "what should i do on this screen"].contains(command) { return .screenHelp }
        if (command.hasPrefix("prepare ") || command.hasPrefix("brief me ") || command.hasPrefix("help me prepare ")),
           command.contains("meeting") || command.contains("appointment") { return .meetingBrief }
        if let query = tail("draft a reply to ") ?? tail("draft a response to ") ?? tail("draft an email reply to ") { return .draftMail(query) }
        if command.hasPrefix("find "), command.contains("email"), command.contains("draft a response") || command.contains("draft a reply") { return .draftMail(text) }
        return nil
    }
}

public struct WorkRoutine: Codable, Equatable, Identifiable, Sendable {
    public let name: String
    public let command: String
    public var id: String { name }
    public static func nameKey(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
    public init?(name: String, command: String) {
        let key = Self.nameKey(name)
        let command = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...40).contains(key.count), key.range(of: #"^[a-z0-9][a-z0-9 _-]*$"#, options: .regularExpression) != nil,
              command.count <= 400, CompoundDesktopRequest.commands(for: command) != nil else { return nil }
        self.name = key; self.command = command
    }
    public var valid: Bool { Self(name: name, command: command) != nil }
}

public struct PersonalJob: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case reminder, download }
    public enum State: String, Codable, Sendable { case pending, ready, completed, cancelled, failed }
    public let id: UUID
    public let kind: Kind
    public let title: String
    public let created: Date
    public let due: Date
    public var state: State
    public init(kind: Kind, title: String, due: Date, now: Date = .now) {
        id = UUID(); self.kind = kind; self.title = title; created = now; self.due = due; state = .pending
    }
    public static func safeFilename(_ name: String) -> Bool {
        (1...200).contains(name.count) && name != "." && name != ".." && !name.hasPrefix(".") &&
        !name.contains("/") && !name.contains("\\") && !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    }
    public var valid: Bool {
        !title.isEmpty && title.count <= 300 && created.timeIntervalSince1970.isFinite && due.timeIntervalSince1970.isFinite &&
        due >= created && due.timeIntervalSince(created) <= 2_592_001 && (kind != .download || Self.safeFilename(title))
    }
    public mutating func evaluate(now: Date, fileExists: Bool) {
        guard state == .pending else { return }
        switch kind {
        case .reminder: if now >= due { state = .ready }
        case .download:
            if fileExists { state = .ready }
            else if now >= due { state = .failed }
        }
    }
}

public enum PersonalMailPolicy {
    /// Gmail provider labels are explicit signals, not AI guesses.
    public static func priority(_ rows: [WorkspaceRow], now: Date = .now) -> [WorkspaceRow] {
        rows.filter { $0.unread && $0.important == true && $0.date.map { (0...86400).contains(now.timeIntervalSince($0)) } == true }
    }
    public static func matching(_ rows: [WorkspaceRow], query: String, now: Date = .now, calendar: Calendar = .current) -> [WorkspaceRow] {
        let lower = query.lowercased()
        if lower.contains("yesterday") {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) else { return [] }
            return rows.filter { $0.date.map { calendar.isDate($0, inSameDayAs: yesterday) } == true }
        }
        let target = lower.replacingOccurrences(of: #"^(?:the )?(?:email|message) (?:from|about|with subject) "#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".?!")))
        guard !target.isEmpty else { return [] }
        return rows.filter { [$0.title, $0.sender ?? "", $0.subtitle].contains { $0.localizedCaseInsensitiveContains(target) } }
    }
}

public enum DownloadsGrouping {
    public static func category(_ filename: String) -> String? {
        guard PersonalJob.safeFilename(filename) else { return nil }
        switch (filename as NSString).pathExtension.lowercased() {
        case "pdf", "doc", "docx", "txt", "rtf", "pages", "xlsx", "csv", "pptx", "key", "numbers": return "Documents"
        case "jpg", "jpeg", "png", "heic", "gif", "webp", "tiff": return "Images"
        case "mp4", "mov", "m4v", "mkv", "webm": return "Videos"
        case "mp3", "m4a", "wav", "flac", "aiff": return "Audio"
        case "zip", "tar", "gz", "7z", "rar": return "Archives"
        default: return nil // installers, apps, unfinished downloads, and unknown types stay put
        }
    }
}
