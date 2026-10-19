import Foundation

/// Deterministic computer opponents for battles: the same seed always gives the same team.
public enum Opponents {
    public static func team(seed: String, size: Int, catalog: Catalog) -> [FighterTemplate] {
        var rng = SeededRandom("opponent:\(seed)")
        var picked: [FighterType] = []
        while picked.count < min(size, catalog.types.count) {
            let t = rng.pick(catalog.types)
            if !picked.contains(t) { picked.append(t) }
        }
        return picked.map { FighterTemplate(type: $0, catalog: catalog) }
    }
}
