import Foundation

/// Something the server still has to confirm. Its key is made once and reused on every retry.
public struct PendingAction: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: Codable, Sendable, Equatable {
        case claimScan(cardID: UUID, typeID: String)
        case placeOrder(market: String, side: Side, price: Int, quantity: Int)
        case cancelOrder(orderID: String)
    }

    public enum Status: Codable, Sendable, Equatable {
        /// Waiting to be sent (sent automatically when online).
        case queued
        /// Made offline. Prices may have moved, so it waits for you to confirm it.
        case draft
        case accepted(detail: String)
        case rejected(code: String)
    }

    public let id: UUID
    public let key: String
    public let kind: Kind
    public let createdAt: Date
    public var status: Status
    public var attempts: Int

    public init(kind: Kind, status: Status = .queued, createdAt: Date = Date(), id: UUID = UUID()) {
        self.id = id
        self.key = "act-\(id.uuidString.lowercased())"
        self.kind = kind
        self.createdAt = createdAt
        self.status = status
        self.attempts = 0
    }

    public var isOpen: Bool { status == .queued || status == .draft }
}
