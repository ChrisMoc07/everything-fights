import Charts
import SwiftUI
import EverythingFightsKit

struct MarketRow: View {
    @Environment(AppModel.self) private var model
    let type: FighterType

    var body: some View {
        let s = model.summary(for: type)
        let owned = model.state.ownedUnits[type.id] ?? 0
        HStack(spacing: 12) {
            FighterToken(type: type, catalog: model.catalog, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(type.name).font(.system(.subheadline, design: .rounded).weight(.bold))
                Text(owned > 0 ? "You own \(owned)" : type.tier.displayName)
                    .font(.caption)
                    .foregroundStyle(owned > 0 ? Theme.positive : Theme.textSecondary)
            }
            Spacer(minLength: 8)
            Sparkline(values: s?.spark ?? [], color: changeColor(s?.change24h))
                .frame(width: 64, height: 26)
            VStack(alignment: .trailing, spacing: 2) {
                Text(s?.last.map { "\($0)" } ?? "—")
                    .font(.system(.subheadline, design: .rounded).weight(.heavy).monospacedDigit())
                ChangeLabel(change: s?.change24h)
            }
            .frame(width: 62, alignment: .trailing)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .foregroundStyle(Theme.text)
    }
}

func changeColor(_ change: Double?) -> Color {
    guard let c = change else { return Theme.textSecondary }
    return c > 0 ? Theme.positive : (c < 0 ? Theme.negative : Theme.textSecondary)
}

struct ChangeLabel: View {
    let change: Double?

    var body: some View {
        if let c = change {
            Text("\(c > 0 ? "+" : "")\(c, specifier: "%.1f")%")
                .font(.system(size: 11, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(changeColor(c))
        } else {
            Text("new").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(Theme.textSecondary)
        }
    }
}

struct MoverTile: View {
    @Environment(AppModel.self) private var model
    let type: FighterType
    let summary: MarketSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                FighterToken(type: type, catalog: model.catalog, size: 30)
                Spacer()
                ChangeLabel(change: summary.change24h)
            }
            Text(type.name).font(.system(.subheadline, design: .rounded).weight(.bold)).lineLimit(1)
            Sparkline(values: summary.spark, color: changeColor(summary.change24h)).frame(height: 30)
            Text(summary.last.map { "\($0) coins" } ?? "—").font(.caption.monospacedDigit()).foregroundStyle(Theme.textSecondary)
        }
        .padding(12)
        .frame(width: 150)
        .glassCard(cornerRadius: 20, tint: changeColor(summary.change24h))
        .foregroundStyle(Theme.text)
    }
}

struct DraftRow: View {
    @Environment(AppModel.self) private var model
    let action: PendingAction

    var body: some View {
        if case let .placeOrder(market, side, price, quantity) = action.kind {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(side.rawValue.capitalized) \(quantity) \(market)").font(.system(.subheadline, design: .rounded).weight(.bold))
                    Text("at \(price) coins. Prices may have moved since.").font(.caption).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button("Send") { Task { await model.confirmDraft(action.id) } }
                    .buttonStyle(GlowButtonStyle())
                    .frame(width: 90)
                Button(role: .destructive) { model.discardDraft(action.id) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
            }
            .padding(12)
            .glassCard(cornerRadius: 18)
        }
    }
}
