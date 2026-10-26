import SwiftUI
import EverythingFightsKit

/// Coins on their way from where you earned them to your wallet.
struct Payout: Identifiable, Equatable {
    let id = UUID()
    let amount: Int
    /// Where they start, in screen points.
    let origin: CGPoint
    let plan: RewardCascade
    let start = Date()
}

extension AppModel {
    /// Send coins flying to the wallet from the view tagged with `payoutOrigin(key)`.
    func payout(_ amount: Int, from key: String) {
        guard amount > 0 else { return }
        let frame = payoutOrigins[key]
        let origin = frame.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: 200, y: 420)
        payouts.append(Payout(amount: amount, origin: origin, plan: RewardCascade.plan(amount: amount, reduceMotion: reduceMotion)))
    }

    func finishPayout(_ id: UUID) { payouts.removeAll { $0.id == id } }

    /// Demo mode has no server, so payouts land in the local wallet instead.
    func demoCredit(_ amount: Int) {
        guard isDemo else { return }
        state.coins = (state.coins ?? 0) + amount
        me = DemoData.me(catalog: catalog, state: state)
    }
}

/// Remembers where a view is on screen, so coins can fly out of it.
struct PayoutOrigin: ViewModifier {
    @Environment(AppModel.self) private var model
    let key: String

    func body(content: Content) -> some View {
        content.background(
            GeometryReader { g in
                Color.clear
                    .onAppear { model.payoutOrigins[key] = g.frame(in: .global) }
                    .onChange(of: g.frame(in: .global)) { _, f in model.payoutOrigins[key] = f }
            }
        )
    }
}

extension View {
    func payoutOrigin(_ key: String) -> some View { modifier(PayoutOrigin(key: key)) }
}
