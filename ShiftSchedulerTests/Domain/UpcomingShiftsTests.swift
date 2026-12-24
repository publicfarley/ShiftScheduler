import Testing
import Foundation
@testable import ShiftScheduler

/// Today is Thursday, December 3, 2026 (UTC) unless a test says otherwise.
@Suite("UpcomingShifts")
@MainActor
struct UpcomingShiftsTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }
    private static let locale = Locale(identifier: "en_US_POSIX")

    private static let work = LocationBuilder(name: "Work", address: "1 Main St").build()
    private static func type(_ symbol: String, _ title: String, _ from: Int, _ to: Int) -> ShiftType {
        ShiftTypeBuilder(
            symbol: symbol,
            duration: .specified(.scheduled(from: HourMinuteTime(hour: from, minute: 0), to: HourMinuteTime(hour: to, minute: 0))),
            title: title,
            location: work
        ).build()
    }
    private static let day = type("D", "Day Shift", 7, 15)
    private static let night = type("N", "Night", 19, 7)

    private static let vacation = ShiftTypeBuilder(symbol: "V", duration: .specified(.allDay), title: "Vacation", location: work).build()

    private static func date(_ month: Int, _ day: Int, hour: Int = 0, minute: Int = 0) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)))
    }

    private static func shift(_ type: ShiftType, _ month: Int, _ day: Int, sick: Bool = false) throws -> ScheduledShift {
        ScheduledShift(eventIdentifier: "\(type.symbol)-\(month)-\(day)", shiftType: type, date: try date(month, day), isSickDay: sick)
    }

    private static func render(_ shifts: [ScheduledShift], now: Date) -> String {
        UpcomingShifts.make(shifts: shifts, now: now, calendar: calendar).render(now: now, calendar: calendar, locale: locale)
    }

    @Test("Off today with a shift tomorrow: the next shift is tomorrow, not a later one")
    func offTodayShiftTomorrow() throws {
        // The reported case: Thu Dec 3 at 1:52 PM, Day Shift on Fri Dec 4.
        let shifts = [try Self.shift(Self.day, 12, 11), try Self.shift(Self.day, 12, 4)]
        let output = Self.render(shifts, now: try Self.date(12, 3, hour: 13, minute: 52))
        #expect(output == """
            Next shift: Day Shift (D) 07:00–15:00 at Work on Fri, Dec 4, 2026 (tomorrow)
            Next day off: Thu, Dec 3, 2026 (today)
            """)
    }

    @Test("Once today's shift has ended, the next shift is a later one")
    func todaysShiftOver() throws {
        let shifts = [try Self.shift(Self.day, 12, 3), try Self.shift(Self.day, 12, 5)]
        let upcoming = UpcomingShifts.make(shifts: shifts, now: try Self.date(12, 3, hour: 16), calendar: Self.calendar)
        #expect(upcoming.current == nil)
        #expect(upcoming.next?.shiftID == shifts[1].id)
        #expect(upcoming.nextDayOff == (try Self.date(12, 4)))
    }

    @Test("Before today's shift starts, it is the next shift")
    func todaysShiftAhead() throws {
        let shifts = [try Self.shift(Self.day, 12, 3)]
        let output = Self.render(shifts, now: try Self.date(12, 3, hour: 6))
        #expect(output.hasPrefix("Next shift: Day Shift (D) 07:00–15:00 at Work on Thu, Dec 3, 2026 (today)"))
    }

    @Test("A shift in progress is reported as current, and the next one follows it")
    func shiftInProgress() throws {
        let shifts = [try Self.shift(Self.day, 12, 3), try Self.shift(Self.night, 12, 6)]
        let output = Self.render(shifts, now: try Self.date(12, 3, hour: 10))
        #expect(output == """
            Current shift: Day Shift (D) 07:00–15:00 at Work, in progress until 15:00 on Thu, Dec 3, 2026 (today)
            Next shift: Night (N) 19:00–07:00 at Work on Sun, Dec 6, 2026 (in 3 days)
            Next day off: Fri, Dec 4, 2026 (tomorrow)
            """)
    }

    @Test("An overnight shift from yesterday is still current until it ends")
    func overnightFromYesterday() throws {
        let shifts = [try Self.shift(Self.night, 12, 2), try Self.shift(Self.night, 12, 3)]
        let upcoming = UpcomingShifts.make(shifts: shifts, now: try Self.date(12, 3, hour: 5), calendar: Self.calendar)
        #expect(upcoming.current?.shiftID == shifts[0].id)
        #expect(upcoming.current?.end == (try Self.date(12, 3, hour: 7)))
        #expect(upcoming.next?.shiftID == shifts[1].id)
    }

    @Test("With two shifts in a day, the later one is next once the first has started")
    func twoShiftsInADay() throws {
        let early = ScheduledShift(eventIdentifier: "early", shiftType: Self.type("E", "Early", 6, 10), date: try Self.date(12, 3))
        let late = ScheduledShift(eventIdentifier: "late", shiftType: Self.type("L", "Late", 16, 22), date: try Self.date(12, 3))
        let upcoming = UpcomingShifts.make(shifts: [late, early], now: try Self.date(12, 3, hour: 11), calendar: Self.calendar)
        #expect(upcoming.current == nil)
        #expect(upcoming.next?.shiftID == late.id)
    }

    @Test("Sick days are not the next shift")
    func sickDaySkipped() throws {
        let shifts = [try Self.shift(Self.day, 12, 4, sick: true), try Self.shift(Self.day, 12, 7)]
        let upcoming = UpcomingShifts.make(shifts: shifts, now: try Self.date(12, 3, hour: 12), calendar: Self.calendar)
        #expect(upcoming.next?.shiftID == shifts[1].id)
    }

    @Test("Time off is not the next shift")
    func timeOffIsNotNextShift() throws {
        // The reported schedule: Vacation comes before the next worked shift.
        let shifts = [try Self.shift(Self.vacation, 12, 4), try Self.shift(Self.vacation, 12, 5), try Self.shift(Self.day, 12, 7)]
        let upcoming = UpcomingShifts.make(shifts: shifts, now: try Self.date(12, 3, hour: 12), calendar: Self.calendar)
        #expect(upcoming.next?.shiftID == shifts[2].id)
    }

    @Test("Time off today is not a shift in progress")
    func timeOffIsNotCurrent() throws {
        let shifts = [try Self.shift(Self.vacation, 12, 3)]
        let upcoming = UpcomingShifts.make(shifts: shifts, now: try Self.date(12, 3, hour: 12), calendar: Self.calendar)
        #expect(upcoming.current == nil)
        #expect(upcoming.next == nil)
    }

    @Test("A vacation day counts as the next day off")
    func timeOffIsDayOff() throws {
        let shifts = [try Self.shift(Self.day, 12, 3), try Self.shift(Self.vacation, 12, 4)]
        let output = Self.render(shifts, now: try Self.date(12, 3, hour: 6))
        #expect(output.hasSuffix("Next day off: Fri, Dec 4, 2026 (tomorrow), Vacation"))
    }

    @Test("With nothing ahead, it says so up to the horizon")
    func nothingAhead() throws {
        let output = Self.render([], now: try Self.date(12, 3, hour: 12))
        #expect(output == """
            Next shift: none scheduled through Tue, Mar 2, 2027
            Next day off: Thu, Dec 3, 2026 (today)
            """)
    }
}
