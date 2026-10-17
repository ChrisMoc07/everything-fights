import Foundation

/// Rarity is a collection label only. It never changes a fighter's power.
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

/// Every special move maps to one of these fixed mechanics. Generated text can rename a move,
/// but never changes what it does.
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

public enum EverythingFightsKitResources {
    public static func catalogURL() -> URL? { Bundle.module.url(forResource: "catalog", withExtension: "json") }
}

public struct Catalog: Codable, Sendable {
    public let version: Int
    public let gameplayVersion: Int
    public let tiers: [String: TierInfo]
    public let sets: [FighterSet]
    public let archetypes: [String: BaseStats]
    public let elements: ElementRules
    public let types: [FighterType]

    public enum LoadError: Error { case missingResource }

    /// The catalog bundled with the app (a copy of /catalog/catalog.json).
    public static func bundled() throws -> Catalog {
        guard let url = EverythingFightsKitResources.catalogURL() else {
            throw LoadError.missingResource
        }
        return try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url))
    }

    public func type(_ id: String) -> FighterType? { types.first { $0.id == id } }

    public func info(_ tier: Tier) -> TierInfo { tiers[tier.rawValue]! }

    public func stats(for archetype: Archetype) -> BaseStats { archetypes[archetype.rawValue]! }

    public func types(in set: String) -> [FighterType] { types.filter { $0.set == set } }

    /// The exchange market for a type at the current gameplay version, e.g. "cactus_v1".
    public func market(for type: FighterType) -> String { "\(type.id)_v\(gameplayVersion)" }

    /// Problems with the catalog, empty when valid. Run by tests and at startup in debug builds.
    public func validate() -> [String] {
        var problems: [String] = []
        let idPattern = try! NSRegularExpression(pattern: "^[a-z][a-z0-9_]{0,48}$")
        var seen = Set<String>()
        let setIDs = Set(sets.map(\.id))
        for t in types {
            let range = NSRange(t.id.startIndex..., in: t.id)
            if idPattern.firstMatch(in: t.id, range: range) == nil { problems.append("bad id \(t.id)") }
            if !seen.insert(t.id).inserted { problems.append("duplicate id \(t.id)") }
            if !setIDs.contains(t.set) { problems.append("\(t.id): unknown set \(t.set)") }
            if t.abilities.count != 2 { problems.append("\(t.id): needs exactly 2 abilities") }
            if t.abilities.contains(.strike) { problems.append("\(t.id): strike is the basic attack, not a special") }
            if t.visionLabels.isEmpty { problems.append("\(t.id): no vision labels") }
            if t.catalogValue <= 0 { problems.append("\(t.id): catalog value must be positive") }
        }
        for tier in Tier.allCases where tiers[tier.rawValue] == nil { problems.append("missing tier \(tier.rawValue)") }
        for a in Archetype.allCases {
            guard let s = archetypes[a.rawValue] else { problems.append("missing archetype \(a.rawValue)"); continue }
            if s.budget != 100 { problems.append("archetype \(a.rawValue) budget \(s.budget) != 100") }
        }
        let total = tiers.values.map(\.discovery).reduce(0, +)
        if abs(total - 1.0) > 1e-9 { problems.append("tier discovery shares sum to \(total)") }
        return problems
    }
}
