import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct PriceLevel: Codable, Sendable, Equatable {
    public let price: Int
    public let quantity: Int
    public let orders: Int
}

public struct PublicTrade: Codable, Sendable, Equatable {
    public let id: String
    public let seq: Int
    public let price: Int
    public let quantity: Int
}

public struct MarketSnapshot: Codable, Sendable, Equatable {
    public let market: String
    public let bids: [PriceLevel]
    public let asks: [PriceLevel]
    public let recentTrades: [PublicTrade]

    public var bestBid: Int? { bids.first?.price }
    public var bestAsk: Int? { asks.first?.price }
}

public struct Candle: Codable, Sendable, Equatable, Identifiable {
    public let t: Int
    public let open: Int
    public let high: Int
    public let low: Int
    public let close: Int
    public let volume: Int
    public let trades: Int

    public var id: Int { t }
    public var date: Date { Date(timeIntervalSince1970: TimeInterval(t)) }
}

public struct PriceHistory: Codable, Sendable, Equatable {
    public let market: String
    public let bucket: Int
    public let candles: [Candle]
}

public struct MarketSummary: Codable, Sendable, Equatable, Identifiable {
    public let market: String
    public let last: Int?
    public let change24h: Double?
    public let volume24h: Int
    public let bestBid: Int?
    public let bestAsk: Int?
    public let spark: [Int]

    public var id: String { market }
}

public struct MarketsOverview: Codable, Sendable, Equatable {
    public let markets: [MarketSummary]
}
