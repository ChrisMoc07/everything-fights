import Foundation

/// A set bonus, as the server counts it: tradable units you own, not scans.
public struct SetBonus: Codable, Sendable, Equatable, Identifiable {
    public struct Slot: Codable, Sendable, Equatable {
        public let id: String
        public let owned: Bool
    }

    public let id: String
    public let name: String
    public let reward: Int
    public let fighters: [Slot]
    public let owned: Int
    public let total: Int
    public let complete: Bool
    public let claimed: Bool

    public var claimable: Bool { complete && !claimed }

    /// The same set, paid out. For updating the screen before the server answers.
    public func markedClaimed() -> SetBonus {
        SetBonus(id: id, name: name, reward: reward, fighters: fighters, owned: owned, total: total, complete: complete, claimed: true)
    }
    public var fraction: Double { total == 0 ? 0 : Double(owned) / Double(total) }
    /// Who you still need, by id.
    public var missing: [String] { fighters.filter { !$0.owned }.map(\.id) }
}

struct SetList: Codable, Sendable { let sets: [SetBonus] }

extension Array where Element == SetBonus {
    /// Claimable first, then closest to done.
    public var byUrgency: [SetBonus] {
        sorted { a, b in
            if a.claimable != b.claimable { return a.claimable }
            if a.claimed != b.claimed { return !a.claimed }
            return a.fraction > b.fraction
        }
    }
}

extension APIClient {
    public func sets() async throws -> [SetBonus] {
        try await call("GET", "/v1/sets", decoding: SetList.self).value.sets
    }

    /// Pays once per set. Safe to retry.
    public func claimSet(_ id: String) async throws -> Replayable<SetBonus> {
        try await call("POST", "/v1/sets/\(id)/claim", decoding: SetBonus.self)
    }
}
