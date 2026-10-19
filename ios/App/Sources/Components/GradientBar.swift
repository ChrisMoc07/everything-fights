import SwiftUI
import EverythingFightsKit

/// A thin capsule progress bar with a gradient fill.
struct GradientBar: View {
    let value: Double // 0...1
    var colors: [Color] = [Theme.accent, Theme.accentAlt]
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.08))
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(height, g.size.width * min(1, max(0, value))))
                    .shadow(color: (colors.last ?? .white).opacity(0.5), radius: 6)
            }
        }
        .frame(height: height)
        .animation(.spring(response: 0.6, dampingFraction: 0.8), value: value)
    }
}
