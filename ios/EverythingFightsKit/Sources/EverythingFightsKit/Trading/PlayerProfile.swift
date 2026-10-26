import Foundation

/// Someone else, as anyone can see them: their fighters and arena record. Never their coins.
public struct PlayerProfile: Codable, Sendable, Equatable, Identifiable {
    public struct Entry: Codable, Sendable, Equatable {
        public let id: String
        public let count: Int
    }

    public struct ArenaSummary: Codable, Sendable, Equatable {
        public let rating: Int
        public let league: String
        public let wins: Int
        public let losses: Int
    }

    public let playerId: String
    public let binder: [Entry]
    public let distinct: Int
    public let units: Int
    public let completeSets: [String]
    public let arena: ArenaSummary?

    public var id: String { playerId }

    public func count(of typeID: String) -> Int { binder.first { $0.id == typeID }?.count ?? 0 }

    /// Fighters they have that you don't: the obvious things to ask for.
    public func youLack(_ mine: [String: Int]) -> [String] {
        binder.map(\.id).filter { (mine[$0] ?? 0) == 0 }
    }
}

extension APIClient {
    public func player(_ id: String) async throws -> PlayerProfile {
        let safe = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        return try await call("GET", "/v1/players/\(safe)", decoding: PlayerProfile.self).value
    }
}
