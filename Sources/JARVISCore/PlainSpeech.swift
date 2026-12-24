import Foundation

/// "Stop" has to work in every wording, everywhere in the app.
public enum StopSpeech {
    private static let everything: Set<String> = ["stop", "cancel", "emergency stop", "stop it", "stop that", "stop now", "stop everything", "stop all", "abort",
        "stopp", "avbryt", "nødstopp", "stopp det", "stopp nå", "stopp alt", "avbryt alt", "hold opp", "stans"]
    private static let quiet: Set<String> = ["stop talking", "be quiet", "quiet", "shut up", "hush", "silence", "stop speaking",
        "stopp å snakke", "slutt å snakke", "vær stille", "ti stille", "stille", "hysj"]
    private static func plain(_ raw: String) -> String {
        guard raw.count < 80 else { return "" }
        let text = TextPattern.withoutPoliteness(raw).lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        // "Stop, stop!" is one stop.
        let parts = Set(text.split { ",.! ".contains($0) }.map(String.init))
        return parts.count == 1 ? parts.first ?? text : text
    }
    /// End everything JARVIS is doing.
    public static func isStop(_ raw: String) -> Bool { everything.contains(plain(raw)) }
    /// Only end the voice. The work goes on.
    public static func isQuiet(_ raw: String) -> Bool { quiet.contains(plain(raw)) }
}

/// Amounts and lengths of time the way people say them, in English and Norwegian.
public enum SpokenDuration {
    private static let words: [String: Int] = [
        "a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
        "fifteen": 15, "twenty": 20, "twenty five": 25, "twenty-five": 25, "thirty": 30, "forty": 40, "forty five": 45, "forty-five": 45, "fifty": 50, "sixty": 60, "ninety": 90,
        "en": 1, "ett": 1, "et": 1, "to": 2, "tre": 3, "fire": 4, "fem": 5, "seks": 6, "sju": 7, "syv": 7, "åtte": 8, "ni": 9, "ti": 10, "elleve": 11, "tolv": 12,
        "femten": 15, "tjue": 20, "tjuefem": 25, "tretti": 30, "førti": 40, "førtifem": 45, "femti": 50, "seksti": 60, "nitti": 90]
    private static let whole: [String: Int] = [
        "half an hour": 1800, "a half hour": 1800, "half hour": 1800, "en halvtime": 1800, "halvtime": 1800, "en halv time": 1800, "halv time": 1800,
        "an hour and a half": 5400, "one and a half hours": 5400, "halvannen time": 5400, "en og en halv time": 5400,
        "a quarter of an hour": 900, "quarter of an hour": 900, "et kvarter": 900, "kvarter": 900, "half a minute": 30, "et halvt minutt": 30]
    private static func either(_ values: [String]) -> String {
        "(?:" + values.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|") + ")"
    }
    static let number = "(?:[0-9]{1,4}|" + either(Array(words.keys)) + ")"
    private static let unit = "(?:seconds?|secs?|sekund(?:er)?|sek|minutes?|mins?|minutt(?:er)?|hours?|hrs?|timer?|days?|dag(?:er)?|[smhtd])(?![\\p{L}\\p{N}])"
    private static let part = number + "[ -]?" + unit
    /// A length of time inside a longer sentence. It has no capture groups of its own.
    static let pattern = "(?:" + either(Array(whole.keys)) + "|" + part + "(?:,? (?:and |og )?" + part + ")*)"

    static func value(_ raw: String) -> Int? { Int(raw) ?? words[raw.lowercased()] }

    /// Seconds in the whole text, or nil when it is anything else.
    public static func seconds(_ raw: String) -> Int? {
        let text = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let known = whole[text] { return known }
        guard TextPattern.captures("^" + pattern + "$", in: text) != nil else { return nil }
        var rest = text, total = 0
        while let match = TextPattern.captures("^(?:,? ?(?:and |og )?)(" + number + ")[ -]?(" + unit + ")", in: rest) {
            guard let amount = value(match[1]) else { return nil }
            if amount > 0 { guard let part = TextPattern.seconds(String(amount), unit: match[2]) else { return nil }; total += part }
            rest = String(rest.dropFirst(match[0].count))
        }
        return rest.trimmingCharacters(in: .whitespaces).isEmpty && total > 0 ? total : nil
    }

    /// "1 hour 5 minutes", "45 seconds"
    public static func text(_ seconds: Int) -> String {
        let seconds = max(0, seconds)
        let parts = [(seconds / 3600, "hour"), (seconds / 60 % 60, "minute"), (seconds % 60, "second")].filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" + ($0.0 == 1 ? "" : "s") }
        return parts.isEmpty ? "0 seconds" : parts.joined(separator: " ")
    }
}

