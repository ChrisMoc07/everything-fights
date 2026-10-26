import SwiftUI
import EverythingFightsKit

/// The leagues as a road you climb, top league at the top. Your marker glows where you are,
/// and each stop shows what finishing a season there pays. Like a trophy road. Rule 17.
struct LeagueRoadView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let rating: Int

    var body: some View {
        let road = LeagueRoad(config: model.catalog.arena, rating: rating)
        NavigationStack {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(road.stops.reversed()) { stop in
                            stopRow(stop, isTop: stop.id == road.stops.last?.id)
                                .id(stop.id)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 24)
                }
                .scrollIndicators(.hidden)
                .onAppear { scroll.scrollTo(road.stops.first { $0.isCurrent }?.id, anchor: .center) }
            }
            .background(AuroraBackground(colors: [Color(hex: "#FF5E8A"), Color(hex: "#7AA2FF"), Color(hex: "#E8B923")], intensity: 0.2))
            .navigationTitle("League road")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }

    private func stopRow(_ stop: LeagueRoad.Stop, isTop: Bool) -> some View {
        let c = Color(hex: stop.league.color)
        return HStack(alignment: .top, spacing: 16) {
            // the road: a rail above each stop, filled as far as you've climbed
            VStack(spacing: 0) {
                if !isTop {
                    ZStack(alignment: .bottom) {
                        Capsule().fill(.white.opacity(0.08)).frame(width: 6)
                        Capsule().fill(LinearGradient(colors: [c, c.opacity(0.4)], startPoint: .bottom, endPoint: .top))
                            .frame(width: 6, height: 70 * stop.progress)
                            .shadow(color: c.opacity(0.7), radius: 6)
                    }
                    .frame(height: 70)
                }
                LeagueBadge(league: stop.league, size: stop.isCurrent ? 54 : 40)
                    .saturation(stop.reached ? 1 : 0)
                    .opacity(stop.reached ? 1 : 0.5)
                    .underglow(c, radius: stop.isCurrent ? 20 : 0, opacity: 0.5, period: 1.8)
            }
            .frame(width: 56)
            VStack(alignment: .leading, spacing: 4) {
                Spacer(minLength: isTop ? 0 : 70)
                HStack {
                    Text(stop.league.name).font(Theme.display(stop.isCurrent ? 24 : 19)).foregroundStyle(stop.reached ? Theme.text : Theme.textSecondary)
                    if stop.isCurrent { Pill(text: "You · \(rating)", symbol: "location.fill", color: c) }
                }
                Text("from \(stop.league.min) rating").font(.caption.monospacedDigit()).foregroundStyle(Theme.textSecondary)
                if stop.seasonReward > 0 {
                    Label("\(stop.seasonReward) coins a season", systemImage: "flag.checkered")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color(hex: "#E8A400"))
                }
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(stop.league.name), from \(stop.league.min) rating, pays \(stop.seasonReward) coins a season\(stop.isCurrent ? ", you are here" : "")")
    }
}
