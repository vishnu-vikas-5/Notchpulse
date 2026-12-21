import Foundation

/// Parses quick-add text like "call mom in 20 min" or "pay rent tomorrow 9am"
/// into a title and an optional due date. Deliberately simple and predictable.
public struct QuickAddParser {
    public struct Result: Equatable {
        public var title: String
        public var due: Date?
    }

    public var calendar: Calendar
    /// Time used when a day is given without a time ("tomorrow" -> 9:00).
    public var defaultHour = 9

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    public func parse(_ input: String, now: Date = Date()) -> Result {
        var text = " " + input.trimmingCharacters(in: .whitespacesAndNewlines) + " "
        var relative: TimeInterval?
        var day: Date?            // start of the target day
        var dayIsExplicit = false
        var time: (hour: Int, minute: Int)?

        // 1. Relative offsets: "in 20 min", "in 2 hours 30 minutes", "in an hour", "in half an hour".
        if let m = match(#"\bin\s+(half\s+an?\s+hour)\b"#, in: text) {
            relative = 30 * 60
            text = remove(m.range, from: text)
        } else if let m = match(#"\bin\s+(an?|\d+(?:\.\d+)?)\s*(seconds?|secs?|minutes?|mins?|m|hours?|hrs?|h|days?|d|weeks?|wks?|w)\b(?:\s*(?:and\s+)?(\d+)\s*(minutes?|mins?|m))?"#, in: text) {
            let amountText = m.groups[0].lowercased()
            let amount = (amountText == "a" || amountText == "an") ? 1 : (Double(amountText) ?? 0)
            var seconds = amount * unitSeconds(m.groups[1])
            if let extra = Double(m.groups[2]), !m.groups[3].isEmpty { seconds += extra * unitSeconds(m.groups[3]) }
            relative = seconds
            text = remove(m.range, from: text)
        }

        // 2. Day words.
        let startOfToday = calendar.startOfDay(for: now)
        if let m = match(#"\b(day after tomorrow)\b"#, in: text) {
            day = calendar.date(byAdding: .day, value: 2, to: startOfToday)
            dayIsExplicit = true
            text = remove(m.range, from: text)
        } else if let m = match(#"\b(tomorrow|tmrw|tmr)\b"#, in: text) {
            day = calendar.date(byAdding: .day, value: 1, to: startOfToday)
            dayIsExplicit = true
            text = remove(m.range, from: text)
        } else if let m = match(#"\b(today)\b"#, in: text) {
            day = startOfToday
            dayIsExplicit = true
            text = remove(m.range, from: text)
        } else if let m = match(#"\b(tonight)\b"#, in: text) {
            day = startOfToday
            dayIsExplicit = true
            time = (20, 0)
            text = remove(m.range, from: text)
        } else if let m = match(#"\b(?:on\s+)?(next|this)?\s*(sunday|monday|tuesday|wednesday|thursday|friday|saturday|sun|mon|tues|tue|wed|thurs|thu|fri|sat)\b"#, in: text) {
            let weekday = weekdayNumber(m.groups[1])
            day = nextWeekday(weekday, after: startOfToday, allowToday: m.groups[0].lowercased() != "next")
            dayIsExplicit = true
            text = remove(m.range, from: text)
        } else if let m = match(#"\bnext\s+week\b"#, in: text) {
            day = nextWeekday(2, after: startOfToday, allowToday: false)
            dayIsExplicit = true
            text = remove(m.range, from: text)
        } else if let m = match(#"\b(?:on\s+)?(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b"#, in: text),
                  let date = monthDay(month: m.groups[0], day: Int(m.groups[1]) ?? 0, now: now) {
            day = date
            dayIsExplicit = true
            text = remove(m.range, from: text)
        } else if let m = match(#"\b(?:on\s+)?(\d{1,2})(?:st|nd|rd|th)?\s+(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*\b"#, in: text),
                  let date = monthDay(month: m.groups[1], day: Int(m.groups[0]) ?? 0, now: now) {
            day = date
            dayIsExplicit = true
            text = remove(m.range, from: text)
        }

        // 3. Times: "9am", "9:30 pm", "at 14:00", "at 5", "noon", "midnight", "morning"...
        if time == nil {
            if let m = match(#"\b(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?)(?=\s|$|[,.!?])"#, in: text) {
                var hour = Int(m.groups[0]) ?? 0
                let minute = Int(m.groups[1]) ?? 0
                let pm = m.groups[2].lowercased().hasPrefix("p")
                if hour == 12 { hour = pm ? 12 : 0 } else if pm { hour += 12 }
                if hour < 24 && minute < 60 { time = (hour, minute) }
                text = remove(m.range, from: text)
            } else if let m = match(#"\b(?:at\s+)?([01]?\d|2[0-3]):([0-5]\d)\b"#, in: text) {
                time = (Int(m.groups[0]) ?? 0, Int(m.groups[1]) ?? 0)
                text = remove(m.range, from: text)
            } else if let m = match(#"\bat\s+(\d{1,2})\b"#, in: text), let h = Int(m.groups[0]), (1...12).contains(h) {
                // "at 5" -> the next 5 o'clock (AM or PM) that hasn't passed.
                time = (h, 0)
                text = remove(m.range, from: text)
                if day == nil {
                    let am = calendar.date(bySettingHour: h % 12, minute: 0, second: 0, of: now)!
                    let pm = calendar.date(bySettingHour: h % 12 + 12, minute: 0, second: 0, of: now)!
                    if am <= now && pm > now { time = (h % 12 + 12, 0) }
                } else if h < 8 {
                    time = (h + 12, 0)
                }
            } else if let m = match(#"\b(?:at\s+)?(noon|midday)\b"#, in: text) {
                time = (12, 0); text = remove(m.range, from: text)
            } else if let m = match(#"\b(?:at\s+)?(midnight)\b"#, in: text) {
                time = (23, 59); text = remove(m.range, from: text)
            } else if let m = match(#"\b(?:in\s+the\s+|this\s+)?(morning)\b"#, in: text) {
                time = (9, 0); text = remove(m.range, from: text)
            } else if let m = match(#"\b(?:in\s+the\s+|this\s+)?(afternoon)\b"#, in: text) {
                time = (15, 0); text = remove(m.range, from: text)
            } else if let m = match(#"\b(?:in\s+the\s+|this\s+)?(evening)\b"#, in: text) {
                time = (18, 0); text = remove(m.range, from: text)
            }
        }

        // 4. Resolve.
        var due: Date?
        if let relative {
            due = now.addingTimeInterval(relative)
        } else if day != nil || time != nil {
            let base = day ?? startOfToday
            let t = time ?? (defaultHour, 0)
            var date = calendar.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: base)!
            if !dayIsExplicit && date <= now {
                date = calendar.date(byAdding: .day, value: 1, to: date)!
            }
            due = date
        }

        return Result(title: cleanTitle(text, fallback: input), due: due)
    }

    // MARK: - Helpers

    private struct Match {
        let range: Range<String.Index>
        let groups: [String]
    }

    private func match(_ pattern: String, in text: String) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(m.range, in: text) else { return nil }
        let groups = (1..<max(m.numberOfRanges, 1)).map { i -> String in
            guard let r = Range(m.range(at: i), in: text) else { return "" }
            return String(text[r])
        }
        return Match(range: range, groups: groups + Array(repeating: "", count: 4))
    }

