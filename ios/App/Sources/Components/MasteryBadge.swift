import SwiftUI
import EverythingFightsKit

/// Stars for how much you've fought with a type. Looks only, never power.
struct MasteryBadge: View {
    let xp: Int
    var color: Color = Color(hex: "#FFD23F")
    var showsBar = true

    var body: some View {
        let level = Mastery.level(forXP: xp)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(1...Mastery.maxLevel, id: \.self) { i in
                        Image(systemName: i <= level ? "star.fill" : "star")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(i <= level ? color : Theme.textSecondary.opacity(0.4))
                    }
                }
                .shadow(color: color.opacity(level > 0 ? 0.6 : 0), radius: 4)
                Text(Mastery.title(level).uppercased())
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(level > 0 ? color : Theme.textSecondary)
            }
            if showsBar && level < Mastery.maxLevel {
                GradientBar(value: Mastery.progress(forXP: xp), colors: [color.opacity(0.6), color], height: 4)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mastery: \(Mastery.title(level)), \(level) of \(Mastery.maxLevel) stars")
    }
}
