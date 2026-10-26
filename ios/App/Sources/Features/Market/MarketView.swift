import Charts
import SwiftUI
import EverythingFightsKit

struct MarketView: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var path: [FighterType] = []
    @State private var showTrades = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    walletCard
                    if !model.state.drafts.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle(text: "Drafts made offline")
                            ForEach(model.state.drafts) { DraftRow(action: $0) }
                        }
                    }
                    if !model.watchedTypes.isEmpty && search.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            SectionTitle(text: "Watching", trailing: alertsLabel)
                                .padding(.bottom, 6)
                            ForEach(model.watchedTypes) { type in
                                NavigationLink(value: type) { MarketRow(type: type) }
                                    .buttonStyle(PressableStyle())
                                if type.id != model.watchedTypes.last?.id { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
                            }
                        }
                        .padding(14)
                        .glassCard(cornerRadius: 22, tint: Color(hex: "#FFD23F"))
                    }
                    if !movers.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle(text: "Top movers · 24h")
                            ScrollView(.horizontal) {
                                HStack(spacing: 12) {
                                    ForEach(movers) { m in
                                        NavigationLink(value: m.type) { MoverTile(type: m.type, summary: m.summary) }
                                            .buttonStyle(PressableStyle())
                                            .scrollTransition(axis: .horizontal) { content, phase in
                                                content
                                                    .scaleEffect(phase.isIdentity ? 1 : 0.9)
                                                    .opacity(phase.isIdentity ? 1 : 0.6)
                                                    .rotation3DEffect(.degrees(phase.value * -18), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                                            }
                                    }
                                }
                                .scrollTargetLayout()
                            }
                            .scrollTargetBehavior(.viewAligned)
                            .scrollIndicators(.hidden)
                        }
                    }
                    ForEach(model.catalog.sets) { set in
                        let types = model.catalog.types(in: set.id).filter { matches($0) }
                        if !types.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                SectionTitle(text: set.name)
                                    .padding(.bottom, 6)
                                ForEach(types) { type in
                                    NavigationLink(value: type) { MarketRow(type: type) }
                                        .buttonStyle(PressableStyle())
                                    if type.id != types.last?.id { Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1) }
                                }
                            }
                            .padding(14)
                            .glassCard(cornerRadius: 22)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground(colors: [Color(hex: "#22D3EE"), Color(hex: "#3DDC84"), Theme.accent], intensity: 0.18))
            .navigationTitle("Market")
            .searchable(text: $search, prompt: "Find a fighter")
            .navigationDestination(for: FighterType.self) { MarketDetailView(type: $0) }
            .onAppear {
                if path.isEmpty, let t = model.route.marketDetail.flatMap({ model.catalog.type($0) }) { path = [t] }
            }
            .refreshable { await model.refreshAll() }
            .task {
                await model.refreshMarketList()
                await model.refreshOffers()
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showTrades = true } label: {
                        Image(systemName: "arrow.left.arrow.right.circle.fill")
                            .overlay(alignment: .topTrailing) {
                                if !model.offers.waiting.isEmpty {
                                    Text("\(model.offers.waiting.count)")
                                        .font(.system(size: 10, weight: .black))
                                        .foregroundStyle(.white)
                                        .padding(4)
                                        .background(Theme.negative, in: Circle())
                                        .offset(x: 8, y: -8)
                                }
                            }
                    }
                    .accessibilityLabel("Trades, \(model.offers.waiting.count) waiting")
                }
            }
            .sheet(isPresented: $showTrades) { TradesView() }
            .onAppear { if model.route.trades { showTrades = true } }
            .onChange(of: model.deepLink) { _, link in
                if link == .offers { showTrades = true; model.deepLink = nil }
            }
        }
    }

    private var alertsLabel: String? {
        let live = model.state.watchlist.alerts.filter { !$0.fired }.count
        return live > 0 ? "\(live) alert\(live == 1 ? "" : "s") on" : nil
    }

    private func matches(_ t: FighterType) -> Bool {
        search.isEmpty || t.name.localizedCaseInsensitiveContains(search)
    }

    struct Mover: Identifiable {
        let type: FighterType
        let summary: MarketSummary
        var id: String { type.id }
    }

    /// Biggest 24h moves either way.
    private var movers: [Mover] {
        var out: [Mover] = []
        for t in model.catalog.types {
            if let s = model.summary(for: t), s.change24h != nil { out.append(Mover(type: t, summary: s)) }
        }
        out.sort { abs($0.summary.change24h ?? 0) > abs($1.summary.change24h ?? 0) }
        return Array(out.prefix(6))
    }

    @ViewBuilder private var walletCard: some View {
        if !model.isSignedIn {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.badge.exclamationmark").font(.title2).foregroundStyle(Theme.accent)
                Text("Sign in on the You tab to trade.").font(.subheadline.weight(.semibold))
                Spacer()
            }
            .padding(16)
            .glassCard(cornerRadius: 22)
        } else if let coins = model.me?.coins {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("COINS").font(.system(size: 11, weight: .heavy, design: .rounded)).tracking(2).foregroundStyle(Theme.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "circle.hexagongrid.fill").foregroundStyle(Color(hex: "#E8A400"))
                        RollingNumber(value: coins.available, font: Theme.display(34))
                    }
                }
                Spacer()
                if coins.reserved > 0 {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(coins.reserved)").font(.system(.headline, design: .rounded).monospacedDigit())
                        Text("held by bids").font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .padding(18)
            .glassCard(cornerRadius: 24, tint: Color(hex: "#E8A400"))
        }
    }
}
