import SwiftUI
import EverythingFightsKit

/// The back of a card: pattern, logo, collector number and when you found it.
struct CardBackView: View {
    let type: FighterType
    let card: PersonalCard
    let catalog: Catalog
    let frame: CardFrame

    var body: some View {
        let number = (catalog.types.firstIndex { $0.id == type.id } ?? 0) + 1
        let tint = Theme.tierColor(type.tier, catalog)
        ZStack {
            RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.card)
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(RadialGradient(colors: [Theme.elementColor(type.element).opacity(0.35), .clear], center: .center, startRadius: 10, endRadius: 260))
            Canvas { ctx, size in
                // woven diamond lattice
                let step: CGFloat = 22
                var y: CGFloat = -step
                var row = 0
                while y < size.height + step {
                    var x: CGFloat = row.isMultiple(of: 2) ? 0 : step / 2
                    while x < size.width + step {
                        var d = Path()
                        d.move(to: CGPoint(x: x, y: y - 5)); d.addLine(to: CGPoint(x: x + 5, y: y))
                        d.addLine(to: CGPoint(x: x, y: y + 5)); d.addLine(to: CGPoint(x: x - 5, y: y)); d.closeSubpath()
                        ctx.stroke(d, with: .color(.white.opacity(0.07)), lineWidth: 1)
                        x += step
                    }
                    y += step / 2
                    row += 1
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            VStack(spacing: 14) {
                Text("#\(String(format: "%02d", number)) / \(catalog.types.count)")
                    .font(.system(size: 12, weight: .heavy, design: .rounded).monospacedDigit())
                    .tracking(2)
                    .foregroundStyle(Theme.textSecondary)
                ZStack {
                    Circle().fill(Theme.elementGradient(type.element)).frame(width: 120, height: 120)
                        .shadow(color: Theme.elementColor(type.element).opacity(0.7), radius: 24)
                    Circle().strokeBorder(Theme.frameGradient(frame), lineWidth: 4).frame(width: 136, height: 136)
                    Image(systemName: "bolt.fill").font(.system(size: 56, weight: .black)).foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
                }
                VStack(spacing: 2) {
                    Text("EVERYTHING").font(Theme.display(26)).tracking(4)
                    Text("FIGHTS").font(Theme.display(26)).tracking(10).foregroundStyle(Theme.accentGradient)
                }
                Rectangle().fill(tint.opacity(0.6)).frame(width: 60, height: 2)
                VStack(spacing: 4) {
                    Text(type.name.uppercased()).font(.system(size: 13, weight: .heavy, design: .rounded)).tracking(2)
                    Text("Found \(card.discoveredAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(Theme.textSecondary)
                    Text(catalog.sets.first { $0.id == type.set }?.name ?? type.set)
                        .font(.caption2.weight(.bold)).foregroundStyle(tint)
                }
            }
            .padding(20)
        }
        .frame(minHeight: 520)
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Theme.frameGradient(frame), lineWidth: 3))
        .foregroundStyle(Theme.text)
    }
}
