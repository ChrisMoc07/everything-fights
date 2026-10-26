import Foundation

/// Rarity is for collecting. It never makes a fighter stronger.
public enum Tier: String, Codable, CaseIterable, Comparable, Sendable {
    case common, uncommon, rare, epic, legendary

    public var order: Int { Tier.allCases.firstIndex(of: self)! }

    public static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.order < rhs.order }

    public var displayName: String { rawValue.capitalized }
}

public enum Element: String, Codable, CaseIterable, Sendable {
    case nature, water, fire, metal
}

public enum Archetype: String, Codable, CaseIterable, Sendable {
    case bruiser, tank, speedster, trickster, support
}

/// The fixed move mechanics. Generated text can rename a move but can't change what it does.
public enum AbilityID: String, Codable, CaseIterable, Sendable {
    case strike, heavyHit = "heavy_hit", doubleTap = "double_tap", shield, heal, stun, burn, drain, focus, weaken
}

public struct TierInfo: Codable, Sendable, Equatable {
    public let discovery: Double
    public let glow: String?
    public let symbol: String
    public let order: Int
}

public struct FighterSet: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String
    /// Coins for owning one of every fighter in the set.
    public let reward: Int?
}

public struct BaseStats: Codable, Sendable, Equatable {
    public let hp: Int
    public let attack: Int
    public let defense: Int
    public let speed: Int

    /// The shared stat budget: hp/10 + attack + defense + speed.
    public var budget: Int { hp / 10 + attack + defense + speed }
}

public struct ElementRules: Codable, Sendable, Equatable {
    public let order: [Element]
    public let beats: [String: Element]
    public let advantage: Double

    public func multiplier(attacker: Element, defender: Element) -> Double {
        if beats[attacker.rawValue] == defender { return advantage }
        if beats[defender.rawValue] == attacker { return 1.0 / advantage }
        return 1.0
    }
}

public struct FighterType: Codable, Sendable, Equatable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let set: String
    public let tier: Tier
    public let catalogValue: Int
    public let archetype: Archetype
    public let element: Element
    public let abilities: [AbilityID]
    public let visionLabels: [String]

    public static func == (a: FighterType, b: FighterType) -> Bool { a.id == b.id }
    public func hash(into h: inout Hasher) { h.combine(id) }
}
