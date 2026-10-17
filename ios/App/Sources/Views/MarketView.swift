import SwiftUI
import EverythingFightsKit

struct MarketView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List {
                if !model.isSignedIn {
                    Section {
                        Label("Sign in on the Profile tab to trade.", systemImage: "person.crop.circle.badge.exclamationmark")
                    }
                } else if let coins = model.me?.coins {
                    Section {
                        LabeledContent("Coins available", value: "\(coins.available)")
                        if coins.reserved > 0 { LabeledContent("Held by open bids", value: "\(coins.reserved)") }
                    }
                }
                if !model.state.drafts.isEmpty {
                    Section("Drafts made offline") {
                        ForEach(model.state.drafts) { DraftRow(action: $0) }
                    }
                }
                ForEach(model.catalog.sets) { set in
                    Section(set.name) {
                        ForEach(model.catalog.types(in: set.id)) { type in
                            NavigationLink(value: type) {
                                HStack {
                                    Image(systemName: model.catalog.info(type.tier).symbol)
                                        .foregroundStyle(Theme.tierColor(type.tier, model.catalog))
                                        .frame(width: 22)
                                    Text(type.name)
                                    Spacer()
                                    let owned = model.state.ownedUnits[type.id] ?? 0
                                    if owned > 0 { Text("own \(owned)").font(.caption).foregroundStyle(.secondary) }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Market")
            .navigationDestination(for: FighterType.self) { MarketDetailView(type: $0) }
            .refreshable { await model.sync() }
        }
    }
}

struct DraftRow: View {
    @Environment(AppModel.self) private var model
    let action: PendingAction

    var body: some View {
        if case let .placeOrder(market, side, price, quantity) = action.kind {
            HStack {
                VStack(alignment: .leading) {
                    Text("\(side.rawValue.capitalized) \(quantity) \(market)").font(.subheadline.weight(.semibold))
                    Text("at \(price) coins. Prices may have moved since.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Send") { Task { await model.confirmDraft(action.id) } }.buttonStyle(.borderedProminent)
                Button(role: .destructive) { model.discardDraft(action.id) } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
            }
        }
    }
}

struct MarketDetailView: View {
    @Environment(AppModel.self) private var model
    let type: FighterType
    @State private var snapshot: MarketSnapshot?
    @State private var side: Side = .buy
    @State private var price = 10
    @State private var quantity = 1
    @State private var loading = false

    private var market: String { model.catalog.market(for: type) }

    var body: some View {
        List {
            Section {
                HStack {
                    TierBadge(tier: type.tier, catalog: model.catalog)
                    Spacer()
                    Text("Catalog value \(type.catalogValue)").font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("You own", value: "\(model.state.ownedUnits[type.id] ?? 0)")
            }
            Section("Order book") {
                if let s = snapshot {
                    if s.bids.isEmpty && s.asks.isEmpty {
                        Text("No offers yet. Yours could be the first.").foregroundStyle(.secondary)
                    }
                    ForEach(Array(s.asks.reversed().enumerated()), id: \.offset) { _, l in
                        LevelRow(label: "Sell", level: l, color: .red)
                    }
                    ForEach(Array(s.bids.enumerated()), id: \.offset) { _, l in
                        LevelRow(label: "Buy", level: l, color: .green)
                    }
                } else if loading {
                    ProgressView()
                } else {
                    Text(model.isSignedIn ? "Couldn't load the market." : "Sign in to see live prices.").foregroundStyle(.secondary)
                }
            }
            if let trades = snapshot?.recentTrades, !trades.isEmpty {
                Section("Recent trades") {
                    ForEach(trades.prefix(8), id: \.id) { t in
                        LabeledContent("\(t.quantity) × \(type.name)", value: "\(t.price)")
                    }
                }
            }
            Section("Place an order") {
                Picker("Side", selection: $side) {
                    Text("Buy").tag(Side.buy)
                    Text("Sell").tag(Side.sell)
                }
                .pickerStyle(.segmented)
                Stepper("Price: \(price) coins", value: $price, in: 1...100_000)
                Stepper("Quantity: \(quantity)", value: $quantity, in: 1...20)
                Button {
                    Task {
                        await model.placeOrder(market: market, side: side, price: price, quantity: quantity)
                        await load()
                    }
                } label: {
                    Text(model.isSignedIn ? "\(side == .buy ? "Buy" : "Sell") \(quantity) for up to \(price * quantity)" : "Save as draft")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Text(side == .buy
                     ? "You pay the seller's price if it's lower than yours. Coins are held until the order fills or you cancel."
                     : "You get the buyer's price if it's higher than yours. Units are held until the order fills or you cancel.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            let mine = (model.me?.openOrders ?? []).filter { $0.market == market }
            if !mine.isEmpty {
                Section("Your open orders") {
                    ForEach(mine) { o in
                        HStack {
                            Text("\(o.side.capitalized) \(o.remaining)/\(o.quantity) at \(o.price)")
                            Spacer()
                            Button("Cancel", role: .destructive) { Task { await model.cancelOrder(o.id); await load() } }
                                .buttonStyle(.borderless)
                        }
                    }
                }
            }
            if let msg = model.lastSyncMessage {
                Section { Text(msg).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle(type.name)
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        loading = true
        snapshot = await model.market(market)
        loading = false
        if let s = snapshot {
            price = side == .buy ? (s.bestAsk ?? s.bestBid ?? type.catalogValue) : (s.bestBid ?? s.bestAsk ?? type.catalogValue)
        } else {
            price = type.catalogValue
        }
    }
}

struct LevelRow: View {
    let label: String
    let level: PriceLevel
    let color: Color

    var body: some View {
        HStack {
            Text(label).font(.caption.weight(.bold)).foregroundStyle(color).frame(width: 36, alignment: .leading)
            Text("\(level.price)").font(.body.monospacedDigit())
            Spacer()
            Text("\(level.quantity) units · \(level.orders) order\(level.orders == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
        }
    }
}
