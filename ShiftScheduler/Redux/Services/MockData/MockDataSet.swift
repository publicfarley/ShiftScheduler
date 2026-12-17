import Foundation

/// Pre-canned data shown when Mock Data Mode is on (Settings → Mock Data Mode).
/// Pure value: built from a reference date so it always looks current, and never
/// touches the user's real calendar or JSON files.
struct MockDataSet: Equatable, Sendable {
    var locations: [Location]
    var shiftTypes: [ShiftType]
    var scheduledShifts: [ScheduledShift]
    var changeLogEntries: [ChangeLogEntry]

    /// Days before the reference date covered by mock shifts.
    static let daysBefore = 45
    /// Days after the reference date covered by mock shifts.
    static let daysAfter = 75

    /// Builds the canned data set relative to `referenceDate` (normally "now").
    ///
    /// Isolated to the main actor because `ScheduledShift`, `ShiftSnapshot` and
    /// `ChangeLogEntry` initializers are main-actor isolated (module default).
    @MainActor
    static func make(referenceDate: Date, calendar: Calendar = .current) -> MockDataSet {
        let locations = makeLocations()
        let types = makeShiftTypes(locations: locations)
        let shifts = makeShifts(types: types, referenceDate: referenceDate, calendar: calendar)
        let log = makeChangeLog(types: types, referenceDate: referenceDate, calendar: calendar)
        return MockDataSet(
            locations: locations,
            shiftTypes: types,
            scheduledShifts: shifts,
            changeLogEntries: log
        )
    }

    // MARK: - Deterministic IDs

    /// Builds a UUID from a namespace byte and an index, with no optionals involved.
    nonisolated static func mockUUID(namespace: UInt8, index: Int) -> UUID {
        let value = UInt32(truncatingIfNeeded: index)
        return UUID(uuid: (
            0x4D, 0x4F, 0x43, 0x4B, 0x00, 0x00, 0x40, 0x00,
            0x80, 0x00, namespace, 0x00,
            UInt8(truncatingIfNeeded: value >> 24),
            UInt8(truncatingIfNeeded: value >> 16),
            UInt8(truncatingIfNeeded: value >> 8),
            UInt8(truncatingIfNeeded: value)
        ))
    }

    private static let locationNS: UInt8 = 1
    private static let shiftTypeNS: UInt8 = 2
    private static let shiftNS: UInt8 = 3
    private static let logNS: UInt8 = 4
    private static let userNS: UInt8 = 5

    // MARK: - Catalog

    private enum TypeIndex {
        static let day = 0
        static let evening = 1
        static let night = 2
        static let onCall = 3
        static let training = 4
        static let timeOff = 5
    }

    @MainActor
    private static func makeLocations() -> [Location] {
        [
            Location(id: mockUUID(namespace: locationNS, index: 0), name: "Riverside General Hospital", address: "1200 River Road, Springfield"),
            Location(id: mockUUID(namespace: locationNS, index: 1), name: "Eastside Urgent Care", address: "455 Maple Avenue, Springfield"),
            Location(id: mockUUID(namespace: locationNS, index: 2), name: "Education & Simulation Center", address: "78 Campus Drive, Springfield"),
            Location(id: mockUUID(namespace: locationNS, index: 3), name: "Remote / Home", address: "Virtual")
        ]
    }

    @MainActor
    private static func makeShiftTypes(locations: [Location]) -> [ShiftType] {
        func type(_ i: Int, _ symbol: String, _ title: String, _ desc: String, _ duration: ShiftDuration, _ loc: Int) -> ShiftType {
            ShiftType(
                id: mockUUID(namespace: shiftTypeNS, index: i),
                symbol: symbol,
                duration: duration,
                title: title,
                description: desc,
                location: locations[loc]
            )
        }
        return [
            type(TypeIndex.day, "☀️", "Day", "Standard day shift on the main ward.",
                 .scheduled(from: HourMinuteTime(hour: 7, minute: 0), to: HourMinuteTime(hour: 15, minute: 0)), 0),
            type(TypeIndex.evening, "🌆", "Evening", "Evening coverage at the urgent care clinic.",
                 .scheduled(from: HourMinuteTime(hour: 15, minute: 0), to: HourMinuteTime(hour: 23, minute: 0)), 1),
            type(TypeIndex.night, "🌙", "Night", "Overnight shift on the main ward.",
                 .scheduled(from: HourMinuteTime(hour: 23, minute: 0), to: HourMinuteTime(hour: 7, minute: 0)), 0),
            type(TypeIndex.onCall, "📟", "On-Call", "Evening on-call, available by pager.",
                 .scheduled(from: HourMinuteTime(hour: 17, minute: 0), to: HourMinuteTime(hour: 22, minute: 0)), 3),
            type(TypeIndex.training, "📚", "Training", "Certification and simulation training.",
                 .scheduled(from: HourMinuteTime(hour: 9, minute: 0), to: HourMinuteTime(hour: 17, minute: 0)), 2),
            type(TypeIndex.timeOff, "🏖️", "Vacation", "Planned time off.", .allDay, 3)
        ]
    }

