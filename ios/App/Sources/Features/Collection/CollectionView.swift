import SwiftUI
import EverythingFightsKit

struct CollectionView: View {
    @Environment(AppModel.self) private var model
    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 14)]
    @State private var path: [FighterType] = []
    @Namespace private var zoom

    var body: some View {
        NavigationStack(path: $path) {
            let book = model.book
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    summary(book)
                    ForEach(book.progress(), id: \.set.id) { p in
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(p.set.name).font(Theme.display(22))
                                if p.complete {
                                    Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.positive)
                                        .shadow(color: Theme.positive.opacity(0.7), radius: 6)
                                }
                                Spacer()
                                Text("\(p.owned)/\(p.total)")
                                    .font(.system(.subheadline, design: .rounded).weight(.bold).monospacedDigit())
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            GradientBar(value: Double(p.owned) / Double(max(p.total, 1)), height: 5)
                            LazyVGrid(columns: columns, spacing: 18) {
                                ForEach(model.catalog.types(in: p.set.id)) { type in
                                    NavigationLink(value: type) {
                                        SlotView(type: type, state: book.state(of: type),
                                                 photo: model.photos.load(book.cards(of: type.id).last?.photoFilename),
                                                 catalog: model.catalog)
                                            .overlay(alignment: .topTrailing) {
                                                if model.state.isNew(type.id) { NewTag().offset(x: 4, y: -6) }
                                            }
                                    }
                                    .buttonStyle(PressableStyle())
                                    .zoomSource(type.id, in: zoom)
                                }
                            }
                            if let bonus = model.setBonus(p.set.id) { SetBonusRow(bonus: bonus) }
                        }
                        .padding(16)
                        .glassCard(cornerRadius: 24)
                    }
                    legend
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground(intensity: 0.22))
            .navigationTitle("Collection")
            .navigationDestination(for: FighterType.self) { FighterDetailView(type: $0).zoomDestination($0.id, in: zoom) }
            .refreshable { await model.refreshSetBonuses() }
            .task { await model.refreshSetBonuses() }
        }
        .onAppear {
            if path.isEmpty, let t = (model.route.detail ?? model.route.inspect).flatMap({ model.catalog.type($0) }) { path = [t] }
        }
    }

    private func summary(_ book: CollectionBook) -> some View {
        let total = model.catalog.types.count
        let found = book.discoveredCount
        return HStack(spacing: 18) {
            ZStack {
                Circle().stroke(.white.opacity(0.08), lineWidth: 10)
                Circle()
                    .trim(from: 0, to: CGFloat(found) / CGFloat(max(total, 1)))
                    .stroke(Theme.accentGradient, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: Theme.accent.opacity(0.6), radius: 8)
                VStack(spacing: 0) {
                    RollingNumber(value: found, font: Theme.display(26))
                    Text("of \(total)").font(.caption2.weight(.bold)).foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 6) {
                Text("Discovered").font(Theme.display(22))
                Text(found == total ? "Every fighter found. Legendary." : "\(total - found) still hiding. The glowing slots are the rare ones.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 24)
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Rarity")
            HStack(spacing: 6) {
                ForEach(Tier.allCases, id: \.self) { t in
                    TierBadge(tier: t, catalog: model.catalog, compact: false)
                }
            }
            .minimumScaleFactor(0.7)
            Text("Rarity is for collecting. Every fighter of a type fights the same.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
    }
}
