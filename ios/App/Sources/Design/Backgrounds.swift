import SwiftUI
import EverythingFightsKit

/// Slow blurry color drifting over near-black, with a bit of grain on top.
struct AuroraBackground: View {
    var colors: [Color] = [Theme.accent, Color(hex: "#7C5CFF"), Color(hex: "#22D3EE")]
    var intensity: Double = 0.35
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Theme.background
            if #available(iOS 18.0, *) {
                MeshAurora(colors: colors, intensity: intensity)
            } else {
                blobs
            }
            Grain().opacity(0.06).blendMode(.overlay)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// Before iOS 18: big blurred circles drifting around.
    private var blobs: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { tl in
            let t = reduceMotion ? 0 : tl.date.timeIntervalSinceReferenceDate
            GeometryReader { g in
                let w = g.size.width, h = g.size.height
                ZStack {
                    ForEach(Array(colors.enumerated()), id: \.offset) { i, c in
                        let phase = Double(i) * 2.1
                        Circle()
                            .fill(c)
                            .frame(width: w * 0.9, height: w * 0.9)
                            .position(x: w * (0.5 + 0.35 * sin(t * 0.07 + phase)),
                                      y: h * (0.25 + 0.2 * cos(t * 0.05 + phase * 1.3)) + Double(i) * h * 0.18)
                            .opacity(intensity)
                    }
                }
                .blur(radius: 90)
            }
        }
    }
}

/// iOS 18: a 3×3 mesh whose inner points wander slowly, so the color flows instead of sliding.
@available(iOS 18.0, *)
private struct MeshAurora: View {
    let colors: [Color]
    let intensity: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { tl in
            let t = reduceMotion ? 0 : Float(tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000))
            let ink = Theme.background
            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0], [0.5, 0], [1, 0],
                    [0, 0.5 + 0.12 * sin(t * 0.21)], [0.5 + 0.2 * sin(t * 0.13), 0.45 + 0.2 * cos(t * 0.17)], [1, 0.5 + 0.12 * cos(t * 0.19)],
                    [0, 1], [0.5, 1], [1, 1],
                ],
                colors: [
                    pick(0), ink, pick(1),
                    ink, pick(2), ink,
                    pick(1), ink, pick(0),
                ]
            )
            .blur(radius: 30)
        }
    }

    private func pick(_ i: Int) -> Color {
        let c = colors.isEmpty ? [Theme.accent] : colors
        return c[i % c.count].opacity(intensity * 1.6)
    }
}

/// Film grain. Same pattern every time.
struct Grain: View {
    var body: some View {
        Canvas { ctx, size in
            var rng = SeededRandom("grain")
            let n = Int(size.width * size.height / 90)
            for _ in 0..<n {
                let x = rng.unit() * size.width, y = rng.unit() * size.height
                let a = 0.3 + rng.unit() * 0.7
                ctx.fill(Path(CGRect(x: x, y: y, width: 1, height: 1)), with: .color(.white.opacity(a)))
            }
        }
        .drawingGroup()
    }
}
