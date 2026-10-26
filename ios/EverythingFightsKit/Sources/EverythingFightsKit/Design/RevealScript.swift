import Foundation

/// The build-up before a card shows. The orb starts grey and climbs through the rarity colors
/// to the real one, each step a little faster than the last. Sometimes it hangs on the tier
/// below for a beat before the last jump (a fake-out), and sometimes a common one pulses toward
/// green and falls back. The result is decided before any of this plays; it's only theater.
public struct RevealScript: Sendable, Equatable {
    public struct Step: Sendable, Equatable {
        public let tier: Tier
        /// Seconds from the start.
        public let at: Double
        /// A beat that pretends: a hang before the last jump, or a pulse that falls back.
        public let fakeOut: Bool
    }

    public let steps: [Step]
    /// When the card itself appears.
    public let revealAt: Double

    /// How often each fake-out happens.
    public static let hangChance = 0.35
    public static let teaseChance = 0.25

    public var finalTier: Tier { steps.last?.tier ?? .common }

    public static func make(final: Tier, charge: Double, seed: String, reduceMotion: Bool = false) -> RevealScript {
        if reduceMotion { return RevealScript(steps: [Step(tier: final, at: 0, fakeOut: false)], revealAt: 0.2) }
        var rng = SeededRandom("reveal-\(seed)")
        var steps = [Step(tier: .common, at: 0, fakeOut: false)]
        let climb = Tier.allCases.filter { $0 > .common && $0 <= final }

        if climb.isEmpty {
            // a common: maybe a little tease toward uncommon that doesn't stick
            if rng.unit() < teaseChance {
                steps.append(Step(tier: .uncommon, at: charge * 0.55, fakeOut: true))
                steps.append(Step(tier: .common, at: charge * 0.75, fakeOut: true))
            }
            return RevealScript(steps: steps, revealAt: charge)
        }

        // gaps shrink as it climbs: weights n, n-1, ... 1
        let n = climb.count
        let hang = final >= .rare && rng.unit() < hangChance
        let budget = charge * (hang ? 0.7 : 0.9)
        let weights = (0..<n).map { Double(n - $0) }
        let total = weights.reduce(0, +)
        var t = 0.0
        for (i, tier) in climb.enumerated() {
            t += budget * weights[i] / total * 0.85
            // the hang: the last jump comes late, after the orb has nearly settled
            let isLast = i == n - 1
            let at = isLast && hang ? charge * 0.92 : t
            steps.append(Step(tier: tier, at: at, fakeOut: isLast && hang))
        }
        return RevealScript(steps: steps, revealAt: charge)
    }

    /// The tier showing at a moment.
    public func tier(at time: Double) -> Tier {
        steps.last { $0.at <= time }?.tier ?? .common
    }
}
