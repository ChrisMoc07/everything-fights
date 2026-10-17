import Foundation

/// What each mechanic does. Fixed in code: no model output can change these numbers.
public struct AbilitySpec: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case damage(power: Double, hits: Int)
        case shield(fraction: Double, turns: Int)      // blocks this share of incoming damage
        case heal(fraction: Double)                    // of max hp
        case stun(power: Double, chance: Double)       // damage, then a chance the target skips its next turn
        case burn(power: Double, tick: Double, turns: Int) // damage now + tick × max hp per turn
        case drain(power: Double, lifesteal: Double)
        case focus(power: Double, multiplier: Double)  // light hit now, and the next damaging move hits harder
        case weaken(power: Double, attackCut: Double, turns: Int)
    }

    public let id: AbilityID
    public let kind: Kind
    public let cooldown: Int
    public let summary: String

    public static let all: [AbilityID: AbilitySpec] = [
        .strike: .init(id: .strike, kind: .damage(power: 1.0, hits: 1), cooldown: 0, summary: "A basic attack."),
        .heavyHit: .init(id: .heavyHit, kind: .damage(power: 1.5, hits: 1), cooldown: 2, summary: "A big hit."),
        .doubleTap: .init(id: .doubleTap, kind: .damage(power: 0.7, hits: 2), cooldown: 2, summary: "Hits twice."),
        .shield: .init(id: .shield, kind: .shield(fraction: 0.6, turns: 3), cooldown: 4, summary: "Blocks 60% of incoming damage for 3 turns."),
        .heal: .init(id: .heal, kind: .heal(fraction: 0.28), cooldown: 3, summary: "Restores 28% of max HP."),
        .stun: .init(id: .stun, kind: .stun(power: 0.9, chance: 0.55), cooldown: 3, summary: "Hit; 55% chance the target loses its next turn."),
        .burn: .init(id: .burn, kind: .burn(power: 0.6, tick: 0.07, turns: 3), cooldown: 3, summary: "Hit, then 7% of the target's max HP per turn for 3 turns."),
        .drain: .init(id: .drain, kind: .drain(power: 1.1, lifesteal: 0.5), cooldown: 2, summary: "Hit and heal for half the damage dealt."),
        .focus: .init(id: .focus, kind: .focus(power: 0.6, multiplier: 1.8), cooldown: 3, summary: "Light hit; the next damaging move hits 1.8x as hard."),
        .weaken: .init(id: .weaken, kind: .weaken(power: 0.7, attackCut: 0.3, turns: 2), cooldown: 3, summary: "Hit; target's attack -30% for 2 turns."),
    ]

    public static func of(_ id: AbilityID) -> AbilitySpec { all[id]! }
}

/// The standardized, tradable fighter: identical for every unit of a type and gameplay version.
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

/// Where a personal card stands with the exchange.
public enum ClaimStatus: Codable, Sendable, Equatable {
    case local                 // made on the phone, not sent yet
    case pending               // queued to send
    case claimed               // the server issued a tradable unit
    case rejected(reason: String)
}

/// The keepsake: the player's own photo and generated personality. Never traded; only the
/// standardized unit it earned can be bought or sold.
public struct PersonalCard: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let typeID: String
    public var nickname: String
    public var personality: String
    public var abilityNames: [String]
    public var photoFilename: String?
    public let discoveredAt: Date
    public var city: String?
    public var claim: ClaimStatus
    public var flavorSource: String // "model" or "template"

    public init(id: UUID = UUID(), typeID: String, flavor: Flavor, photoFilename: String?, discoveredAt: Date = Date(), city: String? = nil) {
        self.id = id
        self.typeID = typeID
        self.nickname = flavor.nickname
        self.personality = flavor.personality
        self.abilityNames = flavor.abilityNames
        self.photoFilename = photoFilename
        self.discoveredAt = discoveredAt
        self.city = city
        self.claim = .local
        self.flavorSource = flavor.source
    }
}
