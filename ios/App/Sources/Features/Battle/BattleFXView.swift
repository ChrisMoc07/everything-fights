import SwiftUI
import EverythingFightsKit

/// Draws one battle effect over a fighter (slash, embers, shield bubble...). Just a Canvas on a
/// timeline; it disappears when it's done.
struct BattleFXView: View {
    let fx: BattleFX
    let seed: String
    /// 1 if the attacker is on the left, -1 if on the right.
    var direction: CGFloat = 1
    @State private var start = Date()

    private struct Mote {
        let a: Double, b: Double, c: Double, d: Double
    }

    private var motes: [Mote] {
        var rng = SeededRandom(seed)
        return (0..<max(fx.count, 1)).map { _ in Mote(a: rng.unit(), b: rng.unit(), c: rng.unit(), d: rng.unit()) }
    }

    var body: some View {
        let motes = self.motes
        let color = Color(fx.color)
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSince(start)
            let k = min(1, t / fx.duration)
            Canvas { ctx, size in
                guard k < 1 else { return }
                let c = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = min(size.width, size.height) / 2
                ctx.addFilter(.shadow(color: color.opacity(0.9), radius: 6))
                ctx.blendMode = .plusLighter
                draw(&ctx, c: c, r: r, k: k, t: t, motes: motes, color: color)
            }
        }
        .allowsHitTesting(false)
        .onAppear { start = Date() }
    }

    private func draw(_ ctx: inout GraphicsContext, c: CGPoint, r: CGFloat, k: Double, t: Double, motes: [Mote], color: Color) {
        let fade = 1 - k
        switch fx.shape {
        case .slash:
            // quick diagonal streaks that grow, then fade
            for (i, m) in motes.prefix(3).enumerated() {
                let off = CGFloat(i - 1) * 16 + CGFloat(m.a - 0.5) * 8
                let grow = min(1, k * 3)
                let from = CGPoint(x: c.x - r * 0.8 * direction, y: c.y - r * 0.7 + off)
                let to = CGPoint(x: from.x + (r * 1.6 * direction) * grow, y: from.y + r * 1.4 * grow)
                var p = Path(); p.move(to: from); p.addLine(to: to)
                ctx.opacity = fade
                ctx.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: 5 * fade + 1, lineCap: .round))
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 10 * fade + 2, lineCap: .round))
            }
        case .impact:
            let ring = r * (0.3 + 0.9 * k)
            ctx.opacity = fade
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - ring, y: c.y - ring, width: ring * 2, height: ring * 2)),
                       with: .color(color), lineWidth: 6 * fade + 1)
            for m in motes {
                let ang = m.a * 2 * .pi
                let dist = r * (0.2 + (0.9 + m.b * 0.5) * k)
                let p = CGPoint(x: c.x + cos(ang) * dist, y: c.y + sin(ang) * dist)
                let s = (2 + m.c * 4) * fade
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - s, y: p.y - s, width: s * 2, height: s * 2)), with: .color(m.d < 0.3 ? .white : color))
            }
        case .embers:
            for m in motes {
                let life = 0.5 + m.a * 0.5
                let kk = min(1, k / life)
                guard kk < 1 else { continue }
                let x = c.x + CGFloat(m.b - 0.5) * r * 1.4 + sin(t * 8 + m.c * 6) * 6
                let y = c.y + r * 0.6 - CGFloat(kk) * r * 1.5
                let s = (1.5 + m.d * 3) * (1 - kk)
                ctx.opacity = 1 - kk
                ctx.fill(Path(ellipseIn: CGRect(x: x - s, y: y - s, width: s * 2, height: s * 2)), with: .color(m.d < 0.4 ? Color(hex: "#FFE14D") : color))
            }
        case .bubble:
            let grow = min(1, k * 4)
            let rr = r * 0.95 * (0.7 + 0.3 * grow)
            let rect = CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)
            ctx.opacity = fade * 0.9
            ctx.fill(Path(ellipseIn: rect), with: .radialGradient(Gradient(colors: [.clear, color.opacity(0.35)]), center: c, startRadius: 0, endRadius: rr))
            ctx.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: 2.5)
            // a hex shimmer sweeping over the dome
            let sweep = CGFloat(k) * rr * 2 - rr
            var band = Path(); band.move(to: CGPoint(x: c.x + sweep, y: c.y - rr)); band.addLine(to: CGPoint(x: c.x + sweep - rr * 0.4, y: c.y + rr))
            ctx.stroke(band, with: .color(.white.opacity(0.6)), lineWidth: 3)
        case .leaves:
            for m in motes {
                let x = c.x + CGFloat(m.a - 0.5) * r * 1.5 + sin(t * 3 + m.b * 6) * 8
                let y = c.y + r * 0.7 - CGFloat(k) * r * (1.2 + m.c * 0.6)
                var leaf = Path(ellipseIn: CGRect(x: -4, y: -2, width: 8, height: 4))
                leaf = leaf.applying(CGAffineTransform(rotationAngle: t * 4 + m.d * 6).concatenating(CGAffineTransform(translationX: x, y: y)))
                ctx.opacity = fade
                ctx.fill(leaf, with: .color(m.d < 0.3 ? .white : color))
            }
        case .bolts:
            for (i, m) in motes.enumerated() {
                let ang = Double(i) / Double(motes.count) * 2 * .pi + t * 5
                let center = CGPoint(x: c.x + cos(ang) * r * 0.55, y: c.y - r * 0.55 + sin(ang) * r * 0.18)
                var p = Path()
                p.move(to: CGPoint(x: center.x - 5, y: center.y - 8))
                p.addLine(to: CGPoint(x: center.x + 2, y: center.y - 1))
                p.addLine(to: CGPoint(x: center.x - 2, y: center.y + 1))
                p.addLine(to: CGPoint(x: center.x + 5, y: center.y + 8 + m.a * 3))
                ctx.opacity = fade
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
        case .beam:
            // motes stream in from the opponent's side to the caster
            for m in motes {
                let kk = (k * 1.4 + m.a * 0.6).truncatingRemainder(dividingBy: 1)
                let x = c.x + direction * -1 * (1 - CGFloat(kk)) * r * 1.8
                let y = c.y + sin(kk * .pi * 2 + m.b * 6) * 10
                let s = 2 + m.c * 3
                ctx.opacity = fade
                ctx.fill(Path(ellipseIn: CGRect(x: x - s, y: y - s, width: s * 2, height: s * 2)), with: .color(color))
            }
        case .aura:
            for i in 0..<3 {
                let kk = (k * 1.5 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                let rr = r * (0.55 + 0.5 * kk)
                ctx.opacity = (1 - kk) * fade
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)), with: .color(color), lineWidth: 3)
            }
        case .downArrows:
            for (i, m) in motes.enumerated() {
                let x = c.x + CGFloat(i - motes.count / 2) * 18
                let y = c.y - r * 0.6 + CGFloat((k * 1.2 + m.a * 0.3).truncatingRemainder(dividingBy: 1)) * r * 1.2
                var p = Path()
                p.move(to: CGPoint(x: x - 6, y: y - 4)); p.addLine(to: CGPoint(x: x, y: y + 3)); p.addLine(to: CGPoint(x: x + 6, y: y - 4))
                ctx.opacity = fade
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        case .dust:
            for m in motes {
                let ang = Double.pi + m.a * Double.pi // spread along the floor
                let dist = r * (0.3 + 0.9 * k) * (0.5 + m.b)
                let x = c.x + cos(ang) * dist * 1.4
                let y = c.y + r * 0.6 - abs(sin(ang)) * dist * 0.3
                let s = (4 + m.c * 7) * (0.6 + k)
                ctx.opacity = fade * 0.6
                ctx.fill(Path(ellipseIn: CGRect(x: x - s, y: y - s, width: s * 2, height: s * 2)), with: .color(color))
            }
        case .whoosh:
            for (i, m) in motes.enumerated() {
                let y = c.y - r * 0.4 + CGFloat(i) * r * 0.2
                let x = c.x - direction * CGFloat(k) * r * 1.4
                let len = r * (0.6 + m.a * 0.5)
                var p = Path(); p.move(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + direction * len, y: y))
                ctx.opacity = fade * 0.7
                ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
    }
}
