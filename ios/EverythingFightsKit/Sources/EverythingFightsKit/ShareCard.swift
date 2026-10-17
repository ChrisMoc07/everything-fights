import Foundation

/// The words and numbers on a shareable card. The app draws it; this decides what goes on it.
/// Never includes account ids, tokens, or precise location.
public struct ShareCardContent: Sendable, Equatable {
    public let title: String
    public let subtitle: String
    public let tierLabel: String
    public let tierGlow: String?
    public let stats: [(label: String, value: Int)]
    public let moves: [String]
    public let personality: String
    public let footer: String

    public static func == (a: ShareCardContent, b: ShareCardContent) -> Bool {
        a.title == b.title && a.subtitle == b.subtitle && a.tierLabel == b.tierLabel && a.tierGlow == b.tierGlow
            && a.stats.map(\.label) == b.stats.map(\.label) && a.stats.map(\.value) == b.stats.map(\.value)
            && a.moves == b.moves && a.personality == b.personality && a.footer == b.footer
    }

    public init(card: PersonalCard, catalog: Catalog, showCity: Bool) {
        let type = catalog.type(card.typeID)!
        let t = FighterTemplate(type: type, catalog: catalog)
        title = card.nickname
        var sub = "\(type.name) · \(type.element.rawValue.capitalized) · \(type.archetype.rawValue.capitalized)"
        if showCity, let city = card.city, !city.isEmpty { sub += " · found in \(city)" }
        subtitle = sub
        tierLabel = type.tier.displayName
        tierGlow = catalog.info(type.tier).glow
        stats = [("HP", t.stats.hp), ("ATK", t.stats.attack), ("DEF", t.stats.defense), ("SPD", t.stats.speed)]
        moves = card.abilityNames
        personality = card.personality
        footer = "Everything Fights"
    }
}
