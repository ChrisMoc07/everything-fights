import SwiftUI
import EverythingFightsKit

/// The front of a card. The only thing it reads from the environment is the tilt (zero for
/// the share image), so the share image looks exactly like the screen.
struct FighterCardView: View {
    @Environment(\.cardTilt) private var tilt
    let card: PersonalCard
    let type: FighterType
    let photo: UIImage?
    let catalog: Catalog
    var cardFrame: CardFrame = .classic
    var showClaim = true

    var body: some View {
        let template = FighterTemplate(type: type, catalog: catalog)
        VStack(alignment: .leading, spacing: 14) {
            header
            HStack(spacing: 8) {
                ElementBadge(element: type.element)
                Label(type.archetype.rawValue.capitalized, systemImage: Theme.archetypeSymbol(type.archetype))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(type.name.uppercased())
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(Theme.textSecondary)
            }
            Text("“\(card.personality)”")
                .font(.system(.footnote, design: .serif))
                .italic()
                .foregroundStyle(Theme.text.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            FighterStatsView(template: template)
            MovesView(type: type, names: card.abilityNames)
            if showClaim { claimLine }
        }
        .padding(14)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.card)
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(LinearGradient(colors: [Theme.elementColor(type.element).opacity(0.12), .clear], startPoint: .top, endPoint: .center))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(Theme.frameGradient(cardFrame), lineWidth: cardFrame == .classic ? 1.5 : 3)
        )
        .overlay(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(.white.opacity(0.08), lineWidth: 1)
                .padding(3)
        }
        .foregroundStyle(Theme.text)
    }

    private var header: some View {
        ZStack(alignment: .bottomLeading) {
            ZStack {
                Theme.elementGradient(type.element)
                if let photo {
                    // the photo sits deeper than the frame: it slides the other way as the card tilts
                    Image(uiImage: photo).resizable().scaledToFill()
                        .scaleEffect(1.08)
                        .offset(x: -tilt.x * Style.parallaxDepth, y: -tilt.y * Style.parallaxDepth)
                } else {
                    Image(systemName: Theme.elementSymbol(type.element))
                        .font(.system(size: 76, weight: .bold))
                        .foregroundStyle(.white.opacity(0.9))
                        .shadow(color: .black.opacity(0.3), radius: 8 + 6 * abs(tilt.x), x: -tilt.x * 8, y: 4 - tilt.y * 8)
                        // the emblem floats above the art: it moves with the tilt
                        .offset(x: tilt.x * Style.parallaxDepth * 0.6, y: tilt.y * Style.parallaxDepth * 0.6)
                }
            }
            .frame(height: 220)
            .frame(maxWidth: .infinity)
            .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.nickname)
                    .font(Theme.display(28))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
            }
            .padding(14)
        }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .topTrailing) {
            TierBadge(tier: type.tier, catalog: catalog).padding(10)
        }
    }

    @ViewBuilder private var claimLine: some View {
        switch card.claim {
        case .claimed:
            Label("Tradable unit claimed", systemImage: "checkmark.seal.fill").font(.caption.weight(.semibold)).foregroundStyle(Theme.positive)
        case .pending:
            Label("Will be claimed when online", systemImage: "clock").font(.caption).foregroundStyle(Theme.textSecondary)
        case .local:
            Label("Saved on this phone", systemImage: "iphone").font(.caption).foregroundStyle(Theme.textSecondary)
        case let .rejected(reason):
            Label("Not tradable: \(reason.replacingOccurrences(of: "_", with: " ").lowercased())", systemImage: "xmark.seal")
                .font(.caption).foregroundStyle(.orange)
        }
    }
}
