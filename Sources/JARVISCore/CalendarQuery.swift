import Foundation

/// Calendar windows use calendar arithmetic (local timezone and DST), rather
/// than fixed 24-hour seconds. Queries do not mutate calendar events.
public struct CalendarQuery: Equatable, Sendable {
    public let start: Date
    public let end: Date
    public let title: String
    public let nextOnly: Bool
    public static func resolve(_ request: String, now: Date = .now, calendar: Calendar = .current) -> Self {
        let text = request.lowercased()
        let today = calendar.startOfDay(for: now)
        func day(_ offset: Int) -> Self {
            let start = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
            let title = offset == 0 ? "Today" : offset == 1 ? "Tomorrow" : start.formatted(date: .abbreviated, time: .omitted)
            return .init(start: start, end: end, title: title, nextOnly: false)
        }
        if text.contains("next event") || text.contains("next appointment") || text.contains("next meeting") || text.contains("until my") {
            return .init(start: now, end: calendar.date(byAdding: .day, value: 14, to: today) ?? now.addingTimeInterval(1_209_600),
                         title: "Next appointment", nextOnly: true)
        }
        if text.contains("next week") || text.contains("this week"),
           let week = calendar.dateInterval(of: .weekOfYear, for: now) {
            let start = text.contains("next week") ? week.end : week.start
            return .init(start: start, end: calendar.date(byAdding: .weekOfYear, value: 1, to: start) ?? week.end,
                         title: text.contains("next week") ? "Next week" : "This week", nextOnly: false)
        }
        if text.contains("tomorrow") || text.contains("i morgen") || text.contains("imorgen") || text.contains("imorra") || text.contains("i morra") || text.contains("morra") { return day(1) }
        if text.contains("today") || text.contains("i dag") || text.contains("idag") { return day(0) }
        if let match = text.range(of: #"\bin \d{1,2} days?\b"#, options: .regularExpression),
           let value = text[match].split(separator: " ").dropFirst().first.flatMap({ Int($0) }), (1...30).contains(value) {
            return day(value)
        }
        if text.contains("upcoming") || text.contains("next seven days") || text.contains("next 7 days") {
            return .init(start: now, end: calendar.date(byAdding: .day, value: 7, to: today) ?? now.addingTimeInterval(604800),
                         title: "Upcoming seven days", nextOnly: false)
        }
        let weekdays = calendar.weekdaySymbols
        let english = ["sunday","monday","tuesday","wednesday","thursday","friday","saturday"]
        let norwegian = ["søndag","mandag","tirsdag","onsdag","torsdag","fredag","lørdag"]
        for (index, name) in weekdays.enumerated() where text.contains(name.lowercased()) || text.contains(english[index]) || text.contains(norwegian[index]) {
            let current = calendar.component(.weekday, from: today)
            var offset = (index + 1 - current + 7) % 7
            if offset == 0 && text.contains("next ") { offset = 7 }
            return day(offset)
        }
        return day(0)
    }
    public func contains(_ date: Date) -> Bool { date >= start && date < end }
}
