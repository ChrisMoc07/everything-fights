import SwiftUI
import EverythingFightsKit


/// A soft pool of colored light under a view that slowly breathes. (Rule 2 in docs/design.md.)
struct Underglow: ViewModifier {
    let color: Color
    let radius: Double
    let opacity: Double
    let period: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breath = false

    func body(content: Content) -> some View {
        content.background {
            if radius > 0 {
                RoundedRectangle(cornerRadius: 24)
                    .fill(color)
                    .blur(radius: radius)
                    .opacity(opacity * (breath ? 1 : 0.55))
                    .scaleEffect(breath ? 1.04 : 0.96)
                    .offset(y: radius * 0.35)
                    .allowsHitTesting(false)
                    .onAppear {
                        guard !reduceMotion else { breath = true; return }
                        withAnimation(.easeInOut(duration: period / 2).repeatForever(autoreverses: true)) { breath = true }
                    }
            }
        }
    }
}

extension View {
    func underglow(_ color: Color, radius: Double, opacity: Double = 0.6, period: Double = 2.4) -> some View {
        modifier(Underglow(color: color, radius: radius, opacity: opacity, period: period))
    }

    /// Underglow sized by rarity, from the kit's tier style.
    func underglow(tier: Tier, catalog: Catalog) -> some View {
        let s = Style.tier(tier, catalog: catalog)
        return modifier(Underglow(color: Color(s.color), radius: s.glowRadius, opacity: s.glowOpacity, period: s.breathPeriod))
    }
}
