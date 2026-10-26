import Foundation

/// One side of a deal: some coins and some fighters (catalog id -> count).
public struct Stake: Codable, Sendable, Equatable, Hashable {
    public var coins: Int
    public var fighters: [String: Int]

    public init(coins: Int = 0, fighters: [String: Int] = [:]) {
        self.coins = coins
        self.fighters = fighters
    }

    public var isEmpty: Bool { coins == 0 && fighters.values.allSatisfy { $0 == 0 } }

    /// "2 × Mug, Cat + 50 coins"
    public func describe(_ catalog: Catalog) -> String {
        var parts = fighters.sorted { $0.key < $1.key }.filter { $0.value > 0 }.map { id, n in
            let name = catalog.type(id)?.name ?? id
            return n == 1 ? name : "\(n) × \(name)"
        }
        if coins > 0 { parts.append("\(coins) coins") }
        return parts.isEmpty ? "nothing" : parts.joined(separator: ", ")
    }

    /// What it's worth at the given prices (catalog value when there's no price).
    public func value(_ catalog: Catalog, prices: [String: Int] = [:]) -> Int {
        coins + fighters.reduce(0) { sum, f in
            sum + f.value * (prices[f.key] ?? catalog.type(f.key)?.catalogValue ?? 0)
        }
    }

    var json: [String: Any] {
        ["coins": coins, "fighters": fighters.filter { $0.value > 0 }]
    }
}

public struct TradeOffer: Codable, Sendable, Equatable, Identifiable {
    public enum Status: String, Codable, Sendable { case open, accepted, declined, canceled, expired }

    public let id: Int
    public let from: String
    public let to: String
    /// What the sender hands over.
    public let give: Stake
    /// What the sender asks for.
    public let want: Stake
    public let note: String
    public let status: Status
    public let createdAt: String
    public let expiresAt: String
    public let resolvedAt: String?

    public var expiresDate: Date? { ISO8601DateFormatter.withFractions.date(from: expiresAt) }

    public func with(status: Status, at date: Date = Date()) -> TradeOffer {
        TradeOffer(id: id, from: from, to: to, give: give, want: want, note: note, status: status, createdAt: createdAt,
                   expiresAt: expiresAt, resolvedAt: ISO8601DateFormatter.withFractions.string(from: date))
    }

    /// Seen from `me`: who's on the other end, what you'd give and what you'd get.
    public func view(for me: String) -> (other: String, youGive: Stake, youGet: Stake, incoming: Bool) {
        me == to ? (from, want, give, true) : (to, give, want, false)
    }
}

public struct OfferInbox: Codable, Sendable, Equatable {
    public let incoming: [TradeOffer]
    public let outgoing: [TradeOffer]

    public init(incoming: [TradeOffer] = [], outgoing: [TradeOffer] = []) {
        self.incoming = incoming
        self.outgoing = outgoing
    }

    /// Offers waiting on you. Drives the badge.
    public var waiting: [TradeOffer] { incoming.filter { $0.status == .open } }

    /// Swaps one offer for an updated copy, wherever it is.
    public func replacing(_ o: TradeOffer) -> OfferInbox {
        OfferInbox(incoming: incoming.map { $0.id == o.id ? o : $0 }, outgoing: outgoing.map { $0.id == o.id ? o : $0 })
    }

    /// A new offer you just sent goes on top.
    public func adding(outgoing o: TradeOffer) -> OfferInbox {
        OfferInbox(incoming: incoming, outgoing: [o] + outgoing.filter { $0.id != o.id })
    }
}

extension APIClient {
    public func offers() async throws -> OfferInbox {
        try await call("GET", "/v1/offers", decoding: OfferInbox.self).value
    }

    public func sendOffer(to: String, give: Stake, want: Stake, note: String = "", key: String) async throws -> Replayable<TradeOffer> {
        try await call("POST", "/v1/offers", body: ["to": to, "give": give.json, "want": want.json, "note": note],
                       key: key, decoding: TradeOffer.self)
    }

    public func acceptOffer(_ id: Int) async throws -> Replayable<TradeOffer> {
        try await call("POST", "/v1/offers/\(id)/accept", decoding: TradeOffer.self)
    }

    public func declineOffer(_ id: Int) async throws -> TradeOffer {
        try await call("POST", "/v1/offers/\(id)/decline", decoding: TradeOffer.self).value
    }

    public func cancelOffer(_ id: Int) async throws -> TradeOffer {
        try await call("POST", "/v1/offers/\(id)/cancel", decoding: TradeOffer.self).value
    }
}
