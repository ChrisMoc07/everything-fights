import SwiftUI
import EverythingFightsKit

/// One slot in the collection book. Missing rare ones glow in their rarity color.
struct SlotView: View {
    let type: FighterType
    let state: SlotState
    let photo: UIImage?
    let catalog: Catalog

    var body: some View {
        let tint = Theme.tierColor(type.tier, catalog)
        let style = Style.tier(type.tier, catalog: catalog)
        VStack(spacing: 7) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.cardRaised)
                switch state {
                case .owned, .discoveredNotOwned:
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    } else {
                        Theme.elementGradient(type.element).opacity(0.55)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        Image(systemName: Theme.elementSymbol(type.element)).font(.title).foregroundStyle(.white)
                    }
                case let .missing(_, symbol):
                    RadialGradient(colors: [tint.opacity(0.22), .clear], center: .center, startRadius: 2, endRadius: 60)
                    Image(systemName: symbol)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(tint.opacity(type.tier == .common ? 0.4 : 0.9))
                        .symbolEffect(.pulse, isActive: type.tier >= .epic)
                }
                if case .discoveredNotOwned = state {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.black.opacity(0.6))
                    Text("SOLD").font(.system(size: 11, weight: .black, design: .rounded)).tracking(2).foregroundStyle(.white.opacity(0.85))
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(borderColor(tint), lineWidth: isMissing && type.tier != .common ? 1.5 : 1)
            )
            .underglow(tint, radius: isMissing ? style.glowRadius * 0.7 : 0, opacity: style.glowOpacity, period: style.breathPeriod)
            Text(isMissing ? "???" : type.name)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .lineLimit(1)
                .foregroundStyle(isMissing ? Theme.textSecondary : Theme.text)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isMissing ? "Undiscovered \(type.tier.displayName) fighter" : "\(type.name), \(type.tier.displayName)")
    }

    private func borderColor(_ tint: Color) -> Color {
        if isMissing { return type.tier == .common ? .white.opacity(0.08) : tint.opacity(0.8) }
        return Theme.elementColor(type.element).opacity(0.5)
    }

    private var isMissing: Bool {
        if case .missing = state { return true }
        return false
    }
}
