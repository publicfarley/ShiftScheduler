import CoreGraphics

/// Pure, testable layout decisions driven by the *window's* available width,
/// never by device idiom. Thresholds are content constraints: a pane is shown
/// side by side only when each pane gets at least its minimum usable width.
nonisolated enum AdaptiveLayout {
    enum PaneMode: Equatable, Sendable {
        /// One column; panes stack vertically (iPhone, narrow iPad windows).
        case single
        /// Two panes side by side.
        case split
    }

    /// Comfortable maximum width for reading-oriented content (lists, forms, logs)
    /// so lines don't stretch across a full-width iPad window.
    static let readableContentWidth: CGFloat = 720

    /// Default spacing between side-by-side panes.
    static let paneSpacing: CGFloat = 20

    /// Returns `.split` when both panes fit at their minimum widths plus spacing.
    static func paneMode(
        availableWidth: CGFloat,
        minimumPrimaryWidth: CGFloat,
        minimumSecondaryWidth: CGFloat,
        spacing: CGFloat = paneSpacing
    ) -> PaneMode {
        let required = minimumPrimaryWidth + minimumSecondaryWidth + spacing
        return availableWidth >= required ? .split : .single
    }

    // MARK: - Screen-specific policies

    /// Today: Today and Tomorrow cards side by side.
    static func todayMode(availableWidth: CGFloat) -> PaneMode {
        paneMode(availableWidth: availableWidth, minimumPrimaryWidth: 340, minimumSecondaryWidth: 340)
    }
}
