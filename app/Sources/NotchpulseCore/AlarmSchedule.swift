import Foundation

/// Computes when an alarm next goes off.
public enum AlarmSchedule {
    /// - Parameters:
    ///   - weekdays: 1 = Sunday ... 7 = Saturday. Empty means one-time.
    /// - Returns: the next date strictly after `now`.
    public static func nextFire(hour: Int, minute: Int, weekdays: Set<Int>, after now: Date, calendar: Calendar = .current) -> Date? {
        var comps = DateComponents()
        comps.hour = hour
        comps.minute = minute
        comps.second = 0
        if weekdays.isEmpty {
            return calendar.nextDate(after: now, matching: comps, matchingPolicy: .nextTime)
        }
        return weekdays.compactMap { day -> Date? in
            var c = comps
            c.weekday = day
            return calendar.nextDate(after: now, matching: c, matchingPolicy: .nextTime)
        }.min()
    }

    /// "Weekdays", "Weekends", "Every day", "Mon, Wed" or "Once".
    public static func describe(weekdays: Set<Int>, calendar: Calendar = .current) -> String {
        if weekdays.isEmpty { return "Once" }
        if weekdays == Set(1...7) { return "Every day" }
        if weekdays == Set(2...6) { return "Weekdays" }
        if weekdays == [1, 7] { return "Weekends" }
        let symbols = calendar.shortWeekdaySymbols
        let order = (0..<7).map { (calendar.firstWeekday - 1 + $0) % 7 + 1 }
        return order.filter(weekdays.contains).map { symbols[$0 - 1] }.joined(separator: ", ")
    }
}
