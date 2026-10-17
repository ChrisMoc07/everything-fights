import SwiftUI
import EverythingFightsKit

struct TierBadge: View {
    let tier: Tier
    let catalog: Catalog

    var body: some View {
        Label(tier.displayName, systemImage: catalog.info(tier).symbol)
            .font(.caption.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.tierColor(tier, catalog).opacity(0.22), in: Capsule())
            .foregroundStyle(Theme.tierColor(tier, catalog))
            .accessibilityLabel("\(tier.displayName) rarity")
    }
}

struct ElementBadge: View {
    let element: Element

    var body: some View {
        Label(element.rawValue.capitalized, systemImage: Theme.elementSymbol(element))
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.elementColor(element))
    }
}

struct StatBar: View {
    let label: String
    let value: Int
    let maxValue: Int
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.caption.monospaced()).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(tint).frame(width: g.size.width * min(1, CGFloat(value) / CGFloat(maxValue)))
                }
            }
            .frame(height: 6)
            Text("\(value)").font(.caption.monospacedDigit()).frame(width: 34, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) \(value)")
    }
}

struct FighterStatsView: View {
    let template: FighterTemplate

    var body: some View {
        VStack(spacing: 6) {
            StatBar(label: "HP", value: template.stats.hp, maxValue: 450, tint: .green)
            StatBar(label: "ATK", value: template.stats.attack, maxValue: 36, tint: .red)
            StatBar(label: "DEF", value: template.stats.defense, maxValue: 30, tint: .blue)
            StatBar(label: "SPD", value: template.stats.speed, maxValue: 40, tint: .yellow)
        }
    }
}

struct MovesView: View {
    let type: FighterType
    let names: [String]?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(type.abilities.enumerated()), id: \.offset) { i, id in
                VStack(alignment: .leading, spacing: 2) {
                    Text(names?[safe: i] ?? id.rawValue.replacingOccurrences(of: "_", with: " ").capitalized)
                        .font(.subheadline.weight(.semibold))
                    Text(AbilitySpec.of(id).summary).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// A slot in the collection book. Missing slots glow in their rarity color; legendary ones pulse.
struct SlotView: View {
    let type: FighterType
    let state: SlotState
    let photo: UIImage?
    let catalog: Catalog
    @State private var pulse = false

    var body: some View {
        let tint = Theme.tierColor(type.tier, catalog)
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Theme.card)
                switch state {
                case .owned, .discoveredNotOwned:
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        Image(systemName: Theme.elementSymbol(type.element)).font(.title).foregroundStyle(Theme.elementColor(type.element))
                    }
                case let .missing(_, symbol):
                    Image(systemName: symbol).font(.title2).foregroundStyle(tint.opacity(0.75))
                }
                if case .discoveredNotOwned = state {
                    RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.55))
                    Text("SOLD").font(.caption2.weight(.heavy)).foregroundStyle(.white.opacity(0.85))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .saturation(isMissing ? 0 : 1)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(glowColor ?? .clear, lineWidth: 2))
            .shadow(color: (glowColor ?? .clear).opacity(pulse ? 0.9 : 0.45), radius: pulse ? 12 : 6)
            .onAppear {
                if type.tier == .legendary, isMissing {
                    withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { pulse = true }
                }
            }
            Text(isMissing ? "???" : type.name)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(isMissing ? .secondary : .primary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isMissing ? "Undiscovered \(type.tier.displayName) fighter" : "\(type.name), \(type.tier.displayName)")
    }

    private var isMissing: Bool {
        if case .missing = state { return true }
        return false
    }

    private var glowColor: Color? {
        guard isMissing, catalog.info(type.tier).glow != nil else { return nil }
        return Theme.tierColor(type.tier, catalog)
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
