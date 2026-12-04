import Testing
import Foundation
@testable import ShiftScheduler

/// Today is Tuesday, December 1, 2026 (UTC, weeks start on Sunday) in every test.
@Suite("DatePhrase")
struct DatePhraseTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.firstWeekday = 1
        return calendar
    }

    private static func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: year, month: month, day: day)))
    }

    private static func now() throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 15, minute: 30)))
    }

    private static func day(_ text: String) throws -> Date {
        try DatePhrase.day(text, today: now(), calendar: calendar).get()
    }

    private static func period(_ text: String) throws -> DayRange {
        try DatePhrase.period(text, today: now(), calendar: calendar).get()
    }

    private static func range(_ first: (Int, Int, Int), _ last: (Int, Int, Int)) throws -> DayRange {
        DayRange(first: try day(first.0, first.1, first.2), last: try day(last.0, last.1, last.2))
    }

    // MARK: - Days

    @Test("Relative words", arguments: [
        ("today", 1), ("Today", 1), ("tonight", 1), ("tomorrow", 2), ("tmrw", 2),
        ("tomorrow's", 2), ("yesterday", -30), ("day after tomorrow", 3), ("the day before yesterday", -29)
    ])
    func relativeWords(text: String, dayOfMonth: Int) throws {
        // Negative values are days in November.
        let expected = dayOfMonth > 0 ? try Self.day(2026, 12, dayOfMonth) : try Self.day(2026, 11, -dayOfMonth)
        #expect(try Self.day(text) == expected)
    }

    @Test("Weekdays: plain and this mean the coming one, including today")
    func upcomingWeekdays() throws {
        #expect(try Self.day("saturday") == Self.day(2026, 12, 5))
        #expect(try Self.day("Sat") == Self.day(2026, 12, 5))
        #expect(try Self.day("on Saturday") == Self.day(2026, 12, 5))
        #expect(try Self.day("this saturday") == Self.day(2026, 12, 5))
        #expect(try Self.day("my saturday shift") == Self.day(2026, 12, 5))
        #expect(try Self.day("tuesday") == Self.day(2026, 12, 1))
        #expect(try Self.day("monday") == Self.day(2026, 12, 7))
        #expect(try Self.day("thurs") == Self.day(2026, 12, 3))
        #expect(try Self.day("weds") == Self.day(2026, 12, 2))
        #expect(try Self.day("Sundays") == Self.day(2026, 12, 6))
    }

    @Test("Weekdays: next is the first one after today, last is the most recent before")
    func nextAndLastWeekdays() throws {
        #expect(try Self.day("next friday") == Self.day(2026, 12, 4))
        #expect(try Self.day("next tuesday") == Self.day(2026, 12, 8))
        #expect(try Self.day("last saturday") == Self.day(2026, 11, 28))
        #expect(try Self.day("previous tuesday") == Self.day(2026, 11, 24))
    }

    @Test("Weekdays tied to a week")
    func weekdayInWeek() throws {
        #expect(try Self.day("friday next week") == Self.day(2026, 12, 11))
        #expect(try Self.day("monday this week") == Self.day(2026, 11, 30))
        #expect(try Self.day("sunday last week") == Self.day(2026, 11, 22))
    }

    @Test("Offsets in days and weeks")
    func offsets() throws {
        #expect(try Self.day("in 3 days") == Self.day(2026, 12, 4))
        #expect(try Self.day("3 days") == Self.day(2026, 12, 4))
        #expect(try Self.day("in three days") == Self.day(2026, 12, 4))
        #expect(try Self.day("a week from now") == Self.day(2026, 12, 8))
        #expect(try Self.day("two weeks from today") == Self.day(2026, 12, 15))
        #expect(try Self.day("2 days ago") == Self.day(2026, 11, 29))
    }

    @Test("Calendar dates in several spellings")
    func calendarDates() throws {
        #expect(try Self.day("December 25") == Self.day(2026, 12, 25))
        #expect(try Self.day("dec 25th") == Self.day(2026, 12, 25))
        #expect(try Self.day("25 December") == Self.day(2026, 12, 25))
        #expect(try Self.day("December 25, 2027") == Self.day(2027, 12, 25))
        #expect(try Self.day("2026-12-20") == Self.day(2026, 12, 20))
        #expect(try Self.day("Sept 3 2027") == Self.day(2027, 9, 3))
    }

    @Test("A date with its weekday in front, as the app writes day labels")
    func datesWithWeekday() throws {
        #expect(try Self.day("Thu, Dec 3, 2026") == Self.day(2026, 12, 3))
        #expect(try Self.day("friday december 4") == Self.day(2026, 12, 4))
        #expect(try Self.day("Fri 4 Dec") == Self.day(2026, 12, 4))
        #expect(try Self.period("Thu, Dec 3, 2026") == Self.range((2026, 12, 3), (2026, 12, 3)))
        #expect(try Self.period("Thu, Dec 3, 2026 to Wed, Dec 9, 2026") == Self.range((2026, 12, 3), (2026, 12, 9)))
    }

    @Test("Without a year, the nearest occurrence is used")
    func nearestYear() throws {
        #expect(try Self.day("January 5") == Self.day(2027, 1, 5))
        #expect(try Self.day("November 3") == Self.day(2026, 11, 3))
        #expect(try Self.day("June 1") == Self.day(2027, 6, 1))
    }

    @Test("A bare day of the month is the next one, unless it was in the past week")
    func bareDayOfMonth() throws {
        #expect(try Self.day("the 10th") == Self.day(2026, 12, 10))
        #expect(try Self.day("the 28th") == Self.day(2026, 11, 28))
        #expect(try Self.day("20") == Self.day(2026, 12, 20))
    }

    @Test("Impossible dates are reported, not shifted")
    func impossibleDates() {
        #expect(DatePhrase.day("February 30 2027", today: (try? Self.now()) ?? .now, calendar: Self.calendar)
            == .failure(.invalid(.invalidDate(year: 2027, month: 2, day: 30))))
    }

    @Test("Words that aren't a day are unrecognized", arguments: ["", "whenever", "asdf qwer", "next", "someday", "the week"])
    func unrecognizedDays(text: String) throws {
        #expect(DatePhrase.day(text, today: try Self.now(), calendar: Self.calendar) == .failure(.unrecognized(text)))
    }

    // MARK: - Periods

    @Test("Weeks, months, years and weekends relative to today")
    func namedPeriods() throws {
        #expect(try Self.period("this week") == Self.range((2026, 11, 29), (2026, 12, 5)))
        #expect(try Self.period("week") == Self.range((2026, 11, 29), (2026, 12, 5)))
        #expect(try Self.period("next week") == Self.range((2026, 12, 6), (2026, 12, 12)))
        #expect(try Self.period("last week") == Self.range((2026, 11, 22), (2026, 11, 28)))
        #expect(try Self.period("the coming week") == Self.range((2026, 12, 1), (2026, 12, 7)))
        #expect(try Self.period("this month") == Self.range((2026, 12, 1), (2026, 12, 31)))
        #expect(try Self.period("next month") == Self.range((2027, 1, 1), (2027, 1, 31)))
        #expect(try Self.period("last month") == Self.range((2026, 11, 1), (2026, 11, 30)))
        #expect(try Self.period("this year") == Self.range((2026, 1, 1), (2026, 12, 31)))
        #expect(try Self.period("this weekend") == Self.range((2026, 12, 5), (2026, 12, 6)))
        #expect(try Self.period("next weekend") == Self.range((2026, 12, 12), (2026, 12, 13)))
        #expect(try Self.period("rest of the week") == Self.range((2026, 12, 1), (2026, 12, 5)))
        #expect(try Self.period("rest of the month") == Self.range((2026, 12, 1), (2026, 12, 31)))
    }

    @Test("Open questions with no days look 30 days ahead", arguments: [
        "next", "my next shift", "upcoming shifts", "next day off", "days off", "coming up"
    ])
    func openQuestions(text: String) throws {
        #expect(try Self.period(text) == Self.range((2026, 12, 1), (2026, 12, 30)))
    }

    @Test("On a Sunday, this weekend is the one in progress")
    func weekendOnSunday() throws {
        let sunday = try Self.day(2026, 12, 6)
        let range = try DatePhrase.period("this weekend", today: sunday, calendar: Self.calendar).get()
        #expect(range == (try Self.range((2026, 12, 5), (2026, 12, 6))))
    }

    @Test("Counted periods start today going forward and end today going back")
    func countedPeriods() throws {
        #expect(try Self.period("next 14 days") == Self.range((2026, 12, 1), (2026, 12, 14)))
        #expect(try Self.period("next two weeks") == Self.range((2026, 12, 1), (2026, 12, 14)))
        #expect(try Self.period("2 weeks") == Self.range((2026, 12, 1), (2026, 12, 14)))
        #expect(try Self.period("the next 30 days") == Self.range((2026, 12, 1), (2026, 12, 30)))
        #expect(try Self.period("next 3 months") == Self.range((2026, 12, 1), (2027, 2, 28)))
        #expect(try Self.period("past 7 days") == Self.range((2026, 11, 25), (2026, 12, 1)))
        #expect(try Self.period("next 0 days") == Self.range((2026, 12, 1), (2026, 12, 1)))
    }

    @Test("Month names, with the nearest year when none is given")
    func months() throws {
        #expect(try Self.period("December") == Self.range((2026, 12, 1), (2026, 12, 31)))
        #expect(try Self.period("in January") == Self.range((2027, 1, 1), (2027, 1, 31)))
        #expect(try Self.period("November") == Self.range((2026, 11, 1), (2026, 11, 30)))
        #expect(try Self.period("feb 2028") == Self.range((2028, 2, 1), (2028, 2, 29)))
    }

    @Test("Spans between two days")
    func spans() throws {
        #expect(try Self.period("Dec 1 to Dec 14") == Self.range((2026, 12, 1), (2026, 12, 14)))
        #expect(try Self.period("from today until saturday") == Self.range((2026, 12, 1), (2026, 12, 5)))
        #expect(try Self.period("between december 3 and december 10") == Self.range((2026, 12, 3), (2026, 12, 10)))
        #expect(try Self.period("december 3 to 10") == Self.range((2026, 12, 3), (2026, 12, 10)))
        #expect(try Self.period("saturday through monday") == Self.range((2026, 12, 5), (2026, 12, 7)))
        #expect(try Self.period("dec 20 - dec 24") == Self.range((2026, 12, 20), (2026, 12, 24)))
    }

    @Test("A span that ends before it starts is reported")
    func backwardsSpan() throws {
        #expect(DatePhrase.period("dec 14 to dec 1", today: try Self.now(), calendar: Self.calendar)
            == .failure(.invalid(.endBeforeStart)))
    }

    @Test("The week holding a day")
    func weekOf() throws {
        #expect(try Self.period("week of December 14") == Self.range((2026, 12, 13), (2026, 12, 19)))
    }

    @Test("A single day is a one-day period")
    func singleDayPeriods() throws {
        #expect(try Self.period("saturday") == Self.range((2026, 12, 5), (2026, 12, 5)))
        #expect(try Self.period("tomorrow") == Self.range((2026, 12, 2), (2026, 12, 2)))
        #expect(try Self.period("December 25") == Self.range((2026, 12, 25), (2026, 12, 25)))
        // "in 3 days" is the one day three days ahead, not the next three days.
        #expect(try Self.period("in 3 days") == Self.range((2026, 12, 4), (2026, 12, 4)))
        #expect(try Self.period("in a week") == Self.range((2026, 12, 8), (2026, 12, 8)))
    }

    @Test("Words that aren't a period are unrecognized", arguments: ["", "whenever", "asdf qwer zxcv", "thanks"])
    func unrecognizedPeriods(text: String) throws {
        #expect(DatePhrase.period(text, today: try Self.now(), calendar: Self.calendar) == .failure(.unrecognized(text)))
    }

    // MARK: - Weekends in a period

    @Test("Weekends in a period name the period without the weekend words")
    func weekendsInPeriod() throws {
        let december = try Self.range((2026, 12, 1), (2026, 12, 31))
        let january = try Self.range((2027, 1, 1), (2027, 1, 31))
        #expect(DatePhrase.weekends(in: "weekend shifts this month", today: try Self.now(), calendar: Self.calendar) == december)
        #expect(DatePhrase.weekends(in: "Weekends in January", today: try Self.now(), calendar: Self.calendar) == january)
    }

    @Test("A single weekend, or no weekend at all, is not weekends in a period", arguments: [
        "weekend", "this weekend", "next weekend", "last weekend", "weekends", "this month", "saturday"
    ])
    func notWeekendsInPeriod(_ text: String) throws {
        #expect(DatePhrase.weekends(in: text, today: try Self.now(), calendar: Self.calendar) == nil)
    }
}
