import Foundation

/// The background treatment on a card. Unlocked by mastering that fighter; never affects stats.
public enum CardFinish: String, Codable, CaseIterable, Sendable {
    case standard, foil, prism, ink, gold

    /// Mastery level that unlocks it.
    public var unlockLevel: Int {
        switch self {
        case .standard: return 0
        case .foil: return 1
        case .prism: return 2
        case .ink: return 4
        case .gold: return 5
        }
    }

    public var displayName: String { rawValue.capitalized }
}

/// Particles around the card's edge. Unlocked by mastery too.
public enum CardFlare: String, Codable, CaseIterable, Sendable {
    case none, glimmer, orbit, stardust, krackle

    public var unlockLevel: Int {
        switch self {
        case .none: return 0
        case .glimmer: return 2
        case .orbit: return 3
        case .stardust: return 4
        case .krackle: return 5
        }
    }

    public var displayName: String { self == .none ? "None" : rawValue.capitalized }

    /// How many particles it draws.
    public var particles: Int {
        switch self {
        case .none: return 0
        case .glimmer: return 14
        case .orbit: return 2
        case .stardust: return 10
        case .krackle: return 7
        }
    }
}

/// What one fighter type's cards look like.
public struct CardLook: Codable, Sendable, Equatable, Hashable {
    public var finish: CardFinish
    public var flare: CardFlare

    public init(finish: CardFinish = .standard, flare: CardFlare = .none) {
        self.finish = finish
        self.flare = flare
    }

    public static let plain = CardLook()

    /// The same look with anything not yet unlocked swapped for the default.
    public func allowed(atMastery level: Int) -> CardLook {
        CardLook(finish: finish.unlockLevel <= level ? finish : .standard, flare: flare.unlockLevel <= level ? flare : .none)
    }
}

extension Progression {
    /// The look chosen for a type, limited to what its mastery has unlocked.
    public func look(for typeID: String) -> CardLook {
        (looks[typeID] ?? .plain).allowed(atMastery: masteryLevel(typeID))
    }

    /// Picks a look. Anything still locked is ignored.
    public mutating func setLook(_ look: CardLook, for typeID: String) {
        let ok = look.allowed(atMastery: masteryLevel(typeID))
        looks[typeID] = ok == .plain ? nil : ok
    }

    /// Finishes and flares a level unlocks, for the celebration.
    public static func unlocks(atMasteryLevel level: Int) -> (finishes: [CardFinish], flares: [CardFlare]) {
        (CardFinish.allCases.filter { $0.unlockLevel == level && level > 0 }, CardFlare.allCases.filter { $0.unlockLevel == level && level > 0 })
    }
}
