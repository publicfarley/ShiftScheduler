import Foundation

struct ShiftTypeSummary: Identifiable, Equatable {
    let id: UUID
    let shiftType: ShiftType
    let count: Int

    init(shiftType: ShiftType, count: Int) {
        self.id = shiftType.id
        self.shiftType = shiftType
        self.count = count
    }
}

extension ShiftTypeSummary {
    /// One summary per shift type, ordered chronologically by each type's
    /// earliest shift (date, then start time), so a Day shift on Monday comes
    /// before a Night shift on the same Monday.
    static func chronological(from shifts: [ScheduledShift]) -> [ShiftTypeSummary] {
        Dictionary(grouping: shifts.filter { $0.shiftType != nil }, by: { $0.shiftType?.id })
            .compactMap { (_, group) -> (summary: ShiftTypeSummary, first: Date)? in
                guard let first = group.min(by: { $0.actualStartDateTime() < $1.actualStartDateTime() }),
                      let shiftType = first.shiftType else { return nil }
                return (ShiftTypeSummary(shiftType: shiftType, count: group.count), first.actualStartDateTime())
            }
            .sorted {
                if $0.first != $1.first { return $0.first < $1.first }
                return $0.summary.shiftType.title.localizedCaseInsensitiveCompare($1.summary.shiftType.title) == .orderedAscending
            }
            .map(\.summary)
    }
}