/// "Remind me at 5 pm to call mom", "minn meg på å ringe mamma i morgen klokka 17".
public enum ReminderRequest {
    private static let day = "(?:today|tonight|this evening|tomorrow(?: morning| afternoon| evening| night)?|i dag|i kveld|i ettermiddag|i morgen(?: tidlig| formiddag| ettermiddag| kveld)?|(?:on |next |på |neste )?(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday|mandag|tirsdag|onsdag|torsdag|fredag|lørdag|søndag))"
    private static let clock = "(?:(?:at|by|kl\\.?|klokka|klokken) ?(half past |quarter past |quarter to |halv |kvart over |kvart på )?(" + SpokenDuration.number + ")(?:[:.]([0-5][0-9]))? ?(am|pm|a\\.m\\.?|p\\.m\\.?|o'clock)?|(?:at )?(noon|midnight))"
    private static let bare = "()([0-9]{1,2})(?:[:.]([0-5][0-9]))? ?(am|pm|a\\.m\\.?|p\\.m\\.?)()"

    public static func parse(_ raw: String, now: Date = .now, calendar: Calendar = .current) -> (seconds: Int, task: String)? {
        let spoken = TextPattern.withoutAddress(raw).trimmingCharacters(in: CharacterSet(charactersIn: ".!? "))
        guard spoken.count <= 600, let match = TextPattern.captures("^(?:remind me|set (?:a |me a )?reminder|minn meg|påminn meg|(?:lag|sett) (?:en |meg en )?påminnelse)[:,]? (.+)$", in: spoken) else { return nil }
        var rest = match[1], length: Int?, dayText: String?, time: [String]?
        // Times stand first or last. One in the middle belongs to the task.
        for _ in 0..<3 {
            var found = false
            if length == nil, let cut = take("(?:in|om) (" + SpokenDuration.pattern + ")", from: &rest) { length = SpokenDuration.seconds(cut[1]); found = length != nil }
            if dayText == nil, let cut = take("(" + day + ")", from: &rest) { dayText = cut[1].lowercased(); found = true }
            if time == nil, let cut = take(clock, from: &rest) ?? take(bare, from: &rest) { time = cut; found = true }
            if !found { break }
        }
        let task = rest.replacingOccurrences(of: "^(?:[:, ]*(?:to|that|about|for|på|at|om|å)(?= ))+", with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.:;!?"))
        guard !task.isEmpty, task.count <= 300 else { return nil }
        let seconds: Int
        if let length {
            guard dayText == nil, time == nil else { return nil }
            seconds = length
        } else {
            guard dayText != nil || time != nil, let date = moment(day: dayText, time: time, now: now, calendar: calendar) else { return nil }
            seconds = Int(date.timeIntervalSince(now).rounded())
        }
        return (1...2_592_000).contains(seconds) ? (seconds, task) : nil
    }

    /// Cuts the pattern off the start or the end.
    private static func take(_ pattern: String, from text: inout String) -> [String]? {
        if let match = TextPattern.captures("^" + pattern + "(?=[ ,]|$)", in: text) {
            text = String(text.dropFirst(match[0].count)).trimmingCharacters(in: CharacterSet(charactersIn: " ,")); return match
        }
        if let match = TextPattern.captures("[ ,]+" + pattern + "$", in: text) {
            text = String(text.dropLast(match[0].count)); return match
        }
        return nil
    }

    private static func moment(day: String?, time: [String]?, now: Date, calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        var start = today, evening = false, morning = false, afternoon = false
        if let day {
            evening = ["tonight", "evening", "night", "kveld", "afternoon", "ettermiddag"].contains { day.contains($0) }
            afternoon = day.contains("afternoon") || day.contains("ettermiddag")
            morning = ["morning", "tidlig", "formiddag"].contains { day.contains($0) }
            if day.contains("tomorrow") || day.hasPrefix("i morgen") { start = calendar.date(byAdding: .day, value: 1, to: today) ?? today }
            else if let index = weekday(day) {
                let ahead = (index - calendar.component(.weekday, from: today) + 7) % 7
                start = calendar.date(byAdding: .day, value: ahead == 0 ? 7 : ahead, to: today) ?? today
            }
        }
        func at(_ hour: Int, _ minute: Int, on date: Date) -> Date? { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) }
        guard let time else { return at(afternoon ? 15 : evening ? 19 : morning ? 8 : 9, 0, on: start).flatMap { $0 > now ? $0 : nil } }
        let word = time[5].lowercased(), shift = time[1].lowercased(), half = time[4].lowercased().replacingOccurrences(of: ".", with: "")
        var hour: Int, minute = Int(time[3]) ?? 0
        if !word.isEmpty { hour = word == "noon" ? 12 : 24 } else {
            guard let value = SpokenDuration.value(time[2]) else { return nil }
            hour = value
            switch shift.trimmingCharacters(in: .whitespaces) {
            case "half past": minute = 30
            case "quarter past", "kvart over": minute = 15
            case "quarter to", "kvart på": hour -= 1; minute = 45
            // In Norwegian "halv fem" is half past four.
            case "halv": hour -= 1; minute = 30
            default: break
            }
            if !shift.isEmpty, hour <= 0 { hour += 12 }
        }
        guard (0...24).contains(hour) else { return nil }
        if hour == 24 { hour = 0; start = calendar.date(byAdding: .day, value: 1, to: start) ?? start; return at(hour, minute, on: start) }
        // "at 08:00" and "at 17" say which half of the day it is. "at 5" does not.
        var open = word.isEmpty && hour <= 12 && hour > 0 && !(time[2].hasPrefix("0"))
        if half == "am" || half == "pm" {
            guard (1...12).contains(hour) || !shift.isEmpty else { return nil }
            hour = hour % 12 + (half == "pm" ? 12 : 0); open = false
        } else if open, evening || morning {
            hour = hour % 12 + (evening ? 12 : 0); open = false
        } else if open, day != nil, start > today {
            // Nobody means five in the morning without saying so.
            if hour < 7 { hour += 12 }
            open = false
        }
        guard open else {
            guard let date = at(hour, minute, on: start) else { return nil }
            if date > now { return date }
            return day == nil ? calendar.date(byAdding: .day, value: 1, to: date) : nil
        }
        let late = hour % 12 + 12, choices = hour == 12 ? [12] : [hour, late]
        if let date = choices.compactMap({ at($0, minute, on: start) }).first(where: { $0 > now }) { return date }
        guard day == nil, let next = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        return at(hour < 7 ? late : hour, minute, on: next)
    }

