import CoreGraphics
import Testing
@testable import ShiftScheduler

@Suite("AdaptiveLayout")
struct AdaptiveLayoutTests {
    @Test("Splits exactly at the required width")
    func splitsAtThreshold() {
        let mode = AdaptiveLayout.paneMode(
            availableWidth: 700, minimumPrimaryWidth: 340, minimumSecondaryWidth: 340, spacing: 20
        )
        #expect(mode == .split)
    }

    @Test("Stays single one point below the required width")
    func singleBelowThreshold() {
        let mode = AdaptiveLayout.paneMode(
            availableWidth: 699, minimumPrimaryWidth: 340, minimumSecondaryWidth: 340, spacing: 20
        )
        #expect(mode == .single)
    }

    @Test("Today is single on iPhone portrait widths", arguments: [CGFloat(320), 393, 440])
    func todaySingle(width: CGFloat) {
        #expect(AdaptiveLayout.todayMode(availableWidth: width) == .single)
    }

    @Test("Today splits on iPad widths", arguments: [CGFloat(744), 834, 1133, 1366])
    func todaySplit(width: CGFloat) {
        #expect(AdaptiveLayout.todayMode(availableWidth: width) == .split)
    }

    @Test("Today is single below 700pt and splits at or above")
    func todayThreshold() {
        #expect(AdaptiveLayout.todayMode(availableWidth: 699) == .single)
        #expect(AdaptiveLayout.todayMode(availableWidth: 700) == .split)
    }
}
