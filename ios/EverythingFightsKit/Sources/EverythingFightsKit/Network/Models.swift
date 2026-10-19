import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct LoginResponse: Codable, Sendable, Equatable {
    public let token: String
    public let expiresAt: String
    public let playerId: String
}

public struct CoinBalance: Codable, Sendable, Equatable {
    public let owned: Int
    public let reserved: Int
    public let available: Int
}

public struct Holding: Codable, Sendable, Equatable {
    public let market: String
    public let owned: Int
    public let reserved: Int
    public let available: Int
}

public struct OrderInfo: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let market: String
    public let side: String
    public let price: Int
    public let quantity: Int
    public let remaining: Int
    public let state: String
    public let seq: Int
}

public struct Me: Codable, Sendable, Equatable {
    public let playerId: String
    public let coins: CoinBalance
    public let holdings: [Holding]
    public let openOrders: [OrderInfo]
}

public enum Side: String, Codable, Sendable { case buy, sell }

public struct OrderResult: Codable, Sendable, Equatable {
    public let seq: Int
    public let orderId: String?
    public let orderState: String?
    public let filledQty: Int?
    public let remainingQty: Int?
    public let tradeIds: [String]?
    public let releasedQty: Int?
}

public struct ClaimResult: Codable, Sendable, Equatable {
    public let seq: Int
    public let market: String
    public let claimsLeftToday: Int
}

public struct LeaderRow: Codable, Sendable, Equatable, Identifiable {
    public let rank: Int
    public let playerId: String
    public let fighters: Int
    public let units: Int

    public var id: String { playerId }
}

public struct Leaderboard: Codable, Sendable, Equatable {
    public let players: [LeaderRow]
    public let me: LeaderRow?
}
