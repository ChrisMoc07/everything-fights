import Foundation

extension APIClient {
    public func arenaMe() async throws -> ArenaProfile {
        try await call("GET", "/v1/arena/me", decoding: ArenaProfile.self).value
    }

    public func setArenaDefense(_ team: [String]) async throws -> ArenaProfile {
        try await call("PUT", "/v1/arena/defense", body: ["team": team], decoding: ArenaProfile.self).value
    }

    public func arenaOpponents() async throws -> [ArenaOpponent] {
        try await call("GET", "/v1/arena/opponents", decoding: ArenaOpponents.self).value.opponents
    }

    /// The server picks the seed and runs the battle. The key makes a retry safe.
    public func arenaFight(opponent: String, team: [String], key: String) async throws -> Replayable<ArenaFight> {
        try await call("POST", "/v1/arena/fights", body: ["opponent": opponent, "team": team], key: key, decoding: ArenaFight.self)
    }

    public func arenaBattle(_ id: Int) async throws -> ArenaFight {
        try await call("GET", "/v1/arena/fights/\(id)", decoding: ArenaFight.self).value
    }

    public func arenaLeaderboard(limit: Int = 50) async throws -> ArenaLeaderboard {
        try await call("GET", "/v1/arena/leaderboard?limit=\(limit)", decoding: ArenaLeaderboard.self).value
    }
}
