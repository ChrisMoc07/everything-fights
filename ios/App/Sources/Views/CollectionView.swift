import SwiftUI
import EverythingFightsKit

struct CollectionView: View {
    @Environment(AppModel.self) private var model
    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 12)]

    var body: some View {
        NavigationStack {
            let book = model.book
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    summary(book)
                    ForEach(book.progress(), id: \.set.id) { p in
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(p.set.name).font(.title3.weight(.bold))
                                if p.complete { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green) }
                                Spacer()
                                Text("\(p.owned)/\(p.total) owned").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(model.catalog.types(in: p.set.id)) { type in
                                    NavigationLink(value: type) {
                                        SlotView(type: type, state: book.state(of: type),
                                                 photo: model.photos.load(book.cards(of: type.id).last?.photoFilename),
                                                 catalog: model.catalog)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    legend
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Collection")
            .navigationDestination(for: FighterType.self) { FighterDetailView(type: $0) }
        }
    }

    private func summary(_ book: CollectionBook) -> some View {
        let total = model.catalog.types.count
        let found = book.discoveredCount
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(found) of \(total) discovered").font(.headline)
            ProgressView(value: Double(found), total: Double(total)).tint(Theme.accent)
        }
        .padding()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Glowing slots are rarer fighters you haven't found yet.").font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                ForEach(Tier.allCases, id: \.self) { t in
                    Label(t.displayName, systemImage: model.catalog.info(t).symbol)
                        .font(.caption2)
                        .foregroundStyle(Theme.tierColor(t, model.catalog))
                }
            }
        }
    }
}

struct FighterDetailView: View {
    @Environment(AppModel.self) private var model
    let type: FighterType

    var body: some View {
        let template = FighterTemplate(type: type, catalog: model.catalog)
        let cards = model.book.cards(of: type.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 10) {
                    TierBadge(tier: type.tier, catalog: model.catalog)
                    ElementBadge(element: type.element)
                    Label(type.archetype.rawValue.capitalized, systemImage: Theme.archetypeSymbol(type.archetype))
                        .font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Every \(type.name) fights the same").font(.headline)
                    FighterStatsView(template: template)
                    MovesView(type: type, names: cards.last?.abilityNames)
                }
                .padding()
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))

                if cards.isEmpty {
                    Text("You haven't found a \(type.name) yet. You can still buy one on the market.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Your \(type.name) cards").font(.headline)
                    ForEach(cards.reversed()) { card in
                        FighterCardView(card: card, type: type, photo: model.photos.load(card.photoFilename))
                    }
                }
                NavigationLink {
                    MarketDetailView(type: type)
                } label: {
                    Label("Trade \(type.name)", systemImage: "chart.line.uptrend.xyaxis").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle(type.name)
    }
}
