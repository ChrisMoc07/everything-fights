import SwiftUI
import EverythingFightsKit

/// The reveal: the orb climbs through the rarity colors to the real one (sometimes hanging
/// on the tier below before the last jump), then flash, shockwave, sparks, and the card flips in.
/// Tap anywhere to skip to the card.
struct RevealView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let card: PersonalCard
    let isNewType: Bool

    enum Phase { case charge, card }
    @State private var phase: Phase = .charge
    @State private var orb = false
    @State private var flash = 0.0
    @State private var flipped = false
    @State private var burstID = 0
    @State private var shareImage: Image?
    @State private var started = false
    @State private var shock = 0
    /// The color the orb is showing right now. Climbs during the charge.
    @State private var shown: Tier = .common
    @State private var trembling = false

    var body: some View {
        let type = model.catalog.type(card.typeID)!
        let style = Style.tier(type.tier, catalog: model.catalog)
        let tint = Color(style.color)
        ZStack {
            Theme.background.ignoresSafeArea()
            AuroraBackground(colors: [tint, tint.opacity(0.6), Theme.accentAlt.opacity(0.4)], intensity: phase == .card ? 0.35 : 0.15)

            if phase == .charge {
                chargeOrb(tint: Theme.tierColor(shown, model.catalog), style: style)
                    .transition(.scale(scale: 1.6).combined(with: .opacity))
            }

            if phase == .card {
                VStack(spacing: 18) {
                    VStack(spacing: 6) {
                        WaveText(text: isNewType ? "NEW DISCOVERY" : "ANOTHER \(type.name.uppercased())",
                                 font: .system(size: 13, weight: .black, design: .rounded))
                            .tracking(3)
                            .foregroundStyle(tint)
                            .shadow(color: tint.opacity(0.8), radius: 10)
                        HStack(spacing: 8) {
                            TierBadge(tier: type.tier, catalog: model.catalog)
                            if model.scanXP > 0 { Pill(text: "+\(model.scanXP) XP", symbol: "star.fill", color: Color(hex: "#E8A400")) }
                        }
                    }
                    .opacity(flipped ? 1 : 0)
                    .offset(y: flipped ? 0 : -10)

                    let look = model.look(for: type)
                    TiltCard(foil: min(1, style.foil + look.finish.foilBoost)) {
                        FighterCardView(card: card, type: type, photo: model.photos.load(card.photoFilename),
                                        catalog: model.catalog, cardFrame: model.progress.frame)
                            .cardLook(look, color: Theme.elementColor(type.element))
                    }
                    .underglow(tint, radius: max(style.glowRadius, 10), opacity: max(style.glowOpacity, 0.35), period: style.breathPeriod)
                    .rotation3DEffect(.degrees(flipped ? 0 : 100), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
                    .scaleEffect(flipped ? 1 : 0.6)
                    .opacity(flipped ? 1 : 0)

                    HStack(spacing: 12) {
                        if let shareImage {
                            ShareLink(item: shareImage, preview: SharePreview(card.nickname, image: shareImage)) {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(GlassCapsuleStyle())
                        }
                        Button {
                            Haptics.shared.tap(0.4)
                            dismiss()
                        } label: {
                            Text("Keep")
                        }
                        .buttonStyle(GlowButtonStyle(colors: [tint, Theme.accentAlt]))
                    }
                    .opacity(flipped ? 1 : 0)
                }
                .padding(.horizontal, 20)
            }

            ParticleBurst(color: tint, count: style.particles, seed: "\(card.id)-\(burstID)", duration: 1.2)
                .id(burstID)
                .opacity(burstID > 0 ? 1 : 0)

            Color.white.opacity(flash).ignoresSafeArea().allowsHitTesting(false)
        }
        .shockwave(trigger: shock, amplitude: style.ceremony == .full ? 26 : 14)
        .contentShape(Rectangle())
        .onTapGesture { if phase == .charge { reveal(style: style) } }
        .task {
            guard !started else { return }
            started = true
            await run(style: style)
        }
        .onDisappear { model.acknowledgeScanRewards() }
    }

    private func chargeOrb(tint: Color, style: TierStyle) -> some View {
        ZStack {
            // light rays
            TimelineView(.animation(paused: reduceMotion)) { tl in
                let angle = tl.date.timeIntervalSinceReferenceDate * 40
                AngularGradient(colors: [tint.opacity(0.0), tint.opacity(0.5), tint.opacity(0.0), tint.opacity(0.4), tint.opacity(0.0),
                                         tint.opacity(0.5), tint.opacity(0.0)], center: .center)
                    .mask(Circle().frame(width: 420, height: 420).blur(radius: 30))
                    .rotationEffect(.degrees(angle))
                    .opacity(orb ? 0.9 : 0.2)
            }
            Circle()
                .fill(RadialGradient(colors: [.white, tint, tint.opacity(0)], center: .center, startRadius: 2, endRadius: 110))
                .frame(width: 220, height: 220)
                .scaleEffect(orb ? 1.0 : 0.25)
                .blur(radius: 4)
                .shadow(color: tint, radius: 40)
            VStack(spacing: 6) {
                Text(shown == .common ? "Something's here…" : "\(shown.displayName.uppercased())…")
                    .font(.system(.headline, design: .rounded).weight(.heavy))
                    .foregroundStyle(.white.opacity(0.9))
                    .id(shown)
                    .transition(.scale(scale: 1.4).combined(with: .opacity))
                Text("tap to open").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.45))
            }
            .offset(y: 170)
        }
        // the hang before a last-second upgrade: the orb shivers
        .offset(x: trembling && !reduceMotion ? 3 : 0)
        .animation(trembling ? .linear(duration: 0.05).repeatForever(autoreverses: true) : .default, value: trembling)
        .animation(.spring(response: 0.35, dampingFraction: 0.6), value: shown)
    }

    private func run(style: TierStyle) async {
        shareImage = ShareCardRenderer.render(card: card, catalog: model.catalog, photo: model.photos.load(card.photoFilename),
                                              cardFrame: model.progress.frame)
        if reduceMotion {
            phase = .card
            withAnimation(.easeOut(duration: 0.3)) { flipped = true }
            Haptics.shared.success()
            SoundPlayer.shared.play(SoundEffect.reveal(style.tier))
            return
        }
        Haptics.shared.play(style.haptic)
        SoundPlayer.shared.play(.revealCharge, volume: Float(min(1, 0.4 + style.charge / 3)))
        withAnimation(.easeIn(duration: style.charge)) { orb = true }

        let script = RevealScript.make(final: style.tier, charge: style.charge, seed: card.id.uuidString)
        let began = Date()
        func wait(until t: Double) async {
            let left = t - Date().timeIntervalSince(began)
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
        }
        for (i, step) in script.steps.enumerated().dropFirst() {
            // the last jump in a hang: shiver first
            if step.fakeOut && step.tier > shown { trembling = true }
            await wait(until: step.at)
            guard phase == .charge else { return }
            trembling = false
            shown = step.tier
            Haptics.shared.tap(0.3 + 0.12 * Double(step.tier.order))
            SoundPlayer.shared.play(.tap, volume: Float(min(1, 0.4 + 0.1 * Double(i))))
        }
        await wait(until: script.revealAt)
        reveal(style: style)
    }

    private func reveal(style: TierStyle) {
        guard phase == .charge else { return }
        trembling = false
        shown = style.tier
        flash = style.ceremony == .quick ? 0.5 : 0.9
        withAnimation(.easeOut(duration: 0.45)) { flash = 0 }
        burstID += 1
        shock += 1
        SoundPlayer.shared.play(SoundEffect.reveal(style.tier))
        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) { phase = .card }
        withAnimation(.spring(response: 0.7, dampingFraction: 0.68).delay(0.08)) { flipped = true }
    }
}
