import SwiftUI
import EverythingFightsKit

/// Small rarity tag. Kept small so the photo and stats get the room.
struct TierBadge: View {
    let tier: Tier
    let catalog: Catalog
    var compact = false

    var body: some View {
        let c = Theme.tierColor(tier, catalog)
        HStack(spacing: 4) {
            Image(systemName: catalog.info(tier).symbol).font(.system(size: compact ? 9 : 10, weight: .black))
            if !compact { Text(tier.displayName.uppercased()).font(.system(size: 10, weight: .heavy, design: .rounded)).tracking(1) }
        }
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, 4)
        .background(c.opacity(0.18), in: Capsule())
        .overlay(Capsule().strokeBorder(c.opacity(0.55), lineWidth: 1))
        .foregroundStyle(c)
        .shadow(color: c.opacity(tier >= .rare ? 0.6 : 0), radius: 6)
        .accessibilityLabel("\(tier.displayName) rarity")
    }
}

struct ElementBadge: View {
    let element: Element

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: Theme.elementSymbol(element)).font(.system(size: 10, weight: .bold))
            Text(element.rawValue.capitalized).font(.system(size: 11, weight: .bold, design: .rounded))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Theme.elementGradient(element).opacity(0.25), in: Capsule())
        .foregroundStyle(Theme.elementColor(element))
    }
}

/// Little rounded label for rewards and status.
struct Pill: View {
    let text: String
    var symbol: String?
    var color: Color = Theme.accent

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .bold)) }
            Text(text).font(.system(size: 13, weight: .heavy, design: .rounded))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(color.opacity(0.18), in: Capsule())
        .overlay(Capsule().strokeBorder(color.opacity(0.5), lineWidth: 1))
        .foregroundStyle(color)
    }
}
