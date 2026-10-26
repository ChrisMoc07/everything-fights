import SwiftUI
import EverythingFightsKit

struct FighterDetailView: View {
    @Environment(AppModel.self) private var model
    let type: FighterType
    @State private var inspecting: PersonalCard?

    var body: some View {
        let template = FighterTemplate(type: type, catalog: model.catalog)
        let cards = model.book.cards(of: type.id)
        let style = Style.tier(type.tier, catalog: model.catalog)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let latest = cards.last {
                    let look = model.look(for: type)
                    TiltCard(foil: min(1, style.foil + look.finish.foilBoost)) {
                        FighterCardView(card: latest, type: type, photo: model.photos.load(latest.photoFilename),
                                        catalog: model.catalog, cardFrame: model.progress.frame)
                            .cardLook(look, color: Theme.elementColor(type.element))
                    }
                    .underglow(tier: type.tier, catalog: model.catalog)
                    .padding(.top, 8)
                    Button {
                        Haptics.shared.tap(0.4)
                        SoundPlayer.shared.play(.tap)
                        inspecting = latest
                    } label: {
                        Label("Hold this card", systemImage: "rotate.3d")
                    }
                    .buttonStyle(GlassCapsuleStyle())
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            FighterToken(type: type, catalog: model.catalog, size: 56)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(type.name).font(Theme.display(26))
                                HStack(spacing: 6) {
                                    TierBadge(tier: type.tier, catalog: model.catalog)
                                    ElementBadge(element: type.element)
                                }
                            }
                        }
                        Text("Every \(type.name) fights the same").font(.system(.headline, design: .rounded))
                        FighterStatsView(template: template)
                        MovesView(type: type, names: nil)
                        Text("You haven't found one yet. You can still buy one on the market.")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(16)
                    .glassCard(cornerRadius: 24)
                }

                matchups

                VStack(alignment: .leading, spacing: 8) {
                    SectionTitle(text: "Mastery", trailing: "\(model.progress.masteryXP(type.id)) XP")
                    MasteryBadge(xp: model.progress.masteryXP(type.id), color: Theme.elementColor(type.element))
                    Text("Fight with \(type.name) to earn stars. Wins count \(Mastery.winXP)×. Stars are for show, never stats.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .padding(16)
                .glassCard(cornerRadius: 22, tint: Theme.elementColor(type.element))

                if !cards.isEmpty { CardLookPicker(type: type) }

                if cards.count > 1 {
                    SectionTitle(text: "Your \(type.name) cards", trailing: "\(cards.count)")
                    ScrollView(.horizontal) {
                        HStack(spacing: 12) {
                            ForEach(cards.reversed()) { c in
                                VStack(alignment: .leading, spacing: 4) {
                                    ZStack {
                                        Theme.elementGradient(type.element)
                                        if let p = model.photos.load(c.photoFilename) { Image(uiImage: p).resizable().scaledToFill() }
                                    }
                                    .frame(width: 120, height: 120)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    Text(c.nickname).font(.system(.caption, design: .rounded).weight(.bold)).lineLimit(1)
                                    Text(c.discoveredAt, style: .date).font(.caption2).foregroundStyle(Theme.textSecondary)
                                }
                                .frame(width: 120)
                                .onTapGesture { inspecting = c }
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }

                NavigationLink {
                    MarketDetailView(type: type)
                } label: {
                    Label("Trade \(type.name)", systemImage: "chart.line.uptrend.xyaxis")
                }
                .buttonStyle(GlowButtonStyle())
            }
            .padding(16)
        }
        .scrollIndicators(.hidden)
        .background(AuroraBackground(colors: [Theme.tierColor(type.tier, model.catalog), Theme.elementColor(type.element)], intensity: 0.25))
        .navigationTitle(type.name)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $inspecting) { CardInspectView(card: $0) }
        .onAppear {
            model.markSeen(type)
            if model.route.inspect == type.id, inspecting == nil { inspecting = cards.last }
        }
    }

    /// Who this fighter is strong and weak against.
    private var matchups: some View {
        let rules = model.catalog.elements
        let beats = Element.allCases.first { rules.multiplier(attacker: type.element, defender: $0) > 1 }
        let weakTo = Element.allCases.first { rules.multiplier(attacker: $0, defender: type.element) > 1 }
        return HStack(spacing: 12) {
            if let beats {
                matchup(title: "Strong vs", element: beats, color: Theme.positive)
            }
            if let weakTo {
                matchup(title: "Weak to", element: weakTo, color: Theme.negative)
            }
        }
    }

    private func matchup(title: String, element: Element, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: Theme.elementSymbol(element))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Theme.elementGradient(element), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title.uppercased()).font(.system(size: 10, weight: .heavy, design: .rounded)).tracking(1).foregroundStyle(color)
                Text(element.rawValue.capitalized).font(.system(.subheadline, design: .rounded).weight(.bold))
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .glassCard(cornerRadius: 18, tint: color)
    }
}
