import SwiftUI
import EverythingFightsKit

/// Someone else's binder and record, with a shortcut to offer them a trade.
struct PlayerSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let playerID: String
    @State private var profile: PlayerProfile?
    @State private var loaded = false
    @State private var composing = false
    private let columns = [GridItem(.adaptive(minimum: 76), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let p = profile {
                        header(p)
                        SectionTitle(text: "Binder", trailing: "\(p.distinct) fighters · \(p.units) units")
                        if p.binder.isEmpty {
                            Text("Nothing to trade yet.").font(.footnote).foregroundStyle(Theme.textSecondary)
                        }
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(p.binder, id: \.id) { entry in
                                if let t = model.catalog.type(entry.id) { binderSlot(t, count: entry.count) }
                            }
                        }
                        .padding(14)
                        .glassCard(cornerRadius: 22)
                    } else if loaded {
                        ContentUnavailableView("Couldn't load \(playerID)", systemImage: "person.crop.circle.badge.questionmark")
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                    }
                }
                .padding(16)
            }
            .scrollIndicators(.hidden)
            .background(AuroraBackground(colors: [Color(hex: "#7AA2FF"), Theme.accent], intensity: 0.18))
            .navigationTitle(playerID)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Done") { dismiss() } }
                if playerID != (model.state.playerID ?? DemoData.playerID) {
                    ToolbarItem(placement: .topBarTrailing) { SafetyMenu(player: playerID) }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if profile != nil && playerID != (model.state.playerID ?? DemoData.playerID) {
                    Button { composing = true } label: { Label("Offer a trade", systemImage: "arrow.left.arrow.right") }
                        .buttonStyle(GlowButtonStyle())
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }
            }
            .task {
                profile = await model.profile(of: playerID)
                loaded = true
            }
            .sheet(isPresented: $composing) { OfferComposer(draft: OfferDraft(to: playerID)) }
        }
    }

    private func header(_ p: PlayerProfile) -> some View {
        HStack(spacing: 14) {
            if let a = p.arena {
                let league = model.catalog.arena.league(for: a.rating)
                LeagueBadge(league: league)
                VStack(alignment: .leading, spacing: 2) {
                    Text(league.name.uppercased()).font(.system(size: 12, weight: .black, design: .rounded)).tracking(2)
                        .foregroundStyle(Color(hex: league.color))
                    Text("\(a.rating)").font(Theme.display(30))
                    Text("\(a.wins)W · \(a.losses)L").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(Theme.textSecondary)
                }
            } else {
                Image(systemName: "person.crop.circle.fill").font(.system(size: 44)).foregroundStyle(Theme.textSecondary)
                Text("Hasn't entered the Arena").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            if !p.completeSets.isEmpty {
                Pill(text: "\(p.completeSets.count) set\(p.completeSets.count == 1 ? "" : "s")", symbol: "checkmark.seal.fill", color: Theme.positive)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }

    private func binderSlot(_ t: FighterType, count: Int) -> some View {
        let youHave = model.tradableFighters[t.id] ?? 0
        return VStack(spacing: 4) {
            FighterToken(type: t, catalog: model.catalog, size: 52)
                .overlay(alignment: .bottomTrailing) {
                    if count > 1 {
                        Text("×\(count)").font(.system(size: 10, weight: .black, design: .rounded))
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(.black.opacity(0.7), in: Capsule())
                    }
                }
            Text(t.name).font(.system(.caption2, design: .rounded).weight(.bold)).lineLimit(1)
            if youHave == 0 {
                Text("NEW TO YOU").font(.system(size: 8, weight: .heavy, design: .rounded)).foregroundStyle(Theme.accent)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(t.name), \(count)\(youHave == 0 ? ", you don't have one" : "")")
    }
}
