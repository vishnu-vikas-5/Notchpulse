import XCTest
@testable import NotchpulseCore

final class QuickAddParserTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        c.locale = Locale(identifier: "en_US_POSIX")
        return c
    }()

    /// Wednesday 2026-12-16 14:00 IST.
    lazy var now: Date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 14, minute: 0))!

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    func parse(_ s: String) -> QuickAddParser.Result {
        QuickAddParser(calendar: calendar).parse(s, now: now)
    }

    func testRelativeMinutes() {
        let r = parse("call mom in 20 min")
        XCTAssertEqual(r.title, "Call mom")
        XCTAssertEqual(r.due, now.addingTimeInterval(20 * 60))
    }

    func testRelativeHoursAndMinutes() {
        let r = parse("check oven in 1 hour 30 minutes")
        XCTAssertEqual(r.title, "Check oven")
        XCTAssertEqual(r.due, now.addingTimeInterval(90 * 60))
    }

    func testInAnHour() {
        XCTAssertEqual(parse("stretch in an hour").due, now.addingTimeInterval(3600))
        XCTAssertEqual(parse("tea in half an hour").due, now.addingTimeInterval(1800))
    }

    func testTomorrowWithTime() {
        let r = parse("pay rent tomorrow 9am")
        XCTAssertEqual(r.title, "Pay rent")
        XCTAssertEqual(r.due, date(2026, 12, 17, 9))
    }

    func testTimeOnlyLaterToday() {
        let r = parse("standup at 4:30pm")
        XCTAssertEqual(r.title, "Standup")
        XCTAssertEqual(r.due, date(2026, 12, 16, 16, 30))
    }

    func testTimeOnlyAlreadyPassedRollsToTomorrow() {
        XCTAssertEqual(parse("gym 7am").due, date(2026, 12, 17, 7))
    }

    func testTwentyFourHourTime() {
        XCTAssertEqual(parse("deploy at 18:45").due, date(2026, 12, 16, 18, 45))
    }

    func testAtBareHourPicksNextOccurrence() {
        // 2 PM now: "at 5" means 5 PM today.
        XCTAssertEqual(parse("call dad at 5").due, date(2026, 12, 16, 17))
    }

    func testWeekday() {
        let r = parse("dentist friday 3pm")
        XCTAssertEqual(r.title, "Dentist")
        XCTAssertEqual(r.due, date(2026, 12, 18, 15))
    }

    func testNextWeekdayOnSameDaySkipsAWeek() {
        XCTAssertEqual(parse("review next wednesday").due, date(2026, 12, 23, 9))
    }

    func testTonight() {
        XCTAssertEqual(parse("read tonight").due, date(2026, 12, 16, 20))
    }

    func testMonthDay() {
        XCTAssertEqual(parse("gifts dec 24 at 10am").due, date(2026, 12, 24, 10))
        XCTAssertEqual(parse("renew passport 5 jan").due, date(2027, 1, 5, 9))
    }

    func testRemindMePrefix() {
        let r = parse("remind me to drink water in 45 mins")
        XCTAssertEqual(r.title, "Drink water")
        XCTAssertEqual(r.due, now.addingTimeInterval(45 * 60))
    }

    func testNoDate() {
        let r = parse("buy milk")
        XCTAssertEqual(r.title, "Buy milk")
        XCTAssertNil(r.due)
    }

    func testNumbersInTitleAreKept() {
        let r = parse("order 3 notebooks")
        XCTAssertEqual(r.title, "Order 3 notebooks")
        XCTAssertNil(r.due)
    }
}

final class AlarmScheduleTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return c
    }()

    func testOneTimeLaterToday() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 6))!
        let next = AlarmSchedule.nextFire(hour: 7, minute: 30, weekdays: [], after: now, calendar: calendar)
        XCTAssertEqual(next, calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 7, minute: 30)))
    }

    func testOneTimeTomorrow() {
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 8))!
        let next = AlarmSchedule.nextFire(hour: 7, minute: 30, weekdays: [], after: now, calendar: calendar)
        XCTAssertEqual(next, calendar.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 7, minute: 30)))
    }

    func testWeekdaysSkipWeekend() {
        // Friday 2026-12-18 at 9:00, weekday alarm at 7:00 -> Monday 21st.
        let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 9))!
        let next = AlarmSchedule.nextFire(hour: 7, minute: 0, weekdays: Set(2...6), after: now, calendar: calendar)
        XCTAssertEqual(next, calendar.date(from: DateComponents(year: 2026, month: 12, day: 21, hour: 7)))
    }

    func testDescribe() {
        XCTAssertEqual(AlarmSchedule.describe(weekdays: []), "Once")
        XCTAssertEqual(AlarmSchedule.describe(weekdays: Set(2...6)), "Weekdays")
        XCTAssertEqual(AlarmSchedule.describe(weekdays: Set(1...7)), "Every day")
        XCTAssertEqual(AlarmSchedule.describe(weekdays: [1, 7]), "Weekends")
    }
}