    // MARK: - Shifts

    /// 14-day rotation; nil is a day off. Positions 0 and 1 are always worked so
    /// the reference day and the next day are populated.
    private static let rotation: [Int?] = [
        TypeIndex.day, TypeIndex.day, nil,
        TypeIndex.evening, TypeIndex.evening, nil, nil,
        TypeIndex.night, TypeIndex.night, nil,
        TypeIndex.training, TypeIndex.day, nil, nil
    ]

    @MainActor
    private static func makeShifts(types: [ShiftType], referenceDate: Date, calendar: Calendar) -> [ScheduledShift] {
        let anchor = calendar.startOfDay(for: referenceDate)
        var shifts: [ScheduledShift] = []
        var counter = 0

        func add(_ typeIndex: Int, day: Date, notes: String? = nil, sick: Bool = false, reason: String? = nil) {
            let type = types[typeIndex]
            let start: Date
            let end: Date
            switch type.duration {
            case .allDay, .variable:
                start = day
                end = day
            case .scheduled(let from, let to):
                start = calendar.date(bySettingHour: from.hour, minute: from.minute, second: 0, of: day) ?? day
                let endDay = type.duration.spansNextDay ? (calendar.date(byAdding: .day, value: 1, to: day) ?? day) : day
                end = calendar.date(bySettingHour: to.hour, minute: to.minute, second: 0, of: endDay) ?? endDay
            }
            shifts.append(ScheduledShift(
                id: mockUUID(namespace: shiftNS, index: counter),
                eventIdentifier: "mock-event-\(counter)",
                shiftType: type,
                date: start,
                endDate: end,
                notes: notes,
                isSickDay: sick,
                reason: reason
            ))
            counter += 1
        }

        let notesByOffset: [Int: String] = [
            0: "Handover at 06:45 with the night team.",
            1: "Cover the ward round for Dr. Patel.",
            -7: "Bring updated certification paperwork.",
            9: "Swapped with Sam; owe them a weekend.",
            23: "New staff orientation - buddy shift.",
            52: "Check parking permit renewal."
        ]

        for offset in -daysBefore...daysAfter {
            guard let day = calendar.date(byAdding: .day, value: offset, to: anchor) else { continue }
            let slot = ((offset % 14) + 14) % 14

            if (30...34).contains(offset) {
                add(TypeIndex.timeOff, day: day, notes: offset == 30 ? "Family trip." : nil)
                continue
            }
            if offset == -12 {
                add(TypeIndex.day, day: day, notes: "Called in sick.", sick: true, reason: "Flu")
                continue
            }
            if let typeIndex = rotation[slot] {
                add(typeIndex, day: day, notes: notesByOffset[offset])
                // Extra on-call on some long-day rotations -> two shifts on one day.
                if slot == 11 {
                    add(TypeIndex.onCall, day: day, notes: offset % 28 == 11 ? "Pager covers cardiology." : nil)
                }
            }
        }
        return shifts
    }

    // MARK: - Change log

    private struct LogSpec {
        let daysAgo: Int
        let hour: Int
        let type: ChangeType
        /// Day offset (from reference) of the affected shift.
        let shiftOffset: Int
        let old: Int?
        let new: Int?
        let reason: String?
    }

