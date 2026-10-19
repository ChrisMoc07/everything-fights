import Foundation

/// The tradable fighter. Every cactus is the same cactus.
public struct FighterTemplate: Sendable, Equatable, Identifiable {
    public let type: FighterType
    public let stats: BaseStats
    public let gameplayVersion: Int

    public var id: String { type.id }
    public var abilities: [AbilityID] { [.strike] + type.abilities }

    public init(type: FighterType, catalog: Catalog) {
        self.type = type
        self.stats = catalog.stats(for: type.archetype)
        self.gameplayVersion = catalog.gameplayVersion
    }
}
