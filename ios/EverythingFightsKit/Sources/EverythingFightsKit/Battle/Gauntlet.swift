import Foundation

/// Climb floor by floor. One loss and the run's over. Floors get harder with bigger rival
/// teams and element counters, never with stronger fighters.
public struct GauntletRun: Codable, Sendable, Equatable {
    public let seed: String
    public private(set) var floor = 1
    public private(set) var over = false

    public init(seed: String) { self.seed = seed }

    public static func opponentSize(floor: Int) -> Int { floor >= 7 ? 3 : (floor >= 3 ? 2 : 1) }

    /// Rivals for this floor. From floor 5, their lead counters your lead's element.
    public func opponents(against team: [FighterType], catalog: Catalog) -> [FighterTemplate] {
        var rng = SeededRandom("gauntlet:\(seed):\(floor)")
        let size = Self.opponentSize(floor: floor)
        var picked: [FighterType] = []
        if floor >= 5, let lead = team.first {
            let counters = catalog.types.filter { catalog.elements.beats[$0.element.rawValue] == lead.element }
            if !counters.isEmpty { picked.append(rng.pick(counters)) }
        }
        while picked.count < size {
            let t = rng.pick(catalog.types)
            if !picked.contains(t) { picked.append(t) }
        }
        return picked.map { FighterTemplate(type: $0, catalog: catalog) }
    }

    public func battleSeed() -> UInt64 { SeededRandom.fnv1a("gauntlet-fight:\(seed):\(floor)") }

    /// Records a fight on the current floor. Returns the floor just cleared, if won.
    public mutating func record(won: Bool) -> Int? {
        guard !over else { return nil }
        if won {
            floor += 1
            return floor - 1
        }
        over = true
        return nil
    }
}