    private static let logSpecs: [LogSpec] = [
        LogSpec(daysAgo: 1, hour: 18, type: .switched, shiftOffset: 3, old: 1, new: 0, reason: "Swapped to days for a school event."),
        LogSpec(daysAgo: 2, hour: 9, type: .created, shiftOffset: 12, old: nil, new: 4, reason: nil),
        LogSpec(daysAgo: 3, hour: 20, type: .undo, shiftOffset: 5, old: 2, new: 1, reason: nil),
        LogSpec(daysAgo: 3, hour: 19, type: .switched, shiftOffset: 5, old: 1, new: 2, reason: "Picked up a night."),
        LogSpec(daysAgo: 4, hour: 7, type: .markedAsSick, shiftOffset: -4, old: 0, new: 0, reason: "Migraine"),
        LogSpec(daysAgo: 5, hour: 12, type: .created, shiftOffset: 20, old: nil, new: 3, reason: "Added on-call coverage."),
        LogSpec(daysAgo: 6, hour: 16, type: .deleted, shiftOffset: 8, old: 3, new: nil, reason: "On-call cancelled."),
        LogSpec(daysAgo: 8, hour: 8, type: .switched, shiftOffset: -2, old: 0, new: 1, reason: nil),
        LogSpec(daysAgo: 9, hour: 14, type: .redo, shiftOffset: 14, old: 4, new: 0, reason: nil),
        LogSpec(daysAgo: 9, hour: 13, type: .undo, shiftOffset: 14, old: 0, new: 4, reason: nil),
        LogSpec(daysAgo: 10, hour: 10, type: .unmarkedAsSick, shiftOffset: -9, old: 0, new: 0, reason: "Recovered, back on shift."),
        LogSpec(daysAgo: 12, hour: 21, type: .switched, shiftOffset: 1, old: 0, new: 0, reason: nil),
        LogSpec(daysAgo: 14, hour: 11, type: .created, shiftOffset: 30, old: nil, new: 5, reason: "Booked vacation."),
        LogSpec(daysAgo: 15, hour: 17, type: .switched, shiftOffset: -11, old: 2, new: 1, reason: "Shift trade with Jordan."),
        LogSpec(daysAgo: 17, hour: 9, type: .deleted, shiftOffset: 25, old: 4, new: nil, reason: "Training rescheduled."),
        LogSpec(daysAgo: 18, hour: 15, type: .created, shiftOffset: 26, old: nil, new: 4, reason: "Rescheduled training."),
        LogSpec(daysAgo: 20, hour: 7, type: .markedAsSick, shiftOffset: -12, old: 0, new: 0, reason: "Flu"),
        LogSpec(daysAgo: 22, hour: 19, type: .switched, shiftOffset: -20, old: 1, new: 3, reason: nil),
        LogSpec(daysAgo: 24, hour: 13, type: .created, shiftOffset: 17, old: nil, new: 0, reason: nil),
        LogSpec(daysAgo: 27, hour: 8, type: .switched, shiftOffset: -15, old: 0, new: 2, reason: "Needed to cover a colleague."),
        LogSpec(daysAgo: 29, hour: 16, type: .undo, shiftOffset: -17, old: 1, new: 0, reason: nil),
        LogSpec(daysAgo: 31, hour: 10, type: .deleted, shiftOffset: -14, old: 3, new: nil, reason: nil),
        LogSpec(daysAgo: 34, hour: 12, type: .created, shiftOffset: -10, old: nil, new: 1, reason: nil),
        LogSpec(daysAgo: 36, hour: 18, type: .switched, shiftOffset: -8, old: 2, new: 0, reason: "Moved off nights."),
        LogSpec(daysAgo: 39, hour: 9, type: .created, shiftOffset: -6, old: nil, new: 0, reason: nil)
    ]

    @MainActor
    private static func makeChangeLog(types: [ShiftType], referenceDate: Date, calendar: Calendar) -> [ChangeLogEntry] {
        let anchor = calendar.startOfDay(for: referenceDate)
        let userId = mockUUID(namespace: userNS, index: 0)

        func snapshot(_ index: Int?) -> ShiftSnapshot? {
            guard let index else { return nil }
            let t = types[index]
            return ShiftSnapshot(
                shiftTypeId: t.id,
                symbol: t.symbol,
                title: t.title,
                shiftDescription: t.shiftDescription,
                duration: t.duration,
                locationName: t.location.name,
                locationAddress: t.location.address
            )
        }

        let entries: [ChangeLogEntry] = logSpecs.enumerated().compactMap { index, spec in
            guard let dayAgo = calendar.date(byAdding: .day, value: -spec.daysAgo, to: anchor),
                  let timestamp = calendar.date(bySettingHour: spec.hour, minute: 0, second: 0, of: dayAgo),
                  let shiftDate = calendar.date(byAdding: .day, value: spec.shiftOffset, to: anchor)
            else { return nil }
            return ChangeLogEntry(
                id: mockUUID(namespace: logNS, index: index),
                timestamp: timestamp,
                userId: userId,
                userDisplayName: "Alex Rivera",
                changeType: spec.type,
                scheduledShiftDate: shiftDate,
                oldShiftSnapshot: snapshot(spec.old),
                newShiftSnapshot: snapshot(spec.new),
                reason: spec.reason
            )
        }
        return entries.sorted { $0.timestamp > $1.timestamp }
    }
}