    private func remove(_ range: Range<String.Index>, from text: String) -> String {
        var t = text
        t.replaceSubrange(range, with: " ")
        return t
    }

    private func unitSeconds(_ unit: String) -> Double {
        let u = unit.lowercased()
        if u.hasPrefix("s") { return 1 }
        if u.hasPrefix("h") { return 3600 }
        if u.hasPrefix("d") { return 86_400 }
        if u.hasPrefix("w") { return 604_800 }
        return 60
    }

    private func weekdayNumber(_ name: String) -> Int {
        let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        let prefix = String(name.lowercased().prefix(3))
        return (names.firstIndex(of: prefix) ?? 0) + 1
    }

    private func nextWeekday(_ weekday: Int, after start: Date, allowToday: Bool) -> Date? {
        let today = calendar.component(.weekday, from: start)
        var delta = (weekday - today + 7) % 7
        if delta == 0 && !allowToday { delta = 7 }
        return calendar.date(byAdding: .day, value: delta, to: start)
    }

    private func monthDay(month: String, day: Int, now: Date) -> Date? {
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        guard let index = months.firstIndex(of: String(month.lowercased().prefix(3))), (1...31).contains(day) else { return nil }
        var comps = calendar.dateComponents([.year], from: now)
        comps.month = index + 1
        comps.day = day
        guard let date = calendar.date(from: comps) else { return nil }
        if date < calendar.startOfDay(for: now) {
            return calendar.date(byAdding: .year, value: 1, to: date)
        }
        return date
    }

    private func cleanTitle(_ text: String, fallback: String) -> String {
        var t = text
        for pattern in [#"^\s*remind\s+me\s+(to\s+)?"#, #"\s+(at|on|by|for)\s*$"#, #"^\s*(to)\s+"#] {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                t = regex.stringByReplacingMatches(in: t, range: NSRange(t.startIndex..., in: t), withTemplate: " ")
            }
        }
        t = t.components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: " ")
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " ,.-"))
        if t.isEmpty { return fallback.trimmingCharacters(in: .whitespaces) }
        return t.prefix(1).uppercased() + t.dropFirst()
    }
}
