import SwiftUI
import EverythingFightsKit

/// The week of login rewards. Today's tile glows until you grab it.
struct DailyRewardCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let status: DailyStatus
    @State private var burst = 0
    @State private var paid: Int?
    @State private var claiming = false

    private let gold = Color(hex: "#E8A400")

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Daily reward").font(Theme.display(20))
                    Text(status.claimedToday ? comeBack : "Day \(status.cycleIndex + 1) of 7 · \(status.streak) day streak")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                if let paid {
                    Text("+\(paid)")
                        .font(Theme.display(26))
                        .foregroundStyle(gold)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            HStack(spacing: 6) {
                ForEach(0..<status.cycle.count, id: \.self) { i in dayTile(i) }
            }
            if !status.claimedToday {
                Button {
                    Task { await claim() }
                } label: {
                    Label("Collect \(status.todayAmount) coins", systemImage: "gift.fill")
                }
                .buttonStyle(GlowButtonStyle(colors: [gold, Color(hex: "#FF8A3D")]))
                .disabled(claiming)
                .payoutOrigin("daily")
            }
        }
        .padding(16)
        .glassCard(cornerRadius: 24, tint: gold)
        .underglow(gold, radius: status.claimedToday ? 0 : 16, opacity: 0.35, period: 1.8)
        .overlay {
            ParticleBurst(color: gold, count: 40, seed: "daily-\(burst)", duration: 1.0)
                .id(burst)
                .opacity(burst > 0 ? 1 : 0)
                .allowsHitTesting(false)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.7), value: status)
        .animation(.spring(response: 0.45, dampingFraction: 0.6), value: paid)
    }

    private var comeBack: String {
        guard let reset = status.resetDate else { return "Come back tomorrow" }
        let hours = max(0, Int(reset.timeIntervalSinceNow / 3600))
        return hours > 0 ? "Next one in \(hours)h · \(status.streak) day streak" : "Next one any minute · \(status.streak) day streak"
    }

    @ViewBuilder private func dayTile(_ i: Int) -> some View {
        let state = status.state(ofDay: i)
        let big = i == status.cycle.count - 1
        VStack(spacing: 4) {
            Text("D\(i + 1)").font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(Theme.textSecondary)
            ZStack {
                if state == .done {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .black)).foregroundStyle(Theme.positive)
                } else {
                    Image(systemName: big ? "shippingbox.fill" : "circle.fill")
                        .font(.system(size: big ? 16 : 11, weight: .black))
                        .foregroundStyle(state == .today ? gold : Theme.textSecondary.opacity(0.5))
                        .symbolEffect(.pulse, isActive: state == .today && !reduceMotion)
                }
            }
            .frame(height: 20)
            Text("\(status.cycle[i])")
                .font(.system(size: 11, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(state == .today ? gold : Theme.text.opacity(state == .done ? 0.5 : 0.85))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background((state == .today ? gold.opacity(0.16) : Color.white.opacity(0.04)), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(state == .today ? gold : .clear, lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Day \(i + 1), \(status.cycle[i]) coins, \(state == .done ? "collected" : state == .today ? "today" : "coming up")")
    }

    private func claim() async {
        claiming = true
        defer { claiming = false }
        if let coins = await model.claimDaily() {
            paid = coins
            burst += 1
        }
    }
}
