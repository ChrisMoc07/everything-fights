import Foundation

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
    public let arena: ArenaConfig
    /// Coins for each day of the weekly login streak.
    public let dailyRewards: [Int]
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

    /// What's wrong with the catalog. Empty means it's fine.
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
        if arena.leagues.isEmpty || arena.leagues.first?.min != 0 { problems.append("arena leagues must start at 0") }
        if arena.leagues.map(\.min) != arena.leagues.map(\.min).sorted() { problems.append("arena leagues out of order") }
        let total = tiers.values.map(\.discovery).reduce(0, +)
        if abs(total - 1.0) > 1e-9 { problems.append("tier discovery shares sum to \(total)") }
        return problems
    }
}
