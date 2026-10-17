import SwiftUI
import EverythingFightsKit

/// The reveal: the card flips in, glowing in its rarity color.
struct RevealView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let card: PersonalCard
    let isNewType: Bool
    @State private var flipped = false
    @State private var glow = false
    @State private var shareImage: Image?

    var body: some View {
        let type = model.catalog.type(card.typeID)!
        let tint = Theme.tierColor(type.tier, model.catalog)
        ZStack {
            Theme.background.ignoresSafeArea()
            RadialGradient(colors: [tint.opacity(glow ? 0.45 : 0.15), .clear], center: .center, startRadius: 10, endRadius: 420)
                .ignoresSafeArea()
            VStack(spacing: 20) {
                Text(isNewType ? "NEW DISCOVERY" : "ANOTHER \(type.name.uppercased())")
                    .font(.caption.weight(.heavy))
                    .tracking(3)
                    .foregroundStyle(tint)
                    .opacity(flipped ? 1 : 0)

                FighterCardView(card: card, type: type, photo: model.photos.load(card.photoFilename))
                    .rotation3DEffect(.degrees(flipped ? 0 : 90), axis: (x: 0, y: 1, z: 0))
                    .scaleEffect(flipped ? 1 : 0.7)
                    .shadow(color: tint.opacity(glow ? 0.8 : 0.3), radius: glow ? 30 : 12)

                HStack(spacing: 12) {
                    if let shareImage {
                        ShareLink(item: shareImage, preview: SharePreview(card.nickname, image: shareImage)) {
                            Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                    Button {
                        dismiss()
                    } label: {
                        Text("Keep").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .opacity(flipped ? 1 : 0)
            }
            .padding()
        }
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.7).delay(0.15)) { flipped = true }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true).delay(0.5)) { glow = true }
            shareImage = ShareCardRenderer.render(card: card, catalog: model.catalog, photo: model.photos.load(card.photoFilename))
        }
    }
}

/// The card face used on the reveal screen, the detail screen and shared images.
struct FighterCardView: View {
    @Environment(AppModel.self) private var model
    let card: PersonalCard
    let type: FighterType
    let photo: UIImage?

    var body: some View {
        let template = FighterTemplate(type: type, catalog: model.catalog)
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                Rectangle().fill(Theme.cardRaised)
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill()
                } else {
                    Image(systemName: Theme.elementSymbol(type.element)).font(.system(size: 64)).foregroundStyle(Theme.elementColor(type.element))
                }
            }
            .frame(height: 200)
            .clipShape(RoundedRectangle(cornerRadius: 16))

            HStack(alignment: .firstTextBaseline) {
                Text(card.nickname).font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Spacer()
                TierBadge(tier: type.tier, catalog: model.catalog)
            }
            HStack(spacing: 12) {
                Text(type.name).foregroundStyle(.secondary)
                ElementBadge(element: type.element)
                Label(type.archetype.rawValue.capitalized, systemImage: Theme.archetypeSymbol(type.archetype))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .font(.subheadline)
            Text(card.personality).font(.callout).italic().foregroundStyle(.secondary)
            FighterStatsView(template: template)
            MovesView(type: type, names: card.abilityNames)
            claimLine
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24))
    }

    @ViewBuilder private var claimLine: some View {
        switch card.claim {
        case .claimed: Label("Tradable unit claimed", systemImage: "checkmark.seal.fill").font(.caption).foregroundStyle(.green)
        case .pending: Label("Will be claimed when online", systemImage: "clock").font(.caption).foregroundStyle(.secondary)
        case .local: Label("Saved on this phone", systemImage: "iphone").font(.caption).foregroundStyle(.secondary)
        case let .rejected(reason):
            Label("Not tradable: \(reason.replacingOccurrences(of: "_", with: " ").lowercased())", systemImage: "xmark.seal")
                .font(.caption).foregroundStyle(.orange)
        }
    }
}

/// Renders a share image. Only the card's public details: no account id, no exact location.
enum ShareCardRenderer {
    @MainActor
    static func render(card: PersonalCard, catalog: Catalog, photo: UIImage?) -> Image? {
        let content = ShareCardContent(card: card, catalog: catalog, showCity: false)
        let view = ShareCardImage(content: content, photo: photo)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

struct ShareCardImage: View {
    let content: ShareCardContent
    let photo: UIImage?

    var body: some View {
        let tint = Color(hex: content.tierGlow)
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                Rectangle().fill(Color(white: 0.2))
                if let photo { Image(uiImage: photo).resizable().scaledToFill() }
            }
            .frame(width: 328, height: 240)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            HStack {
                Text(content.title).font(.system(size: 26, weight: .bold))
                Spacer()
                Text(content.tierLabel.uppercased()).font(.system(size: 13, weight: .heavy)).foregroundStyle(tint)
            }
            Text(content.subtitle).font(.system(size: 14)).foregroundStyle(.white.opacity(0.7))
            HStack(spacing: 14) {
                ForEach(Array(content.stats.enumerated()), id: \.offset) { _, s in
                    VStack {
                        Text("\(s.value)").font(.system(size: 18, weight: .bold, design: .rounded))
                        Text(s.label).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            Text(content.moves.joined(separator: "  ·  ")).font(.system(size: 14, weight: .semibold))
            Text(content.personality).font(.system(size: 13)).italic().foregroundStyle(.white.opacity(0.75))
            Spacer(minLength: 0)
            Text(content.footer.uppercased()).font(.system(size: 11, weight: .heavy)).tracking(2).foregroundStyle(.white.opacity(0.5))
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(width: 360, height: 560)
        .background(
            LinearGradient(colors: [Color(white: 0.12), Color(white: 0.06)], startPoint: .top, endPoint: .bottom)
        )
        .overlay(RoundedRectangle(cornerRadius: 0).stroke(tint, lineWidth: 6))
    }
}
