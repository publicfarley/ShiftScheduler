import Testing
import Foundation
@testable import ShiftScheduler

@Suite("PendingChangeSummary")
@MainActor
struct PendingChangeSummaryTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }
    private static let locale = Locale(identifier: "en_US_POSIX")
    private static let day = ShiftTypeBuilder(symbol: "D", title: "Day").build()
    private static let night = ShiftTypeBuilder(symbol: "N", title: "Night").build()

    private static func friday() throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 4)))
    }

    private static func summary(_ change: PendingChange) -> PendingChangeSummary {
        PendingChangeSummary(change, calendar: calendar, locale: locale)
    }

    @Test("A switch shows the old type crossed to the new one, with the reason")
    func switchSummary() throws {
        let shift = ScheduledShift(eventIdentifier: "fri", shiftType: Self.night, date: try Self.friday())
        let summary = Self.summary(.switchType(shift: shift, to: Self.day, reason: "swapped with Sam"))
        #expect(summary == PendingChangeSummary(
            heading: "Switch shift",
            dayLabel: "Fri, Dec 4, 2026",
            from: .init(symbol: "N", title: "Night"),
            to: .init(symbol: "D", title: "Day"),
            reason: "swapped with Sam",
            isDestructive: false
        ))
    }

    @Test("An add has only a new side; a delete has only an old side and is destructive")
    func addAndDelete() throws {
        let add = Self.summary(.add(date: try Self.friday(), shiftType: Self.day, notes: ""))
        #expect(add.from == nil)
        #expect(add.to == .init(symbol: "D", title: "Day"))
        #expect(add.reason == nil)
        #expect(!add.isDestructive)

        let shift = ScheduledShift(eventIdentifier: "fri", shiftType: Self.night, date: try Self.friday())
        let delete = Self.summary(.delete(shift: shift, reason: nil))
        #expect(delete.from == .init(symbol: "N", title: "Night"))
        #expect(delete.to == nil)
        #expect(delete.isDestructive)
    }

    @Test("Undo shows the change in reverse; redo shows it forwards")
    func undoRedo() throws {
        let entry = ChangeLogEntry(
            timestamp: try Self.friday(),
            userId: UUID(),
            userDisplayName: "Sam",
            changeType: .switched,
            scheduledShiftDate: try Self.friday(),
            oldShiftSnapshot: ShiftSnapshot(from: Self.night),
            newShiftSnapshot: ShiftSnapshot(from: Self.day)
        )
        let undo = Self.summary(.undo(entry))
        #expect(undo.heading == "Undo switched")
        #expect(undo.from?.title == "Day")
        #expect(undo.to?.title == "Night")

        let redo = Self.summary(.redo(entry))
        #expect(redo.from?.title == "Night")
        #expect(redo.to?.title == "Day")
    }
}
