import Testing
import Foundation
@testable import ShiftScheduler

@MainActor
@Suite("MockDataCalendarService Tests")
struct MockDataCalendarServiceTests {
    // MARK: - Fixtures

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
    }

    private static let location = Location(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1") ?? UUID(), name: "HQ", address: "1 Main St")

    private static let dayType = ShiftType(
        id: UUID(uuidString: "00000000-0000-0000-0000-0000000000B1") ?? UUID(),
        symbol: "D", duration: .scheduled(from: HourMinuteTime(hour: 7, minute: 0), to: HourMinuteTime(hour: 15, minute: 0)),
        title: "Day", description: "Day shift", location: location
    )

    private static let nightType = ShiftType(
        id: UUID(uuidString: "00000000-0000-0000-0000-0000000000B2") ?? UUID(),
        symbol: "N", duration: .scheduled(from: HourMinuteTime(hour: 23, minute: 0), to: HourMinuteTime(hour: 7, minute: 0)),
        title: "Night", description: "Night shift", location: location
    )

    private static let fixedNow = date(2025, 6, 15)

    private static func shift(_ id: String, _ type: ShiftType, _ day: Date) -> ScheduledShift {
        ScheduledShift(
            id: UUID(),
            eventIdentifier: id,
            shiftType: type,
            date: day,
            endDate: type.duration.spansNextDay ? calendar.date(byAdding: .day, value: 1, to: day) : day
        )
    }

    private static func makeService() -> MockDataCalendarService {
        let dataSet = MockDataSet(
            locations: [location],
            shiftTypes: [dayType, nightType],
            scheduledShifts: [
                shift("e1", dayType, date(2025, 6, 10)),
                shift("e2", dayType, date(2025, 6, 12)),
                shift("e3", nightType, date(2025, 6, 20)),
                shift("e4", dayType, date(2025, 12, 1))
            ],
            changeLogEntries: []
        )
        let now = fixedNow
        return MockDataCalendarService(dataSet: dataSet, calendar: calendar, now: { now })
    }

    // MARK: - Tests

    @Test("Always authorized")
    func authorized() async throws {
        let service = Self.makeService()
        #expect(try await service.isCalendarAuthorized())
        #expect(try await service.requestCalendarAccess())
    }

    @Test("loadShifts filters by date range and sorts")
    func rangeFiltering() async throws {
        let service = Self.makeService()
        let result = try await service.loadShifts(from: Self.date(2025, 6, 11), to: Self.date(2025, 6, 21))
        #expect(result.map(\.eventIdentifier) == ["e2", "e3"])
    }

    @Test("Overnight shift ending in range is included")
    func overnightIncluded() async throws {
        let service = Self.makeService()
        // e3 starts 23:00 Jun 20 and ends 07:00 Jun 21
        let result = try await service.loadShifts(from: Self.date(2025, 6, 21), to: Self.date(2025, 6, 22))
        #expect(result.map(\.eventIdentifier) == ["e3"])
    }

    @Test("Created shift is returned by later loads")
    func createThenLoad() async throws {
        let service = Self.makeService()
        let created = try await service.createShiftEvent(date: Self.date(2025, 6, 14), shiftType: Self.dayType, notes: "bring badge")
        #expect(created.eventIdentifier == "mock-event-new-1")
        #expect(created.notes == "bring badge")
        #expect(created.date == Self.date(2025, 6, 14))

        let loaded = try await service.loadShifts(from: Self.date(2025, 6, 14), to: Self.date(2025, 6, 15))
        #expect(loaded.map(\.eventIdentifier) == ["mock-event-new-1"])

        let second = try await service.createShiftEvent(date: Self.date(2025, 6, 16), shiftType: Self.dayType, notes: nil)
        #expect(second.eventIdentifier == "mock-event-new-2")
    }

    @Test("Creating an overlapping shift throws")
    func createOverlapThrows() async throws {
        let service = Self.makeService()
        await #expect(throws: ScheduleError.self) {
            _ = try await service.createShiftEvent(date: Self.date(2025, 6, 10), shiftType: Self.dayType, notes: nil)
        }
    }

    @Test("Delete removes the shift; unknown id throws")
    func deleteRemoves() async throws {
        let service = Self.makeService()
        try await service.deleteShiftEvent(eventIdentifier: "e1")
        let loaded = try await service.loadShifts(from: Self.date(2025, 6, 1), to: Self.date(2025, 7, 1))
        #expect(loaded.map(\.eventIdentifier) == ["e2", "e3"])

        await #expect(throws: ScheduleError.self) {
            try await service.deleteShiftEvent(eventIdentifier: "missing")
        }
    }

    @Test("Batch delete counts only existing events")
    func batchDelete() async throws {
        let service = Self.makeService()
        let count = try await service.deleteMultipleShiftEvents(["e1", "e2", "nope"])
        #expect(count == 2)
    }

    @Test("Update changes the shift type")
    func updateChangesType() async throws {
        let service = Self.makeService()
        try await service.updateShiftEvent(eventIdentifier: "e1", newShiftType: Self.nightType, date: Self.date(2025, 6, 10))
        let loaded = try await service.loadShifts(from: Self.date(2025, 6, 10), to: Self.date(2025, 6, 11))
        #expect(loaded.first?.shiftType?.id == Self.nightType.id)
        #expect(loaded.first?.endDate == Self.date(2025, 6, 11))
    }

    @Test("Notes update sets and clears notes")
    func notesUpdate() async throws {
        let service = Self.makeService()
        try await service.updateShiftNotes(eventIdentifier: "e2", notes: "Cover for Sam")
        var loaded = try await service.loadShifts(from: Self.date(2025, 6, 12), to: Self.date(2025, 6, 13))
        #expect(loaded.first?.notes == "Cover for Sam")

        try await service.updateShiftNotes(eventIdentifier: "e2", notes: "")
        loaded = try await service.loadShifts(from: Self.date(2025, 6, 12), to: Self.date(2025, 6, 13))
        #expect(loaded.first?.notes == nil)
    }

    @Test("Sick day mark and unmark")
    func sickDay() async throws {
        let service = Self.makeService()
        try await service.markShiftAsSick(eventIdentifier: "e2", isSickDay: true, reason: "Flu")
        var loaded = try await service.loadShifts(from: Self.date(2025, 6, 12), to: Self.date(2025, 6, 13))
        #expect(loaded.first?.isSickDay == true)
        #expect(loaded.first?.reason == "Flu")

        try await service.markShiftAsSick(eventIdentifier: "e2", isSickDay: false, reason: nil)
        loaded = try await service.loadShifts(from: Self.date(2025, 6, 12), to: Self.date(2025, 6, 13))
        #expect(loaded.first?.isSickDay == false)
        #expect(loaded.first?.reason == nil)
    }

    @Test("loadShiftsAroundMonth returns the sliding window range")
    func aroundMonth() async throws {
        let service = Self.makeService()
        let result = try await service.loadShiftsAroundMonth(Self.date(2025, 6, 18), monthOffset: 1)
        #expect(result.rangeStart == Self.date(2025, 5, 1))
        #expect(result.rangeEnd == Self.date(2025, 8, 1))
        #expect(result.shifts.map(\.eventIdentifier) == ["e1", "e2", "e3"])
    }

    @Test("Updating a shift type cascades to existing shifts")
    func cascade() async throws {
        let service = Self.makeService()
        var renamed = Self.dayType
        renamed.title = "Early"
        let count = try await service.updateEventsWithShiftType(renamed)
        #expect(count == 3) // e1, e2 and e4 all use the Day type
        let loaded = try await service.loadShifts(from: Self.date(2025, 6, 10), to: Self.date(2025, 6, 11))
        #expect(loaded.first?.shiftType?.title == "Early")
    }

    @Test("Shift data and calendar audit helpers are coherent")
    func auditAndData() async throws {
        let service = Self.makeService()
        let data = try await service.loadShiftData(from: Self.date(2025, 6, 10), to: Self.date(2025, 6, 11))
        #expect(data.first?.title == "D: Day")
        #expect(data.first?.shiftTypeId == Self.dayType.id)

        let calendars = try await service.availableCalendars()
        #expect(calendars.count == 1)
        guard let first = calendars.first else { return }
        let events = try await service.loadCalendarEvents(calendarIdentifier: first.id, from: Self.date(2025, 6, 10), through: Self.date(2025, 6, 12))
        #expect(events.map(\.title) == ["D: Day", "D: Day"])

        let recovery = try await service.recoverShiftTypeData()
        #expect(recovery.shiftTypes.isEmpty)
        #expect(recovery.locations.isEmpty)
    }
}
