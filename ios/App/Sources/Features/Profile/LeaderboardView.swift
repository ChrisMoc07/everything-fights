import SwiftUI
import EverythingFightsKit

struct LeaderboardView: View {
    @Environment(AppModel.self) private var model
    @State private var loading = true

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if let board = model.leaderboard {
                    if board.players.isEmpty {
                        ContentUnavailableView("Nobody yet", systemImage: "trophy", description: Text("Scan and claim fighters to get on the board."))
                    }
                    ForEach(board.players) { r in row(r, isMe: r.playerId == model.state.playerID) }
                    if let me = board.me, !board.players.contains(where: { $0.playerId == me.playerId }) {
                        Image(systemName: "ellipsis").foregroundStyle(Theme.textSecondary).padding(4)
                        row(me, isMe: true)
                    }
                } else if loading {
                    ProgressView().padding(.top, 60)
                } else {
                    ContentUnavailableView("Can't load the leaderboard", systemImage: "wifi.slash",
                                           description: Text("Check the server address on the settings screen."))
                }
            }
            .padding(16)
        }
        .background(AuroraBackground(colors: [Color(hex: "#E8A400"), Theme.accent], intensity: 0.2))
        .navigationTitle("Leaderboard")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await model.refreshLeaderboard()
            loading = false
        }
        .refreshable { await model.refreshLeaderboard() }
    }

    private func row(_ r: LeaderRow, isMe: Bool) -> some View {
        let medal: Color? = r.rank == 1 ? Color(hex: "#FFD23F") : (r.rank == 2 ? Color(hex: "#D9DDE6") : (r.rank == 3 ? Color(hex: "#E39B5B") : nil))
        return HStack(spacing: 14) {
            Text("\(r.rank)")
                .font(Theme.display(18))
                .foregroundStyle(medal ?? Theme.textSecondary)
                .frame(width: 40, height: 40)
                .background((medal ?? .white).opacity(medal == nil ? 0.05 : 0.18), in: Circle())
                .shadow(color: (medal ?? .clear).opacity(0.6), radius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.playerId).font(.system(.headline, design: .rounded).weight(.heavy)).lineLimit(1)
                Text("\(r.units) unit\(r.units == 1 ? "" : "s")").font(.caption).foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(r.fighters)").font(Theme.display(22))
                Text("FIGHTERS").font(.system(size: 9, weight: .heavy, design: .rounded)).tracking(1).foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(12)
        .glassCard(cornerRadius: 20, tint: isMe ? Theme.accent : .white)
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(isMe ? Theme.accent.opacity(0.7) : .clear, lineWidth: 1.5))
    }
}
