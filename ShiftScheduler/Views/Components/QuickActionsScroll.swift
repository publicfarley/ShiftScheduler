import Foundation

/// Where the Schedule list scrolls when a card's Quick Actions are shown or hidden.
/// `nil` means the list should stay where it is.
nonisolated enum QuickActionsScroll {
    /// The offset that brings the bottom of the revealed actions up to `visibleBottom`.
    static func revealOffset(current: CGFloat, actionsBottom: CGFloat, visibleBottom: CGFloat) -> CGFloat? {
        let hidden = actionsBottom - visibleBottom
        return hidden > 0 ? current + hidden : nil
    }

    /// The offset to slide back to once the actions are hidden again. Only ever moves
    /// back toward the top, so it doesn't undo scrolling the user has done since.
    static func restoreOffset(current: CGFloat, beforeReveal: CGFloat) -> CGFloat? {
        beforeReveal < current ? beforeReveal : nil
    }
}
