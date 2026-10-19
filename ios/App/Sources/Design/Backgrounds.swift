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
            Grain().opacity(0.06).blendMode(.overlay)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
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
