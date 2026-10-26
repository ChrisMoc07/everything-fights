import Foundation

/// One line in the inbox: a trade, a reward, or an arena fight.
public struct ActivityItem: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: String, Codable, Sendable { case trade, reward, arena, swap, other }

    public let id: String
    public let at: String
    public let kind: Kind
    // trade
    public let side: String?
    public let market: String?
    public let price: Int?
    public let quantity: Int?
    // reward
    public let source: String?
    public let coins: Int?
    public let units: Int?
    // arena
    public let role: String?
    public let opponent: String?
    public let result: String?
    public let delta: Int?
    public let battleId: Int?
    // swap
    public let with: String?
    public let gave: Stake?
    public let got: Stake?

    public init(id: String, at: String, kind: Kind, side: String? = nil, market: String? = nil, price: Int? = nil, quantity: Int? = nil,
                source: String? = nil, coins: Int? = nil, units: Int? = nil, role: String? = nil, opponent: String? = nil,
                result: String? = nil, delta: Int? = nil, battleId: Int? = nil, with: String? = nil, gave: Stake? = nil, got: Stake? = nil) {
        self.id = id; self.at = at; self.kind = kind; self.side = side; self.market = market; self.price = price
        self.quantity = quantity; self.source = source; self.coins = coins; self.units = units; self.role = role
        self.opponent = opponent; self.result = result; self.delta = delta; self.battleId = battleId
        self.with = with; self.gave = gave; self.got = got
    }

    enum CodingKeys: String, CodingKey {
        case id, at, kind, side, market, price, quantity, source, coins, units, role, opponent, result, delta, battleId, with, gave, got
    }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        at = try c.decode(String.self, forKey: .at)
        // a newer server can add kinds; show those as "other" instead of failing the whole feed
        kind = (try? c.decode(Kind.self, forKey: .kind)) ?? .other
        side = try c.decodeIfPresent(String.self, forKey: .side)
        market = try c.decodeIfPresent(String.self, forKey: .market)
        price = try c.decodeIfPresent(Int.self, forKey: .price)
        quantity = try c.decodeIfPresent(Int.self, forKey: .quantity)
        source = try c.decodeIfPresent(String.self, forKey: .source)
        coins = try c.decodeIfPresent(Int.self, forKey: .coins)
        units = try c.decodeIfPresent(Int.self, forKey: .units)
        role = try c.decodeIfPresent(String.self, forKey: .role)
        opponent = try c.decodeIfPresent(String.self, forKey: .opponent)
        result = try c.decodeIfPresent(String.self, forKey: .result)
        delta = try c.decodeIfPresent(Int.self, forKey: .delta)
        battleId = try c.decodeIfPresent(Int.self, forKey: .battleId)
        with = try c.decodeIfPresent(String.self, forKey: .with)
        gave = try c.decodeIfPresent(Stake.self, forKey: .gave)
        got = try c.decodeIfPresent(Stake.self, forKey: .got)
    }

    public var date: Date? { ISO8601DateFormatter.withFractions.date(from: at) ?? ISO8601DateFormatter().date(from: at) }

    public enum Tone: Sendable { case good, bad, neutral }

    /// Words for the row. Kept here (not in the view) so they're tested.
    public func describe(_ catalog: Catalog) -> (title: String, detail: String, symbol: String, tone: Tone) {
        func name(_ market: String?) -> String {
            guard let m = market, let id = m.components(separatedBy: "_v").first else { return "a fighter" }
            return catalog.type(id)?.name ?? id
        }
        switch kind {
        case .trade:
            let n = quantity ?? 1
            let what = n == 1 ? name(market) : "\(n) × \(name(market))"
            return side == "buy"
                ? ("Bought \(what)", "Paid \((price ?? 0) * n) coins", "bag.fill", .neutral)
                : ("Sold \(what)", "Got \((price ?? 0) * n) coins", "dollarsign.circle.fill", .good)
        case .reward:
            switch source {
            case "daily": return ("Daily reward", "+\(coins ?? 0) coins", "gift.fill", .good)
            case "starter": return ("Welcome gift", "+\(coins ?? 0) coins to start trading", "sparkles", .good)
            case "scan": return ("\(name(market)) claimed", "Your scan is now a tradable unit", "camera.viewfinder", .good)
            case "season": return ("Season reward", "+\(coins ?? 0) coins for where you finished", "flag.checkered", .good)
            case "set": return ("Set complete", "+\(coins ?? 0) coins", "square.grid.3x2.fill", .good)
            default:
                return coins != nil ? ("Bonus", "+\(coins ?? 0) coins", "star.fill", .good) : ("Bonus fighter", name(market), "star.fill", .good)
            }
        case .arena:
            let d = delta ?? 0
            let rating = d >= 0 ? "+\(d) rating" : "\(d) rating"
            let who = opponent ?? "someone"
            switch (role, result) {
            case ("defense", "win"): return ("Your defense held", "\(who) attacked and lost · \(rating)", "shield.lefthalf.filled", .good)
            case ("defense", "loss"): return ("\(who) beat your defense", rating, "shield.slash", .bad)
            case (_, "win"): return ("Beat \(who)", rating, "trophy.fill", .good)
            case (_, "loss"): return ("Lost to \(who)", rating, "xmark.shield", .bad)
            default: return ("Draw with \(who)", rating, "equal.circle", .neutral)
            }
        case .swap:
            let who = with ?? "someone"
            return ("Traded with \(who)", "Gave \((gave ?? Stake()).describe(catalog)) · got \((got ?? Stake()).describe(catalog))",
                    "arrow.left.arrow.right.circle.fill", .good)
        case .other:
            return ("Something happened", "Update the app to see it", "questionmark.circle", .neutral)
        }
    }
}

public struct ActivityFeed: Codable, Sendable, Equatable {
    public let items: [ActivityItem]
}

extension APIClient {
    public func activity(limit: Int = 50) async throws -> [ActivityItem] {
        try await call("GET", "/v1/me/activity?limit=\(limit)", decoding: ActivityFeed.self).value.items
    }
}