    private static func weekday(_ text: String) -> Int? {
        for names in [["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"], ["søndag", "mandag", "tirsdag", "onsdag", "torsdag", "fredag", "lørdag"]] {
            if let index = names.firstIndex(where: { text.contains($0) }) { return index + 1 }
        }
        return nil
    }

    /// A time from a model: "2026-12-24 17:30" or "17:30".
    public static func seconds(at raw: String, now: Date = .now, calendar: Calendar = .current) -> Int? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let m = TextPattern.captures("^(?:([0-9]{4})-([0-9]{2})-([0-9]{2})[T ])?([0-9]{1,2}):([0-9]{2})(?::[0-9]{2})?$", in: text),
              let hour = Int(m[4]), let minute = Int(m[5]), hour < 24, minute < 60 else { return nil }
        var date: Date?
        if let year = Int(m[1]), let month = Int(m[2]), let day = Int(m[3]) {
            date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
        } else {
            date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now)
            if let found = date, found <= now { date = calendar.date(byAdding: .day, value: 1, to: found) }
        }
        guard let date else { return nil }
        let seconds = Int(date.timeIntervalSince(now).rounded())
        return (1...2_592_000).contains(seconds) ? seconds : nil
    }
}

/// Which place and which days a weather question is about.
public struct WeatherQuery: Equatable, Sendable {
    public enum Span: Equatable, Sendable { case now, day(Int), week }
    public var place: String?
    public var span: Span
    public init(place: String? = nil, span: Span = .now) { self.place = place; self.span = span }

