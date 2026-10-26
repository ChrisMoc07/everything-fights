import SwiftUI
import EverythingFightsKit

struct ArenaLeaderboardView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var viewing: ArenaLeader?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    if let b = model.arenaBoard {
                        HStack(spacing: 8) {
                            ForEach(b.leagues) { l in
                                VStack(spacing: 4) {
                                    LeagueBadge(league: l, size: 26)
                                    Text("\(l.min)").font(.system(size: 9, weight: .bold).monospacedDigit()).foregroundStyle(Theme.textSecondary)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(.bottom, 8)
                        ForEach(b.players) { r in
                            let isMe = r.playerId == model.state.playerID || (model.isDemo && r.playerId == DemoData.playerID)
                            let league = model.catalog.arena.league(for: r.rating)
                            Button { if !isMe { viewing = r } } label: {
                                HStack(spacing: 12) {
                                    Text("\(r.rank)").font(Theme.display(18)).frame(width: 34)
                                        .foregroundStyle(r.rank <= 3 ? Color(hex: "#E8A400") : Theme.textSecondary)
                                    LeagueBadge(league: league, size: 26)
                                    Text(r.playerId).font(.system(.body, design: .rounded).weight(isMe ? .heavy : .semibold)).lineLimit(1)
                                    Spacer()
                                    Text("\(r.rating)").font(.system(.headline, design: .rounded).monospacedDigit())
                                }
                                .padding(12)
                                .background(isMe ? Theme.accent.opacity(0.18) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .buttonStyle(PressableStyle())
                            .accessibilityHint(isMe ? "" : "Shows their fighters")
                        }
                    } else {
                        ProgressView().padding(40)
                    }
                }
                .padding(16)
            }
            .background(AuroraBackground(colors: [Color(hex: "#FF5E8A"), Color(hex: "#7AA2FF")], intensity: 0.2))
            .navigationTitle("Arena ladder")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
            .task { await model.refreshArenaBoard() }
            .sheet(item: $viewing) { PlayerSheet(playerID: $0.playerId) }
        }
    }
}
