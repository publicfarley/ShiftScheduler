import Testing
import Foundation
@testable import ShiftScheduler

@Suite("ChangeProposal")
@MainActor
struct ChangeProposalTests {
    private static let general = LocationBuilder(name: "General", address: "1 Main St").build()
    private static let day = ShiftTypeBuilder(symbol: "D", title: "Day", location: general).build()
    private static let night = ShiftTypeBuilder(symbol: "N", title: "Night", location: general).build()
    private static let types = [day, night]
    private static let friday = Date(timeIntervalSince1970: 1_796_342_400) // fixed instant, value is opaque here

    private static func shift(_ type: ShiftType, id: String = "evt") -> ScheduledShift {
        ScheduledShift(eventIdentifier: id, shiftType: type, date: friday)
    }

    private static func entry(_ change: ChangeType) -> ChangeLogEntry {
        ChangeLogEntry(
            timestamp: friday,
            userId: UUID(),
            userDisplayName: "Sam",
            changeType: change,
            scheduledShiftDate: friday
        )
    }

    private static func draft(
        _ kind: ChangeKind,
        day: Date? = friday,
        type: String? = nil,
        reason: String? = nil,
        on shifts: [ScheduledShift] = [],
        undo: [ChangeLogEntry] = [],
        redo: [ChangeLogEntry] = []
    ) -> Result<PendingChange, ProposalError> {
        ChangeProposal.draft(
            .init(kind: kind, day: day, shiftTypeName: type, reason: reason),
            shiftsOnDay: shifts,
            shiftTypes: types,
            undoStack: undo,
            redoStack: redo,
            dayLabel: "Fri, Dec 4, 2026"
        )
    }

    // MARK: - add

    @Test("add drafts the type on the day, keeping the reason as notes")
    func add() {
        #expect(Self.draft(.add, type: "Night", reason: "cover") == .success(.add(date: Self.friday, shiftType: Self.night, notes: "cover")))
    }

    @Test("add refuses a type already scheduled that day, but allows a second different type")
    func addDuplicate() {
        let existing = Self.shift(Self.night)
        #expect(Self.draft(.add, type: "Night", on: [existing]) == .failure(.alreadyScheduled(day: "Fri, Dec 4, 2026", title: "Night")))
        #expect(Self.draft(.add, type: "Day", on: [existing]) == .success(.add(date: Self.friday, shiftType: Self.day, notes: nil)))
    }

    @Test("add needs a day and a known shift type")
    func addMissingParts() {
        #expect(Self.draft(.add, day: nil, type: "Day") == .failure(.missingDay))
        #expect(Self.draft(.add, type: nil) == .failure(.missingShiftType))
        #expect(Self.draft(.add, type: "Evening") == .failure(.unknownShiftType("Evening")))
    }

    @Test("A blank reason is treated as no reason")
    func blankReason() {
        #expect(Self.draft(.add, type: "Day", reason: "  ") == .success(.add(date: Self.friday, shiftType: Self.day, notes: nil)))
    }

    // MARK: - switchType

    @Test("switchType drafts the day's only shift to the new type")
    func switchType() {
        let existing = Self.shift(Self.night)
        #expect(Self.draft(.switchType, type: "Day", reason: "swap", on: [existing]) == .success(.switchType(shift: existing, to: Self.day, reason: "swap")))
    }

    @Test("switchType refuses an empty day, a crowded day, or the same type")
    func switchTypeFailures() {
        #expect(Self.draft(.switchType, type: "Day") == .failure(.nothingToSwitch(day: "Fri, Dec 4, 2026", title: "Day")))
        let crowded = [Self.shift(Self.day, id: "a"), Self.shift(Self.night, id: "b")]
        #expect(Self.draft(.switchType, type: "Day", on: crowded) == .failure(.severalShifts(day: "Fri, Dec 4, 2026", titles: ["Day", "Night"])))
        #expect(Self.draft(.switchType, type: "Night", on: [Self.shift(Self.night)]) == .failure(.alreadyThatType(day: "Fri, Dec 4, 2026", title: "Night")))
        #expect(Self.draft(.switchType, day: nil, type: "Day") == .failure(.missingDay))
    }

    // MARK: - delete

    @Test("delete drafts the day's only shift")
    func delete() {
        let existing = Self.shift(Self.night)
        #expect(Self.draft(.delete, reason: "sick", on: [existing]) == .success(.delete(shift: existing, reason: "sick")))
    }

    @Test("delete on a crowded day uses the shift type to pick one")
    func deleteCrowded() {
        let dayShift = Self.shift(Self.day, id: "a")
        let nightShift = Self.shift(Self.night, id: "b")
        #expect(Self.draft(.delete, type: "night", on: [dayShift, nightShift]) == .success(.delete(shift: nightShift, reason: nil)))
        #expect(Self.draft(.delete, on: [dayShift, nightShift]) == .failure(.severalShifts(day: "Fri, Dec 4, 2026", titles: ["Day", "Night"])))
    }

    @Test("delete on an empty day says there is no shift")
    func deleteEmpty() {
        #expect(Self.draft(.delete) == .failure(.noShift(day: "Fri, Dec 4, 2026")))
    }

    // MARK: - undo / redo

    @Test("undo and redo take the top of their stack, without needing a day")
    func undoRedo() {
        let older = Self.entry(.created)
        let newer = Self.entry(.switched)
        #expect(Self.draft(.undo, day: nil, undo: [older, newer]) == .success(.undo(newer)))
        #expect(Self.draft(.redo, day: nil, redo: [older]) == .success(.redo(older)))
    }

    @Test("undo and redo with empty stacks say there is nothing to do")
    func undoRedoEmpty() {
        #expect(Self.draft(.undo, day: nil) == .failure(.nothingToUndo))
        #expect(Self.draft(.redo, day: nil) == .failure(.nothingToRedo))
    }
}
