import SwiftUI
import EverythingFightsKit

/// Makes the share image. Public stuff only: no account id, no location.
enum ShareCardRenderer {
    @MainActor
    static func render(card: PersonalCard, catalog: Catalog, photo: UIImage?, cardFrame: CardFrame = .classic) -> Image? {
        guard let type = catalog.type(card.typeID) else { return nil }
        let content = ShareCardContent(card: card, catalog: catalog, showCity: false)
        let view = ShareCardImage(content: content, card: card, type: type, photo: photo, catalog: catalog, cardFrame: cardFrame)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// The card on a glowing background, with a small footer.
struct ShareCardImage: View {
    let content: ShareCardContent
    let card: PersonalCard
    let type: FighterType
    let photo: UIImage?
    let catalog: Catalog
    let cardFrame: CardFrame

    var body: some View {
        let tint = Theme.tierColor(type.tier, catalog)
        VStack(spacing: 16) {
            FighterCardView(card: card, type: type, photo: photo, catalog: catalog, cardFrame: cardFrame, showClaim: false)
                .shadow(color: tint.opacity(0.6), radius: 30, y: 10)
            Text(content.footer.uppercased())
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .tracking(2.5)
                .foregroundStyle(.white.opacity(0.6))
        }
        .padding(28)
        .frame(width: 420)
        .background(
            ZStack {
                Theme.background
                RadialGradient(colors: [tint.opacity(0.45), .clear], center: .center, startRadius: 10, endRadius: 360)
                Grain().opacity(0.06)
            }
        )
        .environment(\.colorScheme, .dark)
    }
}
