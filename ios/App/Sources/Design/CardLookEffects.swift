import SwiftUI
import EverythingFightsKit

// Mastery cosmetics drawn on top of a card: finishes change its surface, flares move around
// its edge. Looks only. Rule 12 in docs/design.md.

extension CardFinish {
    /// How much foil the finish adds on top of the tier's own.
    var foilBoost: Double {
        switch self {
        case .standard, .ink: return 0
        case .foil: return 0.6
        case .prism: return 0.4
        case .gold: return 0.3
        }
    }
}

/// The finish's surface treatment.
struct CardFinishLayer: ViewModifier {
    let finish: CardFinish
    var cornerRadius: CGFloat = 26

    private let gold = Color(hex: "#E8B923")

    func body(content: Content) -> some View {
        switch finish {
        case .standard, .foil:
            content
        case .ink:
            content
                .grayscale(1)
                .contrast(1.15)
                .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.white.opacity(0.5), lineWidth: 1.5))
        case .gold:
            content
                .overlay(
                    LinearGradient(colors: [gold.opacity(0.35), .clear, gold.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .blendMode(.overlay)
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .allowsHitTesting(false)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [gold, .white, gold], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2.5)
                )
        case .prism:
            content.overlay(PrismBlocks().clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)).allowsHitTesting(false))
        }
    }
}

/// Little rainbow diamonds, like a prism foil print.
private struct PrismBlocks: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 22
            var row = 0
            var y: CGFloat = 0
            while y < size.height + step {
                var x: CGFloat = row % 2 == 0 ? 0 : step / 2
                while x < size.width + step {
                    let hue = Double((x + y) / (size.width + size.height))
                    var d = Path()
                    d.move(to: CGPoint(x: x, y: y - step / 2))
                    d.addLine(to: CGPoint(x: x + step / 2, y: y))
                    d.addLine(to: CGPoint(x: x, y: y + step / 2))
                    d.addLine(to: CGPoint(x: x - step / 2, y: y))
                    d.closeSubpath()
                    ctx.fill(d, with: .color(Color(hue: hue, saturation: 0.7, brightness: 1).opacity(0.16)))
                    x += step
                }
                y += step / 2
                row += 1
            }
        }
        .blendMode(.colorDodge)
    }
}

/// Particles moving around the card's edge.
struct CardFlareLayer: View {
    let flare: CardFlare
    let color: Color
    var cornerRadius: CGFloat = 26
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if flare == .none || reduceMotion {
            EmptyView()
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                Canvas { ctx, size in
                    let rect = CGRect(origin: .zero, size: size).insetBy(dx: -6, dy: -6)
                    var rng = SeededRandom("flare-\(flare.rawValue)")
                    for i in 0..<flare.particles {
                        let base = Double(i) / Double(flare.particles)
                        draw(i, base: base, t: t, rect: rect, rng: &rng, ctx: &ctx)
                    }
                }
            }
            .allowsHitTesting(false)
            .padding(-10)
        }
    }

    private func draw(_ i: Int, base: Double, t: Double, rect: CGRect, rng: inout SeededRandom, ctx: inout GraphicsContext) {
        let jitter = rng.unit()
        switch flare {
        case .none:
            return
        case .glimmer:
            // sparks that blink in and out at fixed spots
            let p = point(on: rect, at: base + jitter * 0.05)
            let blink = max(0, sin(t * (2 + jitter * 2) + jitter * 10))
            let r = 1.5 + 2.5 * blink
            ctx.opacity = blink
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(.white))
        case .orbit:
            // two bright dots chasing each other with a comet trail
            for k in 0..<8 {
                let u = base + t * 0.12 - Double(k) * 0.006
                let p = point(on: rect, at: u)
                let r = 3.5 - Double(k) * 0.35
                ctx.opacity = 1 - Double(k) / 8
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(k == 0 ? .white : color))
            }
        case .stardust:
            // four-point stars drifting along the edge
            let p = point(on: rect, at: base + t * 0.04)
            let s = 4 + 3 * sin(t * 2 + jitter * 6)
            ctx.opacity = 0.9
            var star = Path()
            star.move(to: CGPoint(x: p.x, y: p.y - s))
            star.addLine(to: CGPoint(x: p.x + s * 0.3, y: p.y))
            star.addLine(to: CGPoint(x: p.x, y: p.y + s))
            star.addLine(to: CGPoint(x: p.x - s * 0.3, y: p.y))
            star.closeSubpath()
            star.move(to: CGPoint(x: p.x - s, y: p.y))
            star.addLine(to: CGPoint(x: p.x, y: p.y - s * 0.3))
            star.addLine(to: CGPoint(x: p.x + s, y: p.y))
            star.addLine(to: CGPoint(x: p.x, y: p.y + s * 0.3))
            star.closeSubpath()
            ctx.fill(star, with: .color(color))
        case .krackle:
            // big soft dots that swell and shrink, comic-book energy
            let p = point(on: rect, at: base + t * 0.02)
            let r = 4 + 6 * abs(sin(t * 1.5 + jitter * 5))
            ctx.opacity = 0.85
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(color))
            ctx.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(.white.opacity(0.7)), lineWidth: 1)
        }
    }

    /// A point on the rectangle's outline, `u` turns around it (wraps).
    private func point(on r: CGRect, at u: Double) -> CGPoint {
        let w = r.width, h = r.height
        var d = (u - floor(u)) * 2 * (w + h)
        if d < w { return CGPoint(x: r.minX + d, y: r.minY) }
        d -= w
        if d < h { return CGPoint(x: r.maxX, y: r.minY + d) }
        d -= h
        if d < w { return CGPoint(x: r.maxX - d, y: r.maxY) }
        d -= w
        return CGPoint(x: r.minX, y: r.maxY - d)
    }
}

extension View {
    /// Finish on the card, flare around it.
    func cardLook(_ look: CardLook, color: Color) -> some View {
        modifier(CardFinishLayer(finish: look.finish))
            .overlay(CardFlareLayer(flare: look.flare, color: color))
    }
}
