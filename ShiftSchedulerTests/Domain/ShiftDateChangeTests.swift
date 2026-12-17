import Foundation
import Testing

@testable import ShiftScheduler

/// Moving a scheduled shift to another date from Shift Details: the staged
/// draft change, the move plan with its overlap check, and undo / redo.
@MainActor
@Suite("Shift date change")
struct ShiftDateChangeTests {

    // MARK: - Fixtures

    private static let calendar = Calendar.current

    private static func date(_ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)) ?? Date(timeIntervalSince1970: 0)
    }

    private static func time(_ hour: Int) -> HourMinuteTime {
        HourMinuteTime(hour: hour, minute: 0)
    }

    private static let location = Location(name: "Work", address: "1 Main St")

    private static let dayShift = ShiftType(
        id: UUID(uuidString: "00000000-0000-0000-0000-0000000000D1") ?? UUID(),
        symbol: "D",
        duration: .scheduled(from: time(7), to: time(15)),
        title: "Day Shift",
        description: "",
        location: location
    )

    private static let nightShift = ShiftType(
        id: UUID(uuidString: "00000000-0000-0000-0000-0000000000E1") ?? UUID(),
        symbol: "N",
        duration: .scheduled(from: time(23), to: time(7)),
        title: "Night Shift",
        description: "",
        location: location
    )

    private static func dateChangedEntry(from oldDay: Date, to newDay: Date?) -> ChangeLogEntry {
        ChangeLogEntry(
            timestamp: date(17),
            userId: UUID(),
            userDisplayName: "Tester",
            changeType: .dateChanged,
            scheduledShiftDate: oldDay,
            oldShiftSnapshot: ShiftSnapshot(from: dayShift),
            newShiftSnapshot: ShiftSnapshot(from: dayShift),
            newScheduledShiftDate: newDay
        )
    }

    // MARK: - Draft

    @Test("Changing the draft's date stages a move to the new date")
    func draftStagesMove() {
        // Given
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: Self.dayShift, date: Self.date(20))
        var draft = ShiftDraft(shift: shift)

        // When
        draft.date = Self.date(22)

        // Then
        #expect(draft.changes(from: shift).contains(.moveDate(to: Self.date(22))))
    }

    @Test("Picking another time on the same day is not a date change")
    func draftSameDayIsNoChange() {
        // Given
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: Self.dayShift, date: Self.date(20))
        var draft = ShiftDraft(shift: shift)

        // When
        draft.date = Self.date(20, hour: 14)

        // Then
        #expect(draft.changes(from: shift).isEmpty)
    }

    // MARK: - Move plan

    @Test("A move keeps the shift's event, type and notes and changes only its date")
    func moveKeepsIdentity() throws {
        // Given
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: Self.dayShift, date: Self.date(20), notes: "Bring badge")

        // When
        let moved = try ShiftMove.plan(shift, to: Self.date(22), among: [shift]).get()

        // Then
        #expect(moved.id == shift.id)
        #expect(moved.eventIdentifier == "e1")
        #expect(moved.shiftType == Self.dayShift)
        #expect(moved.notes == "Bring badge")
        #expect(moved.date == Self.date(22))
        #expect(moved.endDate == Self.date(22))
    }

    @Test("An overnight shift keeps running into the next day after a move")
    func moveKeepsOvernightLength() throws {
        // Given
        let shift = ScheduledShift(eventIdentifier: "n1", shiftType: Self.nightShift, date: Self.date(20))

        // When
        let moved = try ShiftMove.plan(shift, to: Self.date(22), among: [shift]).get()

        // Then
        #expect(moved.date == Self.date(22))
        #expect(moved.endDate == Self.date(23))
    }

    @Test("A move onto a day with an overlapping shift is blocked")
    func moveBlockedByOverlap() {
        // Given
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: Self.dayShift, date: Self.date(20))
        let other = ScheduledShift(eventIdentifier: "e2", shiftType: Self.dayShift, date: Self.date(22))

        // When
        let result = ShiftMove.plan(shift, to: Self.date(22), among: [shift, other])

        // Then
        #expect(result == .failure(.overlapping(date: Self.date(22), existingShifts: ["Day Shift"])))
    }

    @Test("A shift never overlaps itself")
    func moveIgnoresItself() {
        // Given
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: Self.dayShift, date: Self.date(20))

        // When
        let result = ShiftMove.plan(shift, to: Self.date(20), among: [shift])

        // Then
        #expect((try? result.get())?.date == Self.date(20))
    }

    // MARK: - Undo and redo

    @Test("Undoing a date change moves the shift back to its old date")
    func undoMovesBack() {
        // Given
        let entry = Self.dateChangedEntry(from: Self.date(20), to: Self.date(22))
        let current = ScheduledShift(eventIdentifier: "e1", shiftType: Self.dayShift, date: Self.date(22))

        // When
        let undo = ShiftHistory.mutation(for: entry, direction: .undo, shifts: [current], shiftTypes: [Self.dayShift], calendar: Self.calendar)

        // Then
        #expect(undo == .success(.move(shift: current, to: Self.date(20))))
    }

    @Test("Redoing a date change moves the shift forward again")
    func redoMovesForward() {
        // Given
        let entry = Self.dateChangedEntry(from: Self.date(20), to: Self.date(22))
        let current = ScheduledShift(eventIdentifier: "e1", shiftType: Self.dayShift, date: Self.date(20))

        // When
        let redo = ShiftHistory.mutation(for: entry, direction: .redo, shifts: [current], shiftTypes: [Self.dayShift], calendar: Self.calendar)

        // Then
        #expect(redo == .success(.move(shift: current, to: Self.date(22))))
    }

    @Test("A date change entry without its new date cannot be undone")
    func undoWithoutNewDateFails() {
        // Given
        let entry = Self.dateChangedEntry(from: Self.date(20), to: nil)
        let current = ScheduledShift(eventIdentifier: "e1", shiftType: Self.dayShift, date: Self.date(22))

        // When
        let undo = ShiftHistory.mutation(for: entry, direction: .undo, shifts: [current], shiftTypes: [Self.dayShift], calendar: Self.calendar)

        // Then
        #expect(undo == .failure(.missingSnapshot))
    }

    // MARK: - Stored change log

    @Test("Change log entries saved before date changes existed still load")
    func oldChangeLogStillDecodes() throws {
        // Given: an entry encoded the way it was before newScheduledShiftDate existed
        let entry = ChangeLogEntry(
            timestamp: Self.date(17),
            userId: UUID(),
            userDisplayName: "Tester",
            changeType: .switched,
            scheduledShiftDate: Self.date(20)
        )
        let encoded = try JSONEncoder().encode(entry)
        var object = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        object.removeValue(forKey: "newScheduledShiftDate")
        let legacy = try JSONSerialization.data(withJSONObject: object)

        // When
        let decoded = try JSONDecoder().decode(ChangeLogEntry.self, from: legacy)

        // Then
        #expect(decoded.id == entry.id)
        #expect(decoded.newScheduledShiftDate == nil)
    }
}
