import SwiftUI
import EverythingFightsKit

/// Arena on the Battle tab: your rating, defense, who to fight, and recent fights.
struct ArenaPanel: View {
    @Environment(AppModel.self) private var model
    let team: [FighterType]
    let onFight: (BattleView.Match) -> Void
    @State private var busy: String?
    @State private var showBoard = false
    @State private var offerTo: String?
    @State private var viewing: String?
    @State private var showRoad = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !model.isSignedIn {
                signedOut
            } else if let p = model.arena {
                header(p)
                if let s = model.season { SeasonCard(status: s) }
                defense(p)
                opponents
                if !p.recent.isEmpty { history(p) }
            } else {
                HStack { ProgressView(); Text("Loading the Arena…").foregroundStyle(Theme.textSecondary) }
                    .frame(maxWidth: .infinity, minHeight: 120)
                    .glassCard(cornerRadius: 24)
            }
            if let err = model.arenaError {
                Label(err, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
            }
        }
        .onAppear { if model.route.road { showRoad = true } }
        .task {
            await model.refreshArena()
            await model.refreshSeason()
        }
        .sheet(isPresented: $showBoard) { ArenaLeaderboardView() }
        .sheet(isPresented: $showRoad) { LeagueRoadView(rating: model.arena?.rating ?? model.catalog.arena.startRating) }
        .sheet(item: Binding(get: { offerTo.map(Recipient.init) }, set: { offerTo = $0?.id })) {
            OfferComposer(draft: OfferDraft(to: $0.id))
        }
        .sheet(item: Binding(get: { viewing.map(Recipient.init) }, set: { viewing = $0?.id })) {
            PlayerSheet(playerID: $0.id)
        }
    }

    private var signedOut: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("The Arena").font(Theme.display(26))
            Text("Fight other players' teams. The server runs every battle, so nobody can fake a win, and your phone replays it move for move.")
                .font(.subheadline).foregroundStyle(Theme.textSecondary)
            Label("Sign in on the You tab to enter.", systemImage: "person.crop.circle.badge.exclamationmark")
                .font(.footnote.weight(.semibold))
        }
        .padding(16)
        .glassCard(cornerRadius: 24, tint: Color(hex: "#FF5E8A"))
    }

    private func header(_ p: ArenaProfile) -> some View {
        let cfg = model.catalog.arena
        let league = cfg.league(for: p.rating)
        let next = cfg.nextLeague(after: p.rating)
        let c = Color(hex: league.color)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                LeagueBadge(league: league)
                VStack(alignment: .leading, spacing: 2) {
                    Text(league.name.uppercased()).font(.system(size: 12, weight: .black, design: .rounded)).tracking(2).foregroundStyle(c)
                    RollingNumber(value: p.rating, font: Theme.display(38))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    if let rank = p.rank { Pill(text: "#\(rank)", symbol: "list.number", color: c) }
                    Text("\(p.wins)W · \(p.losses)L").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(Theme.textSecondary)
                }
            }
            GradientBar(value: cfg.leagueProgress(p.rating), colors: [c.opacity(0.7), c], height: 8)
            HStack {
                Text(next.map { "\($0.needed) to \($0.league.name)" } ?? "Top league").font(.caption.weight(.semibold))
                Spacer()
                Text("\(p.fightsLeftToday) fights left today").font(.caption.monospacedDigit()).foregroundStyle(Theme.textSecondary)
                Button { showRoad = true } label: { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(c)
                    .accessibilityLabel("League road")
                Button { showBoard = true } label: { Image(systemName: "trophy.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(c)
                    .accessibilityLabel("Arena leaderboard")
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24, tint: c)
        .underglow(c, radius: 18, opacity: 0.3, period: 2.6)
    }

    private func defense(_ p: ArenaProfile) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Your defense", trailing: p.defenseValid || p.defense.isEmpty ? nil : "needs fixing")
            HStack(spacing: -8) {
                ForEach(Array(p.defense.enumerated()), id: \.offset) { _, id in
                    if let t = model.catalog.type(id) { FighterToken(type: t, catalog: model.catalog, size: 44) }
                }
                if p.defense.isEmpty {
                    Text("Other players fight this team while you're away.").font(.footnote).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Button {
                    Task { await model.setDefense(team) }
                } label: {
                    Text(p.defense.isEmpty ? "Set from team" : "Use my team").font(.footnote.weight(.heavy))
                }
                .buttonStyle(GlassCapsuleStyle())
                .frame(width: 150)
                .disabled(team.isEmpty || team.map(\.id) == p.defense)
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }

    private var opponents: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(text: "Opponents", trailing: team.isEmpty ? "pick a team first" : nil)
            if model.arenaOpponents.isEmpty {
                Text("No one to fight yet. Ask a friend to set a defense team.").font(.footnote).foregroundStyle(Theme.textSecondary)
            }
            ForEach(model.arenaOpponents) { o in
                let league = model.catalog.arena.league(for: o.rating)
                HStack(spacing: 12) {
                    LeagueBadge(league: league, size: 30)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(o.playerId).font(.system(.subheadline, design: .rounded).weight(.heavy)).lineLimit(1)
                        HStack(spacing: -6) {
                            ForEach(Array(o.team.enumerated()), id: \.offset) { _, id in
                                if let t = model.catalog.type(id) { FighterToken(type: t, catalog: model.catalog, size: 26) }
                            }
                        }
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(o.rating)").font(.system(.subheadline, design: .rounded).weight(.heavy).monospacedDigit())
                        Text("+\(o.onWin) / \(o.onLoss)").font(.caption2.weight(.bold).monospacedDigit()).foregroundStyle(Theme.textSecondary)
                    }
                    Button {
                        Task { await fight(o) }
                    } label: {
                        if busy == o.playerId { ProgressView().tint(.white) } else { Image(systemName: "bolt.fill") }
                    }
                    .buttonStyle(GlowButtonStyle(colors: [Color(hex: league.color), Theme.accentAlt]))
                    .frame(width: 64)
                    .disabled(team.isEmpty || busy != nil || (model.arena?.fightsLeftToday ?? 0) == 0)
                    .accessibilityLabel("Fight \(o.playerId)")
                }
                .padding(12)
                .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .contextMenu {
                    Button { viewing = o.playerId } label: { Label("See their binder", systemImage: "person.crop.rectangle.stack") }
                    Button { offerTo = o.playerId } label: { Label("Offer a trade", systemImage: "arrow.left.arrow.right") }
                }
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }

    private func history(_ p: ArenaProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(text: "Recent", trailing: "tap to replay")
            ForEach(p.recent.prefix(8)) { f in
                Button {
                    if let m = model.arenaMatch(for: f, replayOnly: true) { onFight(m) }
                } label: {
                    HStack(spacing: 10) {
                        Text(f.result == "win" ? "W" : (f.result == "loss" ? "L" : "D"))
                            .font(.system(size: 13, weight: .black, design: .rounded))
                            .frame(width: 26, height: 26)
                            .background((f.won ? Theme.positive : Theme.negative).opacity(0.2), in: Circle())
                            .foregroundStyle(f.won ? Theme.positive : Theme.negative)
                        VStack(alignment: .leading, spacing: 1) {
                            Text((f.isDefense ? "Defended vs " : "Attacked ") + f.opponent).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text("\(f.rounds) rounds").font(.caption2).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        let d = f.rating.after - f.rating.before
                        Text(d >= 0 ? "+\(d)" : "\(d)")
                            .font(.system(.subheadline, design: .rounded).weight(.heavy).monospacedDigit())
                            .foregroundStyle(d >= 0 ? Theme.positive : Theme.negative)
                        Image(systemName: "play.circle.fill").foregroundStyle(Theme.textSecondary)
                    }
                }
                .buttonStyle(PressableStyle())
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24)
    }

    private struct Recipient: Identifiable { let id: String }

    private func fight(_ o: ArenaOpponent) async {
        busy = o.playerId
        defer { busy = nil }
        Haptics.shared.tap(0.8)
        SoundPlayer.shared.play(.tap)
        if let m = await model.arenaFight(opponent: o, team: team) { onFight(m) }
    }
}
