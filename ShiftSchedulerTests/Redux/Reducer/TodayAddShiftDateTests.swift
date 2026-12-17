import Foundation
import Testing

@testable import ShiftScheduler

/// Adding a shift from the Today screen for a chosen date (e.g. tomorrow), and
/// picking a shift from a 7 Day Outlook card.
@MainActor
@Suite("Today add shift date and outlook card")
struct TodayAddShiftDateTests {

    private static func date(_ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day)) ?? Date(timeIntervalSince1970: 0)
    }

    // MARK: - FR-3 Add shift for a date

    @Test("Add Shift for a date opens the sheet with that date preselected")
    func addShiftForDatePreselects() {
        // When
        let state = todayReducer(state: TodayState(), action: .addShiftTapped(for: Self.date(18)))

        // Then
        #expect(state.showAddShiftSheet)
        #expect(state.addShiftDate == Self.date(18))
    }

    @Test("Dismissing the sheet clears the date so Today's card adds for today")
    func dismissClearsDate() {
        // Given
        let open = todayReducer(state: TodayState(), action: .addShiftTapped(for: Self.date(18)))

        // When
        let dismissed = todayReducer(state: open, action: .addShiftSheetDismissed)
        let reopened = todayReducer(state: dismissed, action: .addShiftButtonTapped)

        // Then
        #expect(dismissed.addShiftDate == nil)
        #expect(reopened.showAddShiftSheet)
        #expect(reopened.addShiftDate == nil)
    }

    // MARK: - FR-2 Outlook card tap

    @Test("A card with one shift opens that shift's details")
    func oneShiftShowsDetails() {
        // Given
        let shift = ScheduledShift(eventIdentifier: "e1", shiftType: ShiftTypeBuilder.nightShift(), date: Self.date(19))

        // When
        let selection = OutlookCardSelection(shifts: [shift])

        // Then
        #expect(selection == .showDetails(shift))
    }

    @Test("A card with several shifts offers them in date order")
    func severalShiftsOfferChoice() {
        // Given
        let type = ShiftTypeBuilder.nightShift()
        let a = ScheduledShift(eventIdentifier: "a", shiftType: type, date: Self.date(21))
        let b = ScheduledShift(eventIdentifier: "b", shiftType: type, date: Self.date(18))
        let c = ScheduledShift(eventIdentifier: "c", shiftType: type, date: Self.date(20))

        // When
        let selection = OutlookCardSelection(shifts: [a, b, c])

        // Then
        #expect(selection == .chooseShift([b, c, a]))
    }
}
