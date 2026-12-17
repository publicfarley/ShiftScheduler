import Foundation
import Testing

@testable import ShiftScheduler

/// The "Project" shift: a shift type whose start and end times are chosen for
/// each scheduled shift, can be changed later, and go through undo and history.
@MainActor
@Suite("Project shift (times set per shift)")
struct ProjectShiftTests {

    // MARK: - Fixtures

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
    }

    private static func time(_ hour: Int, _ minute: Int = 0) -> HourMinuteTime {
        HourMinuteTime(hour: hour, minute: minute)
    }

    private static let location = Location(name: "Office", address: "1 Main St")

    private static let project = ShiftType(
        id: UUID(uuidString: "00000000-0000-0000-0000-00000000C0DE") ?? UUID(),
        symbol: "P",
        duration: .variable,
        title: "Project",
        description: "",
        location: location
    )

    private static let day = ShiftType(
        symbol: "D",
        duration: .scheduled(from: time(7), to: time(15)),
        title: "Day",
        description: "",
        location: location
    )

    private static let friday = date(2026, 12, 18)

    private static func entry(_ change: ChangeType, old: ShiftType?, new: ShiftType?) -> ChangeLogEntry {
        ChangeLogEntry(
            timestamp: friday,
            userId: UUID(),
            userDisplayName: "Tester",
            changeType: change,
            scheduledShiftDate: friday,
            oldShiftSnapshot: old.map(ShiftSnapshot.init(from:)),
            newShiftSnapshot: new.map(ShiftSnapshot.init(from:))
        )
    }

    // MARK: - ShiftDuration.variable

    @Test("A Project type has no fixed times and says so")
    func variableDuration() {
        let duration = ShiftDuration.variable
        #expect(duration.isVariable)
        #expect(!duration.isAllDay)
        #expect(duration.startTime == nil)
        #expect(duration.endTime == nil)
        #expect(duration.times == nil)
        #expect(!duration.spansNextDay)
        #expect(duration.isValidDuration)
        #expect(duration.timeRangeString == ShiftDuration.variableTimesLabel)
    }

    @Test("The variable duration survives a JSON round trip, and older cases still decode")
    func variableCodable() throws {
        for duration in [ShiftDuration.variable, .allDay, .scheduled(from: Self.time(9), to: Self.time(17))] {
            let data = try JSONEncoder().encode(duration)
            #expect(try JSONDecoder().decode(ShiftDuration.self, from: data) == duration)
        }
        let type = try JSONDecoder().decode(ShiftType.self, from: try JSONEncoder().encode(Self.project))
        #expect(type.hasVariableTimes)
    }

    @Test("withTimes gives the type a shift's own times and keeps everything else")
    func withTimes() {
        let scheduled = Self.project.withTimes(from: Self.time(22), to: Self.time(2))
        #expect(scheduled.id == Self.project.id)
        #expect(scheduled.title == "Project")
        #expect(!scheduled.hasVariableTimes)
        #expect(scheduled.duration == .scheduled(from: Self.time(22), to: Self.time(2)))
        #expect(scheduled.duration.spansNextDay)
    }

    // MARK: - Loading a scheduled Project shift

    @Test("A loaded Project shift shows the times of its own calendar event")
    func loadedShiftUsesEventTimes() {
        let data = ScheduledShiftData(
            eventIdentifier: "evt",
            shiftTypeId: Self.project.id,
            startDate: Self.friday,
            endDate: Self.friday,
            title: "P: Project",
            notes: "Alpha",
            eventTimes: (Self.time(9, 30), Self.time(14))
        )

        let shift = ScheduledShift(from: data, shiftType: Self.project)

        #expect(shift.hasCustomTimes)
        #expect(shift.canEditTimes)
        #expect(shift.shiftType?.duration == .scheduled(from: Self.time(9, 30), to: Self.time(14)))
        #expect(shift.notes == "Alpha")
    }

    @Test("A fixed-time type ignores the event's times")
    func fixedTypeIgnoresEventTimes() {
        let data = ScheduledShiftData(
            eventIdentifier: "evt",
            shiftTypeId: Self.day.id,
            startDate: Self.friday,
            endDate: Self.friday,
            title: "D: Day",
            eventTimes: (Self.time(9), Self.time(10))
        )

        let shift = ScheduledShift(from: data, shiftType: Self.day)

        #expect(!shift.hasCustomTimes)
        #expect(!shift.canEditTimes)
        #expect(shift.shiftType == Self.day)
    }

    @Test("A Project shift that crosses midnight overlaps the next morning's shift")
    func crossesMidnight() {
        let lateProject = ScheduledShift(
            eventIdentifier: "p",
            shiftType: Self.project.withTimes(from: Self.time(22), to: Self.time(8)),
            date: Self.friday,
            hasCustomTimes: true
        )
        let saturday = Self.calendar.date(byAdding: .day, value: 1, to: Self.friday) ?? Self.friday
        let morning = ScheduledShift(eventIdentifier: "d", shiftType: Self.day, date: saturday)

        #expect(lateProject.spansDays == 2)
        #expect(lateProject.overlaps(with: morning))
    }

    // MARK: - Times picker

    @Test("The picker summary waits for both times, rejects equal times and flags the next day")
    func timesSummary() {
        #expect(ShiftTimesSummary(start: nil, end: Self.time(9)) == nil)
        #expect(ShiftTimesSummary(start: Self.time(9), end: Self.time(9))?.isValid == false)
        #expect(ShiftTimesSummary(start: Self.time(9), end: Self.time(17, 30))?.text == "8h 30m")
        #expect(ShiftTimesSummary(start: Self.time(22), end: Self.time(2))?.text == "4h, ends the next day")
        #expect(ShiftTimesSummary.isComplete(start: Self.time(9), end: Self.time(12)))
        #expect(!ShiftTimesSummary.isComplete(start: Self.time(9), end: nil))
    }

    // MARK: - Shift Details draft

    @Test("Changing a Project shift's times in Shift Details produces an updateTimes change first")
    func draftTimes() {
        let shift = ScheduledShift(
            eventIdentifier: "p",
            shiftType: Self.project.withTimes(from: Self.time(9), to: Self.time(12)),
            date: Self.friday,
            notes: "Alpha",
            hasCustomTimes: true
        )
        var draft = ShiftDraft(shift: shift)
        #expect(draft.startTime == Self.time(9))
        #expect(draft.changes(from: shift).isEmpty)

        draft.endTime = Self.time(15)
        draft.notes = "Alpha (ran long)"

        #expect(draft.changes(from: shift) == [
            .updateTimes(start: Self.time(9), end: Self.time(15)),
            .updateNotes("Alpha (ran long)")
        ])
    }

    @Test("A fixed-time shift never produces a times change")
    func draftTimesFixedShift() {
        let shift = ScheduledShift(eventIdentifier: "d", shiftType: Self.day, date: Self.friday)
        var draft = ShiftDraft(shift: shift)
        draft.startTime = Self.time(8)
        draft.endTime = Self.time(9)

        #expect(draft.changes(from: shift).isEmpty)
    }

    // MARK: - Undo and redo

    @Test("Undoing a time change puts the old times back on the same shift")
    func undoTimesChange() {
        let before = Self.project.withTimes(from: Self.time(9), to: Self.time(12))
        let after = Self.project.withTimes(from: Self.time(9), to: Self.time(15))
        let current = ScheduledShift(eventIdentifier: "p", shiftType: after, date: Self.friday, hasCustomTimes: true)
        let entry = Self.entry(.timesChanged, old: before, new: after)

        let undo = ShiftHistory.mutation(for: entry, direction: .undo, shifts: [current], shiftTypes: [Self.project], calendar: Self.calendar)
        #expect(undo == .success(.retime(shift: current, from: Self.time(9), to: Self.time(12))))

        let redo = ShiftHistory.mutation(for: entry, direction: .redo, shifts: [current], shiftTypes: [Self.project], calendar: Self.calendar)
        #expect(redo == .success(.retime(shift: current, from: Self.time(9), to: Self.time(15))))
    }

    @Test("Undoing a deleted Project shift recreates it with its times, not the bare template")
    func undoDeletedProject() {
        let scheduled = Self.project.withTimes(from: Self.time(13), to: Self.time(17))
        let entry = Self.entry(.deleted, old: scheduled, new: nil)

        let undo = ShiftHistory.mutation(for: entry, direction: .undo, shifts: [], shiftTypes: [Self.project], calendar: Self.calendar)

        #expect(undo == .success(.create(date: Self.friday, shiftType: scheduled)))
    }

    @Test("Undoing a switch finds the shift by its new type and restores the old one")
    func undoSwitch() {
        let current = ScheduledShift(eventIdentifier: "d", shiftType: Self.day, date: Self.friday)
        let projectTimes = Self.project.withTimes(from: Self.time(10), to: Self.time(11))
        let entry = Self.entry(.switched, old: projectTimes, new: Self.day)

        let undo = ShiftHistory.mutation(for: entry, direction: .undo, shifts: [current], shiftTypes: [Self.project, Self.day], calendar: Self.calendar)

        #expect(undo == .success(.update(shift: current, to: projectTimes)))
    }

    @Test("Undo reports when the shift can no longer be found, and refuses sick-day entries")
    func undoFailures() {
        let entry = Self.entry(.created, old: nil, new: Self.day)
        #expect(ShiftHistory.mutation(for: entry, direction: .undo, shifts: [], shiftTypes: [], calendar: Self.calendar)
                == .failure(.noMatchingShift(day: Self.friday)))

        let sick = Self.entry(.markedAsSick, old: Self.day, new: nil)
        #expect(ShiftHistory.mutation(for: sick, direction: .undo, shifts: [], shiftTypes: [], calendar: Self.calendar)
                == .failure(.notReversible(.markedAsSick)))
    }

    // MARK: - Redux

    @Test("A saved time change goes onto the undo stack and clears redo")
    func reducerRecordsTimeChange() {
        var state = AppState()
        state.schedule.redoStack = [Self.entry(.switched, old: Self.day, new: Self.day)]
        let entry = Self.entry(.timesChanged, old: Self.project.withTimes(from: Self.time(9), to: Self.time(12)), new: Self.project.withTimes(from: Self.time(9), to: Self.time(15)))

        let newState = appReducer(state: state, action: .schedule(.shiftTimesUpdated(.success(entry))))

        #expect(newState.schedule.undoStack.last == entry)
        #expect(newState.schedule.redoStack.isEmpty)
        #expect(newState.schedule.isLoading == false)
    }

    // MARK: - Where times can't be picked

    @Test("The assistant won't draft adding or switching to a Project shift")
    func assistantRefusesProject() {
        func draft(_ kind: ChangeKind, on shifts: [ScheduledShift]) -> Result<PendingChange, ProposalError> {
            ChangeProposal.draft(
                .init(kind: kind, day: Self.friday, shiftTypeName: "Project", reason: nil),
                shiftsOnDay: shifts,
                shiftTypes: [Self.project, Self.day],
                undoStack: [],
                redoStack: [],
                dayLabel: "Fri"
            )
        }
        #expect(draft(.add, on: []) == .failure(.needsTimes(title: "Project")))
        let existing = ScheduledShift(eventIdentifier: "d", shiftType: Self.day, date: Self.friday)
        #expect(draft(.switchType, on: [existing]) == .failure(.needsTimes(title: "Project")))
    }

    @Test("Import leaves Project days out instead of creating shifts without times")
    func importSkipsProject() {
        let preview = ShiftImportPreview.build(
            entries: [ShiftImportParser.ParsedEntry(date: Self.friday, symbol: "P")],
            shiftTypes: [Self.project],
            existingShifts: []
        )
        #expect(preview.days.first?.status == .needsTimes(Self.project))
        #expect(preview.importableCount == 0)
    }

    @Test("The assistant's schedule digest shows each Project shift's own times")
    func digestShowsTimes() {
        let shift = ScheduledShift(
            eventIdentifier: "p",
            shiftType: Self.project.withTimes(from: Self.time(9, 30), to: Self.time(14)),
            date: Self.friday,
            hasCustomTimes: true
        )
        #expect(ScheduleDigest.summary(of: shift).contains("09:30–14:00"))
    }
}
