import SwiftUI
import EverythingFightsKit

/// The big glowing button. Squishes when you press it.
struct GlowButtonStyle: ButtonStyle {
    var colors: [Color] = [Theme.accent, Theme.accentAlt]
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.headline, design: .rounded).weight(.heavy))
            .foregroundStyle(.white)
            .padding(.vertical, 16)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity)
            .background(
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
            )
            .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
            .shadow(color: (colors.first ?? Theme.accent).opacity(isEnabled ? 0.55 : 0), radius: configuration.isPressed ? 8 : 18, y: 6)
            .scaleEffect(configuration.isPressed ? Style.pressScale : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.spring(response: Style.springResponse, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// The quieter glass button.
struct GlassCapsuleStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        glass(configuration.label
            .font(.system(.subheadline, design: .rounded).weight(.bold))
            .foregroundStyle(Theme.text)
            .padding(.vertical, 14)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity))
            .scaleEffect(configuration.isPressed ? Style.pressScale : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.spring(response: Style.springResponse, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

extension GlassCapsuleStyle {
    /// Real Liquid Glass that reacts to touch on iOS 26; frosted material before that.
    @ViewBuilder func glass(_ v: some View) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            v.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            v.background(.ultraThinMaterial, in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
        }
        #else
        v.background(.ultraThinMaterial, in: Capsule()).overlay(Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 1))
        #endif
    }
}

/// For tappable cards: a little squish.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? 0.04 : 0)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
