import Testing
import Foundation
@testable import ShiftScheduler

@Suite("MockDataSet Tests")
@MainActor
struct MockDataSetTests {

    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }

    private static var referenceDate: Date {
        let components = DateComponents(year: 2026, month: 3, day: 15, hour: 10, minute: 30)
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    private static func make() -> MockDataSet {
        MockDataSet.make(referenceDate: referenceDate, calendar: calendar)
    }

    @Test("Same inputs produce identical output")
    func deterministic() {
        #expect(Self.make() == Self.make())
        #expect(Self.make().scheduledShifts.map(\.id) == Self.make().scheduledShifts.map(\.id))
    }

    @Test("Collections are populated")
    func nonEmpty() {
        let set = Self.make()
        #expect((3...4).contains(set.locations.count))
        #expect((5...6).contains(set.shiftTypes.count))
        #expect(!set.scheduledShifts.isEmpty)
        #expect((20...30).contains(set.changeLogEntries.count))
    }

    @Test("Shifts exist today and tomorrow")
    func todayAndTomorrow() {
        let set = Self.make()
        let cal = Self.calendar
        let today = Self.referenceDate
        let tomorrow = cal.date(byAdding: .day, value: 1, to: today) ?? today
        #expect(set.scheduledShifts.contains { cal.isDate($0.date, inSameDayAs: today) })
        #expect(set.scheduledShifts.contains { cal.isDate($0.date, inSameDayAs: tomorrow) })
    }

    @Test("Includes a double-shift day, a sick day and notes")
    func variety() {
        let set = Self.make()
        let cal = Self.calendar
        let counts = Dictionary(grouping: set.scheduledShifts) { cal.startOfDay(for: $0.date) }
        #expect(counts.values.contains { $0.count >= 2 })
        #expect(set.scheduledShifts.contains { $0.isSickDay })
        #expect(set.scheduledShifts.contains { $0.notes != nil })
    }

    @Test("Shift types reference known locations and shifts reference known types")
    func referentialIntegrity() {
        let set = Self.make()
        let locationIDs = Set(set.locations.map(\.id))
        let typeIDs = Set(set.shiftTypes.map(\.id))
        #expect(set.shiftTypes.allSatisfy { locationIDs.contains($0.location.id) })
        #expect(set.scheduledShifts.allSatisfy { shift in
            shift.shiftType.map { typeIDs.contains($0.id) } ?? false
        })
        #expect(set.changeLogEntries.allSatisfy { entry in
            [entry.oldShiftSnapshot, entry.newShiftSnapshot].compactMap { $0 }.allSatisfy { typeIDs.contains($0.shiftTypeId) }
        })
    }

    @Test("Shift dates fall in the expected window")
    func dateWindow() {
        let set = Self.make()
        let cal = Self.calendar
        let anchor = cal.startOfDay(for: Self.referenceDate)
        let lower = cal.date(byAdding: .day, value: -45, to: anchor) ?? anchor
        let upper = cal.date(byAdding: .day, value: 76, to: anchor) ?? anchor
        #expect(set.scheduledShifts.allSatisfy { $0.date >= lower && $0.date < upper })
    }

    @Test("Change log is newest first and in the past")
    func changeLogOrdering() {
        let set = Self.make()
        let stamps = set.changeLogEntries.map(\.timestamp)
        #expect(stamps == stamps.sorted(by: >))
        #expect(stamps.allSatisfy { $0 < Self.referenceDate })
    }

    @Test("Event identifiers and IDs are unique")
    func uniqueness() {
        let set = Self.make()
        #expect(Set(set.scheduledShifts.map(\.eventIdentifier)).count == set.scheduledShifts.count)
        #expect(Set(set.scheduledShifts.map(\.id)).count == set.scheduledShifts.count)
        #expect(Set(set.changeLogEntries.map(\.id)).count == set.changeLogEntries.count)
    }
}
