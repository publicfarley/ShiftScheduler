import Testing
import Foundation
@testable import ShiftScheduler

@Suite("ShiftTypeSummary chronological ordering")
@MainActor
struct ShiftTypeSummaryTests {

    private static func date(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
        try #require(Calendar.current.date(from: DateComponents(year: year, month: month, day: day)))
    }

    private static func shift(_ type: ShiftType, on date: Date) -> ScheduledShift {
        ScheduledShift(eventIdentifier: UUID().uuidString, shiftType: type, date: date)
    }

    @Test("Same-day shifts are ordered by start time, whatever the input order")
    func sameDayOrderedByStartTime() throws {
        let night = ShiftTypeBuilder.nightShift()
        let morning = ShiftTypeBuilder.morningShift()
        let monday = try Self.date(2026, 12, 14)

        let summaries = ShiftTypeSummary.chronological(from: [
            Self.shift(night, on: monday),
            Self.shift(morning, on: monday)
        ])

        #expect(summaries.map(\.shiftType.id) == [morning.id, night.id])
    }

    @Test("Types are ordered by their earliest shift date before start time")
    func orderedByEarliestDate() throws {
        let night = ShiftTypeBuilder.nightShift()
        let morning = ShiftTypeBuilder.morningShift()
        let monday = try Self.date(2026, 12, 14)
        let tuesday = try Self.date(2026, 12, 15)
        let wednesday = try Self.date(2026, 12, 16)

        let summaries = ShiftTypeSummary.chronological(from: [
            Self.shift(morning, on: tuesday),
            Self.shift(morning, on: wednesday),
            Self.shift(night, on: monday)
        ])

        #expect(summaries.map(\.shiftType.id) == [night.id, morning.id])
        #expect(summaries.map(\.count) == [1, 2])
    }

    @Test("Shifts without a type are left out")
    func untypedShiftsIgnored() throws {
        let monday = try Self.date(2026, 12, 14)
        let untyped = ScheduledShift(eventIdentifier: "x", shiftType: nil, date: monday)

        #expect(ShiftTypeSummary.chronological(from: [untyped]).isEmpty)
    }
}
