import SwiftUI
import EverythingFightsKit

/// Coins arc from where you earned them up to a wallet chip that drops in at the top,
/// which bumps and counts up as they land. Rules from docs/design.md (rule 11).
struct CoinFlightOverlay: View {
    @Environment(AppModel.self) private var model
    @State private var shown: Int?
    @State private var bump = 0

    private let gold = Color(hex: "#E8A400")

    var body: some View {
        GeometryReader { g in
            let target = CGPoint(x: g.size.width - 64, y: g.safeAreaInsets.top + 24)
            ZStack(alignment: .topTrailing) {
                if !model.payouts.isEmpty {
                    wallet
                        .padding(.top, g.safeAreaInsets.top + 6)
                        .padding(.trailing, 16)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                TimelineView(.animation(paused: model.payouts.isEmpty)) { tl in
                    Canvas { ctx, _ in
                        for p in model.payouts { draw(p, at: tl.date, to: target, in: &ctx) }
                    }
                }
                .allowsHitTesting(false)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topTrailing)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: model.payouts.isEmpty)
        .onChange(of: model.payouts) { old, new in
            for p in new where !old.contains(p) { run(p) }
        }
    }

    private var wallet: some View {
        HStack(spacing: 6) {
            Image(systemName: "circle.hexagongrid.fill").foregroundStyle(gold)
                .symbolEffect(.bounce, value: bump)
            Text("\(shown ?? model.coinsAvailable)")
                .font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit())
                .contentTransition(.numericText(value: Double(shown ?? model.coinsAvailable)))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .glassCard(cornerRadius: 20, tint: gold)
        .underglow(gold, radius: 14, opacity: 0.4, period: 1.4)
        .scaleEffect(bump % 2 == 1 ? 1.08 : 1)
        .animation(.spring(response: 0.18, dampingFraction: 0.5), value: bump)
        .accessibilityLabel("Wallet")
    }

    /// One payout's coins at this moment: a quadratic arc that bows out sideways, easing in.
    private func draw(_ p: Payout, at now: Date, to target: CGPoint, in ctx: inout GraphicsContext) {
        let t = now.timeIntervalSince(p.start)
        let plan = p.plan
        // spark where you tapped
        if t < 0.25 {
            let k = t / 0.25
            let r = 10 + 40 * k
            ctx.opacity = 1 - k
            ctx.stroke(Path(ellipseIn: CGRect(x: p.origin.x - r, y: p.origin.y - r, width: r * 2, height: r * 2)),
                       with: .color(gold), lineWidth: 3 * (1 - k))
        }
        var rng = SeededRandom(p.id.uuidString)
        for i in 0..<plan.coins {
            let bow = (rng.unit() - 0.5) * 220
            let size = 9 + rng.unit() * 5
            let local = (t - plan.launch(i)) / plan.flight
            guard local >= 0, local < 1 else { continue }
            let e = local * local * (3 - 2 * local) // smoothstep
            let mid = CGPoint(x: (p.origin.x + target.x) / 2 + bow, y: min(p.origin.y, target.y) - 60)
            let x = (1 - e) * (1 - e) * p.origin.x + 2 * (1 - e) * e * mid.x + e * e * target.x
            let y = (1 - e) * (1 - e) * p.origin.y + 2 * (1 - e) * e * mid.y + e * e * target.y
            let s = size * (1 - 0.35 * e)
            ctx.opacity = 1
            ctx.fill(Path(ellipseIn: CGRect(x: x - s / 2, y: y - s / 2, width: s, height: s)), with: .color(gold))
            ctx.fill(Path(ellipseIn: CGRect(x: x - s / 4, y: y - s / 3, width: s / 2.5, height: s / 3)), with: .color(.white.opacity(0.7)))
        }
    }

    private func run(_ p: Payout) {
        Task { @MainActor in
            let plan = p.plan
            shown = max(0, model.coinsAvailable - p.amount)
            SoundPlayer.shared.play(.coin, volume: Float(0.5 + 0.5 * plan.weight))
            try? await Task.sleep(for: .seconds(plan.countAt))
            // count up while the coins land
            withAnimation(.easeOut(duration: plan.countDuration)) { shown = model.coinsAvailable }
            let landing = max(plan.lastLanding - plan.countAt, 0)
            let ticks = min(plan.coins, 5)
            for i in 0..<ticks {
                try? await Task.sleep(for: .seconds(landing / Double(max(ticks, 1))))
                bump += 1
                Haptics.shared.tap(0.25 + 0.1 * Double(i))
            }
            Haptics.shared.success()
            try? await Task.sleep(for: .seconds(0.6))
            model.finishPayout(p.id)
            if model.payouts.isEmpty { shown = nil }
        }
    }
}
