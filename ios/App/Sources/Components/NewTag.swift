import SwiftUI
import EverythingFightsKit

/// "NEW" on something you've found but not opened yet. Goes away once you look.
struct NewTag: View {
    var body: some View {
        Text("NEW")
            .font(.system(size: 9, weight: .black, design: .rounded))
            .tracking(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Theme.accentGradient, in: Capsule())
            .foregroundStyle(.white)
            .shadow(color: Theme.accent.opacity(0.7), radius: 6)
            .accessibilityLabel("New")
    }
}