    private static let notPlaces: Set<String> = ["the", "my", "our", "min", "dag", "morgen", "kveld", "natt", "ettermiddag", "helgen", "helga", "uka", "uken", "general", "celsius", "fahrenheit", "me", "meg", "this", "next", "neste",
        "today", "tonight", "tomorrow", "now", "nå", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "mandag", "tirsdag", "onsdag", "torsdag", "fredag", "lørdag", "søndag", "a", "an", "en", "et", "here", "outside"]

    public static func read(_ raw: String, now: Date = .now, calendar: Calendar = .current) -> WeatherQuery {
        let text = raw.trimmingCharacters(in: CharacterSet(charactersIn: " .!?\n")), lower = text.lowercased()
        var query = WeatherQuery()
        let ends = #"(?=\s+(?:today|tonight|tomorrow|now|right now|this|next|on|over|please|like|for|in|i dag|i kveld|i morgen|i helg|nå|på|til|neste)\b|[,?!]|$)"#
        if let regex = try? NSRegularExpression(pattern: #"\b(?:in|for|at|i|på)\s+(\p{L}[\p{L}'’.\- ]{1,40}?)"# + ends, options: [.caseInsensitive]) {
            var from = 0
            let length = (text as NSString).length
            while from < length, let match = regex.firstMatch(in: text, range: NSRange(location: from, length: length - from)), let range = Range(match.range(at: 1), in: text) {
                let name = String(text[range]).trimmingCharacters(in: .whitespaces)
                let first = name.split(separator: " ").first.map(String.init) ?? name
                if !notPlaces.contains(first.lowercased()) { query.place = name; break }
                // "On Friday in Bergen": skip the day and keep looking.
                from = match.range(at: 1).location + max(1, (first as NSString).length)
            }
        }
        if lower.range(of: #"\b(?:week|uka|uken|7 days|seven days|next days|coming days|neste dagene)\b"#, options: .regularExpression) != nil { query.span = .week }
        else if lower.contains("tomorrow") || lower.contains("i morgen") || lower.contains("imorgen") || lower.contains("i morra") { query.span = .day(1) }
        else {
            let names = [["sunday", "søndag"], ["monday", "mandag"], ["tuesday", "tirsdag"], ["wednesday", "onsdag"], ["thursday", "torsdag"], ["friday", "fredag"], ["saturday", "lørdag"]]
            var wanted = names.firstIndex { $0.contains { lower.contains($0) } }
            if wanted == nil, ["weekend", "helgen", "helga", "i helg"].contains(where: { lower.contains($0) }) { wanted = 6 }
            if let wanted { query.span = .day((wanted + 1 - calendar.component(.weekday, from: now) + 7) % 7) }
            else if ["today", "tonight", "i dag", "i kveld"].contains(where: { lower.contains($0) }) { query.span = .day(0) }
        }
        return query
    }

    /// "My city is Oslo", "jeg bor i Bergen": where the weather is for when no place is named.
    public static func home(in raw: String) -> String? {
        let text = TextPattern.withoutPoliteness(raw)
        guard let match = TextPattern.captures(#"^(?:my (?:city|town|location|home ?town) is|i live in|set my (?:city|location) to|byen min er|jeg bor i|sett byen min til)\s+(\p{L}[\p{L}'’.\- ]{1,40})$"#, in: text),
              let first = match[1].lowercased().split(separator: " ").first, !notPlaces.contains(String(first)) else { return nil }
        return match[1]
    }
}
