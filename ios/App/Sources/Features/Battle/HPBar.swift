import SwiftUI
import EverythingFightsKit

/// HP bar with a white "ghost" that drains behind it, so you can see how big the hit was.
struct HPBar: View {
    let hp: Int
    let ghost: Int
    let maxHP: Int

    var body: some View {
        let share = Double(hp) / Double(max(maxHP, 1))
        let ghostShare = Double(max(ghost, hp)) / Double(max(maxHP, 1))
        let color: Color = share > 0.5 ? Theme.positive : (share > 0.25 ? Color(hex: "#FFD23F") : Theme.negative)
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.08))
                Capsule().fill(.white.opacity(0.55)).frame(width: g.size.width * ghostShare)
                Capsule()
                    .fill(LinearGradient(colors: [color, color.opacity(0.7)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: g.size.width * share)
                    .shadow(color: color.opacity(0.6), radius: 5)
            }
        }
        .frame(height: 10)
        .padding(.horizontal, 6)
    }
}
