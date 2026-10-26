import SwiftUI
import EverythingFightsKit

/// This week's season: time left, whether you've played enough, and last week's payout.
struct SeasonCard: View {
    @Environment(AppModel.self) private var model
    let status: SeasonStatus
    @State private var burst = 0
    @State private var claiming = false

    private let gold = Color(hex: "#E8A400")

    var body: some View {
        let league = model.catalog.arena.leagues.first { $0.id == status.current?.league }
        let c = Color(hex: league?.color)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Season \(status.current?.number ?? 0)").font(Theme.display(20))
                Spacer()
                if let end = status.current?.endDate {
                    TimelineView(.periodic(from: .now, by: 60)) { t in
                        Label(countdown(from: t.date, to: end), systemImage: "hourglass")
                            .font(.caption.monospacedDigit().weight(.bold))
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            if status.fightsToQualify > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(status.fightsToQualify) more fight\(status.fightsToQualify == 1 ? "" : "s") to qualify")
                        .font(.subheadline.weight(.semibold))
                    GradientBar(value: Double(status.current?.fights ?? 0) / Double(max(status.minFights, 1)), colors: [c.opacity(0.6), c], height: 6)
                }
            } else if let cur = status.current {
                Label("Qualified. Finish in \(league?.name ?? cur.league) for \(cur.reward) coins.", systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.positive)
            }
            rewardLadder
            if let last = status.last, last.claimable {
                Button {
                    Task {
                        claiming = true
                        if await model.claimSeason() != nil { burst += 1 }
                        claiming = false
                    }
                } label: {
                    Label("Collect \(last.reward) for season \(last.number)", systemImage: "flag.checkered")
                }
                .buttonStyle(GlowButtonStyle(colors: [gold, Color(hex: "#FF8A3D")]))
                .disabled(claiming)
                .payoutOrigin("season")
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24, tint: gold)
        .underglow(gold, radius: status.last?.claimable == true ? 16 : 0, opacity: 0.35, period: 1.8)
        .overlay {
            ParticleBurst(color: gold, count: 40, seed: "season-\(burst)", duration: 1.0)
                .id(burst)
                .opacity(burst > 0 ? 1 : 0)
                .allowsHitTesting(false)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.7), value: status)
    }

    /// What each league pays, with yours lit up.
    private var rewardLadder: some View {
        HStack(spacing: 4) {
            ForEach(model.catalog.arena.leagues) { l in
                let mine = l.id == status.current?.league
                let c = Color(hex: l.color)
                VStack(spacing: 3) {
                    Circle().fill(c).frame(width: 8, height: 8).shadow(color: c.opacity(mine ? 0.9 : 0), radius: 4)
                    Text("\(status.rewards[l.id] ?? 0)")
                        .font(.system(size: 10, weight: .heavy, design: .rounded).monospacedDigit())
                        .foregroundStyle(mine ? c : Theme.textSecondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(mine ? c.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(l.name) pays \(status.rewards[l.id] ?? 0) coins\(mine ? ", you're here" : "")")
            }
        }
    }
}
