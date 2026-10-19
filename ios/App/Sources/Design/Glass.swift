import SwiftUI
import EverythingFightsKit

/// Frosted glass panel. Real Liquid Glass on iOS 26, a close fake before that.
struct GlassPanel: ViewModifier {
    var cornerRadius: CGFloat = 22
    var tint: Color = .white

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                .overlay(shape.strokeBorder(tint.opacity(0.12), lineWidth: 0.5))
        } else {
            fallback(content, shape)
        }
        #else
        fallback(content, shape)
        #endif
    }

    private func fallback(_ content: Content, _ shape: RoundedRectangle) -> some View {
        content
            .background(.ultraThinMaterial, in: shape)
            .background(Theme.card.opacity(0.55), in: shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0.04)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
            )
            .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 22, tint: Color = .white) -> some View {
        modifier(GlassPanel(cornerRadius: cornerRadius, tint: tint))
    }
}
