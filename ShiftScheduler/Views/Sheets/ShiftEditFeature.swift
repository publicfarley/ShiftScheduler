import Foundation

/// Identifies which feature (tab) is presenting a shared shift-editing sheet,
/// so the sheet can dispatch to that feature's Redux actions.
enum ShiftEditFeature {
    /// Presented from the Today tab's Quick Actions
    case today
    /// Presented from the Schedule tab's Shift Details sheet
    case schedule
}
