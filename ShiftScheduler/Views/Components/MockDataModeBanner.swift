import SwiftUI

/// Strip pinned to the top of every tab while Mock Data Mode is on, so sample data
/// is never mistaken for the user's real schedule. Tapping it opens Settings,
/// where the mode is switched off.
struct MockDataModeBanner: View {
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Image(systemName: "theatermasks.fill")
                Text("Mock Data Mode")
                    .fontWeight(.semibold)
                Text("· Showing sample data, not your schedule")
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(-1)
            }
            .font(.footnote)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .background(Color.orange.ignoresSafeArea(edges: .top))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Mock Data Mode is on. Showing sample data, not your schedule.")
        .accessibilityHint("Opens Settings to turn it off")
    }
}

#Preview {
    MockDataModeBanner(onTap: {})
}
