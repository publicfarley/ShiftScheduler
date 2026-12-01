import SwiftUI

extension View {
    /// Caps content at a readable width and centers it in wider windows.
    /// Has no effect when the window is narrower than `maxWidth` (iPhone, narrow iPad windows).
    func readableContentWidth(_ maxWidth: CGFloat = AdaptiveLayout.readableContentWidth) -> some View {
        frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
    }
}
