import SwiftUI
import EverythingFightsKit

/// One burst of sparks. Same seed, same burst.
struct ParticleBurst: View {
    let color: Color
    let count: Int
    var seed: String = "burst"
    var duration: Double = 1.1
    @State private var start = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Spark {
        let angle: Double
        let speed: Double
        let size: Double
        let life: Double
        let white: Bool
    }

    private var sparks: [Spark] {
        var rng = SeededRandom(seed)
        return (0..<count).map { _ in
            Spark(angle: rng.unit() * 2 * .pi, speed: 180 + rng.unit() * 260, size: 2 + rng.unit() * 4,
                  life: duration * (0.55 + rng.unit() * 0.45), white: rng.unit() < 0.3)
        }
    }

    var body: some View {
        if reduceMotion {
            EmptyView()
        } else {
            let sparks = self.sparks
            TimelineView(.animation) { tl in
                let t = tl.date.timeIntervalSince(start)
                Canvas { ctx, size in
                    let c = CGPoint(x: size.width / 2, y: size.height / 2)
                    ctx.addFilter(.blur(radius: 0.6))
                    for s in sparks where t < s.life {
                        let k = t / s.life
                        // fast out, slow down, a little gravity
                        let dist = s.speed * t * (1 - 0.55 * k)
                        let p = CGPoint(x: c.x + cos(s.angle) * dist, y: c.y + sin(s.angle) * dist + 140 * t * t)
                        let r = s.size * (1 - k * 0.6)
                        ctx.opacity = 1 - k
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                                 with: .color(s.white ? .white : color))
                    }
                }
            }
            .allowsHitTesting(false)
            .onAppear { start = Date() }
        }
    }
}
