import Foundation

public struct RatingChange: Codable, Sendable, Equatable {
    public let before: Int
    public let after: Int
    public let delta: Int?
}

public struct ArenaFight: Codable, Sendable, Equatable, Identifiable {
    public let battleId: Int
    public let opponent: String
    public let seed: String
    public let attackerTeam: [String]
    public let defenderTeam: [String]
    public let result: String          // "win" | "loss" | "draw", from the viewer's side
    public let rounds: Int
    public let eventsHash: String
    public let rating: RatingChange
    public let opponentRating: RatingChange
    public let fightsLeftToday: Int?
    public let role: String?           // "attack" | "defense" in history
    public let at: String?

    public var id: Int { battleId }
    public var won: Bool { result == "win" }
    public var isDefense: Bool { role == "defense" }
}

public struct ArenaOpponent: Codable, Sendable, Equatable, Identifiable {
    public let playerId: String
    public let rating: Int
    public let league: String
    public let team: [String]
    public let wins: Int
    public let losses: Int
    public let onWin: Int
    public let onLoss: Int

    public var id: String { playerId }
}

public struct ArenaOpponents: Codable, Sendable, Equatable {
    public let opponents: [ArenaOpponent]
}

public struct ArenaProfile: Codable, Sendable, Equatable {
    public let playerId: String
    public let rating: Int
    public let league: String
    public let rank: Int?
    public let wins: Int
    public let losses: Int
    public let draws: Int
    public let defense: [String]
    public let defenseValid: Bool
    public let fightsLeftToday: Int
    public let recent: [ArenaFight]
}

public struct ArenaLeader: Codable, Sendable, Equatable, Identifiable {
    public let rank: Int
    public let playerId: String
    public let rating: Int
    public let league: String
    public let wins: Int
    public let losses: Int

    public var id: String { playerId }
}

public struct ArenaLeaderboard: Codable, Sendable, Equatable {
    public let players: [ArenaLeader]
    public let leagues: [League]
}
