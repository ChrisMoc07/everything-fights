import SwiftUI
import EverythingFightsKit

/// Pick a card up: drag to spin it, tilt to move the foil, double-tap to flip it over.
struct CardInspectView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(TiltSensor.self) private var sensor
    let card: PersonalCard

    @State private var angle: Double = 0       // degrees around Y
    @State private var dragStart: Double?
    @State private var lift: CGSize = .zero    // small x-axis tilt from the drag
    @State private var showingBack = false
    @State private var shock = 0

    var body: some View {
        let type = model.catalog.type(card.typeID)!
        let style = Style.tier(type.tier, catalog: model.catalog)
        let tint = Color(style.color)
        let normalized = ((angle.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        let back = normalized > 90 && normalized < 270
        let tilt = CGPoint(x: reduceMotion ? 0 : max(-1, min(1, sensor.x + sin(angle * .pi / 180))),
                           y: reduceMotion ? 0 : max(-1, min(1, sensor.y + lift.height / 160)))
        ZStack {
            AuroraBackground(colors: [tint, Theme.accentAlt.opacity(0.6), tint.opacity(0.5)], intensity: 0.3)
            VStack(spacing: 22) {
                HStack {
                    TierBadge(tier: type.tier, catalog: model.catalog)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .black)).frame(width: 40, height: 40)
                    }
                    .buttonStyle(GlassCapsuleStyle())
                    .frame(width: 56)
                }
                Spacer(minLength: 0)
                ZStack {
                    FighterCardView(card: card, type: type, photo: model.photos.load(card.photoFilename), catalog: model.catalog,
                                    cardFrame: model.progress.frame)
                        .cardLook(model.look(for: type), color: Theme.elementColor(type.element))
                        .holoShader(strength: min(1, style.foil + model.look(for: type).finish.foilBoost), tilt: tilt)
                        .overlay(HoloFoil(strength: style.foil * 0.5, tiltX: tilt.x, tiltY: tilt.y).clipShape(RoundedRectangle(cornerRadius: 26)))
                        .opacity(back ? 0 : 1)
                    CardBackView(type: type, card: card, catalog: model.catalog, frame: model.progress.frame)
                        .holoShader(strength: max(0.25, style.foil), tilt: tilt)
                        .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
                        .opacity(back ? 1 : 0)
                }
                .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
                .rotation3DEffect(.degrees(-lift.height / 12), axis: (x: 1, y: 0, z: 0), perspective: 0.45)
                .underglow(tint, radius: max(style.glowRadius, 14), opacity: max(style.glowOpacity, 0.4), period: style.breathPeriod)
                .shockwave(trigger: shock, origin: .center, amplitude: 10)
                .gesture(spin)
                .onTapGesture(count: 2) { flip() }
                .onChange(of: back) { _, isBack in
                    showingBack = isBack
                    Haptics.shared.tap(0.35)
                    SoundPlayer.shared.play(.toggle, volume: 0.6)
                }
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("\(card.nickname), \(type.name) card. Double-tap to flip.")
                Spacer(minLength: 0)
                Text(showingBack ? "Double-tap to flip back" : "Drag to spin · double-tap to flip")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(20)
        }
        .onAppear { sensor.start() }
        .onDisappear { sensor.stop() }
    }

    private var spin: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                if dragStart == nil { dragStart = angle }
                angle = (dragStart ?? 0) + Double(v.translation.width) * 0.6
                lift = v.translation
            }
            .onEnded { v in
                // keep spinning with the flick, then land face up or face down
                let fling = Double(v.predictedEndTranslation.width - v.translation.width) * 0.6
                let target = ((angle + fling) / 180).rounded() * 180
                dragStart = nil
                withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.6, dampingFraction: 0.72)) {
                    angle = target
                    lift = .zero
                }
                if abs(fling) > 200 { shock += 1 }
            }
    }

    private func flip() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.55, dampingFraction: 0.7)) {
            angle = ((angle / 180).rounded() + 1) * 180
        }
    }
}
