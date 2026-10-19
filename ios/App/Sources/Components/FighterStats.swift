import SwiftUI
import EverythingFightsKit

struct StatBar: View {
    let label: String
    let value: Int
    let maxValue: Int
    var colors: [Color] = [Theme.accent, Theme.accentAlt]

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 32, alignment: .leading)
            GradientBar(value: Double(value) / Double(maxValue), colors: colors, height: 7)
            Text("\(value)")
                .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                .frame(width: 36, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value)")
    }
}

struct FighterStatsView: View {
    let template: FighterTemplate

    var body: some View {
        VStack(spacing: 8) {
            StatBar(label: "HP", value: template.stats.hp, maxValue: 450, colors: [Color(hex: "#3DDC84"), Color(hex: "#9BF2C0")])
            StatBar(label: "ATK", value: template.stats.attack, maxValue: 36, colors: [Color(hex: "#FF5A36"), Color(hex: "#FFB066")])
            StatBar(label: "DEF", value: template.stats.defense, maxValue: 30, colors: [Color(hex: "#2A78D6"), Color(hex: "#7CC8FF")])
            StatBar(label: "SPD", value: template.stats.speed, maxValue: 40, colors: [Color(hex: "#E8A400"), Color(hex: "#FFE27A")])
        }
    }
}

struct MovesView: View {
    let type: FighterType
    let names: [String]?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(type.abilities.enumerated()), id: \.offset) { i, id in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: moveSymbol(id))
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(Theme.elementGradient(type.element).opacity(0.3), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(Theme.elementColor(type.element))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(names?[safe: i] ?? id.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                            .font(.system(.subheadline, design: .rounded).weight(.bold))
                        Text(AbilitySpec.of(id).summary).font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
        }
    }
}

func moveSymbol(_ id: AbilityID) -> String {
    switch id {
    case .strike: return "hand.raised.fill"
    case .heavyHit: return "hammer.fill"
    case .doubleTap: return "bolt.horizontal.fill"
    case .shield: return "shield.fill"
    case .heal: return "cross.fill"
    case .stun: return "sparkles"
    case .burn: return "flame.fill"
    case .drain: return "drop.triangle.fill"
    case .focus: return "scope"
    case .weaken: return "arrow.down.circle.fill"
    }
}
