import Charts
import SwiftUI
import EverythingFightsKit

struct MarketDetailView: View {
    @Environment(AppModel.self) private var model
    let type: FighterType
    @State private var snapshot: MarketSnapshot?
    @State private var history: PriceHistory?
    @State private var range = 3600
    @State private var side: Side = .buy
    @State private var price = 10
    @State private var quantity = 1
    @State private var loading = false
    @State private var selected: Candle?
    @State private var alertsOpen = false

    private var market: String { model.catalog.market(for: type) }

    struct ChartRange {
        let label: String
        let bucket: Int
    }

    private let ranges = [ChartRange(label: "4H", bucket: 300), ChartRange(label: "12H", bucket: 900), ChartRange(label: "2D", bucket: 3600),
                          ChartRange(label: "8D", bucket: 14400), ChartRange(label: "30D", bucket: 86400)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                chartCard
                bookCard
                orderCard
                myOrders
                if let msg = model.lastSyncMessage {
                    Text(msg).font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(16)
        }
        .scrollIndicators(.hidden)
        .background(AuroraBackground(colors: [Theme.elementColor(type.element), Theme.tierColor(type.tier, model.catalog)], intensity: 0.2))
        .navigationTitle(type.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { alertsOpen = true } label: {
                    Image(systemName: model.state.watchlist.alerts(for: type.id).contains { !$0.fired } ? "bell.badge.fill" : "bell")
                }
                .accessibilityLabel("Price alerts")
                Button { model.toggleWatch(type) } label: {
                    Image(systemName: model.isWatched(type) ? "star.fill" : "star")
                        .foregroundStyle(model.isWatched(type) ? Color(hex: "#FFD23F") : Theme.text)
                        .symbolEffect(.bounce, value: model.isWatched(type))
                }
                .accessibilityLabel(model.isWatched(type) ? "Stop watching" : "Watch")
            }
        }
        .sheet(isPresented: $alertsOpen) {
            PriceAlertSheet(type: type, lastPrice: lastPrice ?? type.catalogValue)
                .presentationDetents([.medium, .large])
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private var lastPrice: Int? { selected?.close ?? history?.candles.last?.close ?? snapshot?.recentTrades.first?.price }

    private var header: some View {
        HStack(spacing: 14) {
            FighterToken(type: type, catalog: model.catalog, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let p = lastPrice {
                        RollingNumber(value: p, font: Theme.display(32))
                        Text("coins").font(.caption.weight(.bold)).foregroundStyle(Theme.textSecondary)
                    } else {
                        Text("No trades yet").font(Theme.display(22))
                    }
                }
                HStack(spacing: 8) {
                    ChangeLabel(change: model.summary(for: type)?.change24h)
                    TierBadge(tier: type.tier, catalog: model.catalog, compact: true)
                    Text("You own \(model.state.ownedUnits[type.id] ?? 0)").font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()
        }
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            let candles = history?.candles ?? []
            let up = (candles.last?.close ?? 0) >= (candles.first?.open ?? 0)
            let color = up ? Theme.positive : Theme.negative
            if candles.count >= 2 {
                Chart {
                    ForEach(candles) { c in
                        AreaMark(x: .value("Time", c.date), y: .value("Price", c.close))
                            .foregroundStyle(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Time", c.date), y: .value("Price", c.close))
                            .foregroundStyle(color)
                            .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            .interpolationMethod(.monotone)
                    }
                    if let s = selected {
                        RuleMark(x: .value("Time", s.date))
                            .foregroundStyle(.white.opacity(0.3))
                        PointMark(x: .value("Time", s.date), y: .value("Price", s.close))
                            .foregroundStyle(color)
                            .symbolSize(80)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing) { _ in
                        AxisGridLine().foregroundStyle(.white.opacity(0.06))
                        AxisValueLabel().foregroundStyle(Theme.textSecondary)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { _ in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { v in
                                        if let d: Date = proxy.value(atX: v.location.x) {
                                            let near = candles.min { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) }
                                            if near?.t != selected?.t { Haptics.shared.selection() }
                                            selected = near
                                        }
                                    }
                                    .onEnded { _ in selected = nil }
                            )
                    }
                }
                .frame(height: 190)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "chart.xyaxis.line").font(.largeTitle).foregroundStyle(Theme.textSecondary)
                    Text(model.isSignedIn ? "Not enough trades to chart yet." : "Sign in to see live prices.")
                        .font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity, minHeight: 190)
            }
            HStack(spacing: 6) {
                ForEach(ranges, id: \.bucket) { r in
                    let bucket = r.bucket
                    Button {
                        range = bucket
                        Haptics.shared.selection()
                        Task { history = await model.history(market, bucket: bucket) }
                    } label: {
                        Text(r.label)
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity)
                            .background(range == bucket ? Color.white.opacity(0.14) : .clear, in: Capsule())
                            .foregroundStyle(range == bucket ? Theme.text : Theme.textSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }

    private var bookCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Order book")
            if let s = snapshot {
                if s.bids.isEmpty && s.asks.isEmpty {
                    Text("No offers yet. Yours could be the first.").font(.subheadline).foregroundStyle(Theme.textSecondary)
                }
                let maxQty = max(1, (s.bids + s.asks).map(\.quantity).max() ?? 1)
                ForEach(Array(s.asks.prefix(5).reversed().enumerated()), id: \.offset) { _, l in
                    LevelRow(label: "Sell", level: l, color: Theme.negative, maxQty: maxQty)
                }
                if let bid = s.bestBid, let ask = s.bestAsk {
                    Text("Spread \(ask - bid)").font(.caption2.weight(.bold)).foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity)
                }
                ForEach(Array(s.bids.prefix(5).enumerated()), id: \.offset) { _, l in
                    LevelRow(label: "Buy", level: l, color: Theme.positive, maxQty: maxQty)
                }
            } else if loading {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                Text(model.isSignedIn ? "Couldn't load the market." : "Sign in to see live prices.")
                    .font(.subheadline).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }

    private var orderCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("Side", selection: $side) {
                Text("Buy").tag(Side.buy)
                Text("Sell").tag(Side.sell)
            }
            .pickerStyle(.segmented)
            .onChange(of: side) { _, _ in suggestPrice() }
            stepperRow("Price", value: $price, range: 1...100_000, suffix: "coins")
            stepperRow("Quantity", value: $quantity, range: 1...20, suffix: nil)
            Button {
                Task {
                    await model.placeOrder(market: market, side: side, price: price, quantity: quantity)
                    await load()
                }
            } label: {
                Text(model.isSignedIn ? "\(side == .buy ? "Buy" : "Sell") \(quantity) · up to \(price * quantity) coins" : "Save as draft")
            }
            .buttonStyle(GlowButtonStyle(colors: side == .buy ? [Theme.positive, Color(hex: "#22D3EE")] : [Theme.negative, Theme.accent]))
            Text(side == .buy
                 ? "You pay the seller's price if it's lower than yours. Coins are held until the order fills or you cancel."
                 : "You get the buyer's price if it's higher than yours. Units are held until the order fills or you cancel.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }

    private func stepperRow(_ label: String, value: Binding<Int>, range: ClosedRange<Int>, suffix: String?) -> some View {
        HStack {
            Text(label).font(.system(.subheadline, design: .rounded).weight(.semibold))
            Spacer()
            Button { if value.wrappedValue > range.lowerBound { value.wrappedValue -= 1; Haptics.shared.selection() } } label: {
                Image(systemName: "minus").frame(width: 34, height: 34).background(.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            Text("\(value.wrappedValue)\(suffix.map { " \($0)" } ?? "")")
                .font(.system(.headline, design: .rounded).monospacedDigit())
                .contentTransition(.numericText(value: Double(value.wrappedValue)))
                .animation(.snappy, value: value.wrappedValue)
                .frame(minWidth: 90)
            Button { if value.wrappedValue < range.upperBound { value.wrappedValue += 1; Haptics.shared.selection() } } label: {
                Image(systemName: "plus").frame(width: 34, height: 34).background(.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var myOrders: some View {
        let mine = (model.me?.openOrders ?? []).filter { $0.market == market }
        if !mine.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(text: "Your open orders")
                ForEach(mine) { o in
                    HStack {
                        Text("\(o.side.capitalized) \(o.remaining)/\(o.quantity) at \(o.price)")
                            .font(.system(.subheadline, design: .rounded).monospacedDigit())
                        Spacer()
                        Button("Cancel", role: .destructive) { Task { await model.cancelOrder(o.id); await load() } }
                            .buttonStyle(.borderless)
                    }
                }
            }
            .padding(16)
            .glassCard(cornerRadius: 24)
        }
    }

    private func load() async {
        loading = true
        snapshot = await model.market(market)
        history = await model.history(market, bucket: range)
        loading = false
        suggestPrice()
    }

    private func suggestPrice() {
        if let s = snapshot {
            price = side == .buy ? (s.bestAsk ?? s.bestBid ?? type.catalogValue) : (s.bestBid ?? s.bestAsk ?? type.catalogValue)
        } else {
            price = type.catalogValue
        }
    }
}
