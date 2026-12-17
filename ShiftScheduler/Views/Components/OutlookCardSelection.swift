import Foundation

/// What tapping a 7 Day Outlook card does. A card stands for every shift of
/// one type in the week, so one shift opens directly and several need a choice.
enum OutlookCardSelection: Equatable {
    /// Open this shift's details
    case showDetails(ScheduledShift)
    /// Let the user pick one of these shifts, earliest first
    case chooseShift([ScheduledShift])
    /// The card has no shifts to show
    case none

    init(shifts: [ScheduledShift]) {
        let ordered = shifts.sorted { $0.actualStartDateTime() < $1.actualStartDateTime() }
        switch ordered.count {
        case 0: self = .none
        case 1: self = .showDetails(ordered[0])
        default: self = .chooseShift(ordered)
        }
    }
}
