import SwiftUI
import EverythingFightsKit

/// The cheap CPU foil layered over the shader one: rainbow bands and glare that follow tilt.
struct HoloFoil: View {
    let strength: Double
    let tiltX: Double
    let tiltY: Double

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                if strength > 0 {
                    // rainbow bands that slide as the card tilts
                    LinearGradient(
                        colors: [.clear, Color(hue: 0.95, saturation: 0.6, brightness: 1), Color(hue: 0.13, saturation: 0.6, brightness: 1),
                                 Color(hue: 0.33, saturation: 0.5, brightness: 1), Color(hue: 0.55, saturation: 0.6, brightness: 1),
                                 Color(hue: 0.75, saturation: 0.5, brightness: 1), .clear],
                        startPoint: UnitPoint(x: -0.6 + tiltX * 0.6, y: 0),
                        endPoint: UnitPoint(x: 1.6 + tiltX * 0.6, y: 1)
                    )
                    .blendMode(.colorDodge)
                    .opacity(0.18 + 0.32 * strength)

                    // fine diagonal sheen lines, like printed foil
                    Canvas { ctx, size in
                        let step: CGFloat = 6
                        var x: CGFloat = -size.height
                        while x < size.width {
                            var p = Path()
                            p.move(to: CGPoint(x: x, y: size.height))
                            p.addLine(to: CGPoint(x: x + size.height, y: 0))
                            ctx.stroke(p, with: .color(.white.opacity(0.05 + 0.06 * strength)), lineWidth: 1)
                            x += step
                        }
                    }
                    .blendMode(.overlay)
                }
                // glare: a soft white spot opposite the tilt
                RadialGradient(colors: [.white.opacity(0.10 + 0.25 * max(strength, 0.3)), .clear],
                               center: UnitPoint(x: 0.5 - tiltX * 0.45, y: 0.35 - tiltY * 0.45),
                               startRadius: 0, endRadius: max(w, h) * 0.7)
                    .blendMode(.screen)
            }
            .allowsHitTesting(false)
        }
    }
}

/// How far the card holding this view is tilted, -1...1 each way. Zero when it isn't.
private struct CardTiltKey: EnvironmentKey {
    static let defaultValue = CGPoint.zero
}

extension EnvironmentValues {
    var cardTilt: CGPoint {
        get { self[CardTiltKey.self] }
        set { self[CardTiltKey.self] = newValue }
    }
}

/// Tilts a card in 3D with the phone, or your finger.
struct TiltCard<Content: View>: View {
    let foil: Double
    @ViewBuilder var content: () -> Content
    @Environment(TiltSensor.self) private var sensor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGSize = .zero

    var body: some View {
        let dx = reduceMotion ? 0 : max(-1, min(1, sensor.x + drag.width / 120))
        let dy = reduceMotion ? 0 : max(-1, min(1, sensor.y + drag.height / 120))
        let maxDeg = Style.maxTiltDegrees
        content()
            .environment(\.cardTilt, CGPoint(x: dx, y: dy))
            .holoShader(strength: foil, tilt: CGPoint(x: dx, y: dy))
            .overlay(HoloFoil(strength: foil * 0.6, tiltX: dx, tiltY: dy).clipShape(RoundedRectangle(cornerRadius: 26)))
            .rotation3DEffect(.degrees(dy * maxDeg), axis: (x: -1, y: 0, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(dx * maxDeg), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.8), value: dx)
            .animation(.interactiveSpring(response: 0.25, dampingFraction: 0.8), value: dy)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag = $0.translation }
                    .onEnded { _ in withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { drag = .zero } }
            )
            .onAppear { sensor.start() }
            .onDisappear { sensor.stop() }
    }
}
