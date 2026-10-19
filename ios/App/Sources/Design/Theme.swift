import SwiftUI
import EverythingFightsKit

extension Color {
    /// A design-system color from the kit.
    init(_ rgb: RGB) {
        self = Color(red: rgb.r, green: rgb.g, blue: rgb.b)
    }

    /// "#RRGGBB" to a Color. Bad input gives the common grey.
    init(hex: String?) {
        self = Color(RGB(hex: hex) ?? Style.commonColor)
    }
}

/// The kit's design tokens as SwiftUI colors and fonts.
enum Theme {
    static let background = Color(Style.ink)
    static let card = Color(Style.surface)
    static let cardRaised = Color(Style.surfaceRaised)
    static let stroke = Color(Style.stroke)
    static let text = Color(Style.textPrimary)
    static let textSecondary = Color(Style.textSecondary)
    static let accent = Color(Style.accent)
    static let accentAlt = Color(Style.accentAlt)
    static let positive = Color(Style.positive)
    static let negative = Color(Style.negative)

    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accentAlt], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func tierColor(_ tier: Tier, _ catalog: Catalog) -> Color { Color(Style.color(tier, catalog: catalog)) }

    static func elementSymbol(_ e: Element) -> String { ElementStyle.symbol(e) }

    static func elementColor(_ e: Element) -> Color { Color(ElementStyle.gradient(e).0) }

    static func elementGradient(_ e: Element) -> LinearGradient {
        let (light, deep) = ElementStyle.gradient(e)
        return LinearGradient(colors: [Color(light), Color(deep)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func frameGradient(_ f: CardFrame) -> AngularGradient {
        let colors = f.colors.map { Color($0) }
        return AngularGradient(colors: colors + [colors[0]], center: .center)
    }

    static func archetypeSymbol(_ a: Archetype) -> String {
        switch a {
        case .bruiser: return "figure.boxing"
        case .tank: return "shield.lefthalf.filled"
        case .speedster: return "hare.fill"
        case .trickster: return "wand.and.stars"
        case .support: return "cross.case.fill"
        }
    }

    /// Big rounded display type.
    static func display(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy, design: .rounded) }
}
