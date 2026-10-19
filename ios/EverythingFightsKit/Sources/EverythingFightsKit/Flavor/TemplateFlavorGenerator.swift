import Foundation

public struct TemplateFlavorGenerator: FlavorGenerating {
    public init() {}

    static let titles = ["Sir", "Captain", "Lady", "Professor", "Big", "Little", "Agent", "Doctor", "Baron", "Coach", "Chef", "Duke"]
    static let suffixes = ["", "", "ton", "ster", "o", "zilla", " the Bold", " the Calm", " Jr.", " Prime", " the Swift", " the Wise"]
    static let moods = [
        "%@ never backs down and never says why.",
        "%@ is calm until the snacks run out.",
        "%@ trains every morning before anyone wakes up.",
        "%@ believes every battle is a chance to show off.",
        "%@ is quiet, polite and secretly terrifying.",
        "%@ hums a little tune before every fight.",
        "%@ remembers every opponent and every grudge.",
        "%@ fights for the team and the free stickers.",
        "%@ was found on an ordinary day and became legendary.",
        "%@ thinks strategy is overrated. Usually wins anyway.",
    ]
    static let moveWords: [AbilityID: [String]] = [
        .heavyHit: ["Crusher", "Big Bonk", "Slam", "Smash", "Haymaker"],
        .doubleTap: ["Double Tap", "One-Two", "Flurry", "Twin Strike", "Quick Pair"],
        .shield: ["Guard", "Fortress", "Wall Up", "Hard Shell", "Barrier"],
        .heal: ["Patch Up", "Second Wind", "Recharge", "Deep Breath", "Refresh"],
        .stun: ["Dazzle", "Jolt", "Freeze Frame", "Bonk", "Flash"],
        .burn: ["Scorch", "Hot Take", "Ember", "Sizzle", "Blaze"],
        .drain: ["Siphon", "Leech", "Sap", "Borrow", "Absorb"],
        .focus: ["Lock In", "Wind Up", "Deep Focus", "Aim", "Ready"],
        .weaken: ["Dampen", "Sap Strength", "Rattle", "Unnerve", "Sticky Trap"],
        .strike: ["Strike"],
    ]

    public func flavor(for type: FighterType, seed: String) async throws -> Flavor {
        make(for: type, seed: seed)
    }

    public func make(for type: FighterType, seed: String) -> Flavor {
        var rng = SeededRandom("flavor:\(seed)")
        let title = rng.pick(Self.titles)
        let suffix = rng.pick(Self.suffixes)
        let base = type.name.split(separator: " ").last.map(String.init) ?? type.name
        let nickname = "\(title) \(base)\(suffix)"
        let mood = String(format: rng.pick(Self.moods), nickname)
        let moves = type.abilities.map { id -> String in
            let word = rng.pick(Self.moveWords[id] ?? ["Move"])
            return rng.unit() < 0.5 ? "\(base) \(word)" : word
        }
        return Flavor(nickname: nickname, personality: mood, abilityNames: moves, source: "template")
    }
}
