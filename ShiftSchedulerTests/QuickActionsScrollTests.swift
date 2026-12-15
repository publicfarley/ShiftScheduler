import Testing
import Foundation
@testable import ShiftScheduler

@Suite("Quick Actions scrolling")
struct QuickActionsScrollTests {
    @Test("Actions below the visible area scroll up by exactly the hidden amount")
    func revealsHiddenActions() {
        #expect(QuickActionsScroll.revealOffset(current: 20, actionsBottom: 870, visibleBottom: 700) == 190)
    }

    @Test("Actions already in view don't move the list", arguments: [500.0, 700.0])
    func leavesVisibleActions(actionsBottom: CGFloat) {
        #expect(QuickActionsScroll.revealOffset(current: 20, actionsBottom: actionsBottom, visibleBottom: 700) == nil)
    }

    @Test("Hiding the actions slides back to where the list was")
    func restoresOffset() {
        #expect(QuickActionsScroll.restoreOffset(current: 190, beforeReveal: 20) == 20)
    }

    @Test("Hiding never pushes the list further up than the user has it", arguments: [0.0, 20.0])
    func respectsManualScroll(current: CGFloat) {
        #expect(QuickActionsScroll.restoreOffset(current: current, beforeReveal: 20) == nil)
    }
}
