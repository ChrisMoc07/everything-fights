import Foundation

/// An offer being put together on the phone. Checks it before it goes anywhere.
public struct OfferDraft: Sendable, Equatable {
    public var to: String
    public var give = Stake()
    public var want = Stake()
    public var note = ""

    public static let maxFightersPerSide = 6
    public static let maxNote = 140

    public init(to: String = "") { self.to = to }

    public enum Problem: String, Sendable, Equatable {
        case noRecipient, toYourself, empty, tooManyFighters, noteTooLong, cantAffordCoins, dontOwnFighters
    }

    /// What's wrong with it, given what you can spend. Empty means it's good to send.
    public func problems(me: String, coinsAvailable: Int, fightersAvailable: [String: Int]) -> [Problem] {
        var out: [Problem] = []
        let who = to.trimmingCharacters(in: .whitespaces)
        if who.isEmpty { out.append(.noRecipient) }
        if who == me { out.append(.toYourself) }
        if give.isEmpty && want.isEmpty { out.append(.empty) }
        if give.fighters.count > Self.maxFightersPerSide || want.fighters.count > Self.maxFightersPerSide { out.append(.tooManyFighters) }
        if note.count > Self.maxNote { out.append(.noteTooLong) }
        if give.coins > coinsAvailable { out.append(.cantAffordCoins) }
        if give.fighters.contains(where: { $0.value > (fightersAvailable[$0.key] ?? 0) }) { out.append(.dontOwnFighters) }
        return out
    }

    /// The offer this draft becomes, before the server has numbered it. Demo mode keeps these.
    public func asOffer(id: Int, from me: String, now: Date = Date(), ttlHours: Double = 72) -> TradeOffer {
        let f = ISO8601DateFormatter.withFractions
        return TradeOffer(id: id, from: me, to: to.trimmingCharacters(in: .whitespaces), give: give, want: want, note: note, status: .open,
                          createdAt: f.string(from: now), expiresAt: f.string(from: now.addingTimeInterval(ttlHours * 3600)), resolvedAt: nil)
    }

    /// Adds or removes one of a fighter on a side. Zero drops it.
    public mutating func bump(_ id: String, by n: Int, giving: Bool) {
        var s = giving ? give : want
        let v = max(0, (s.fighters[id] ?? 0) + n)
        s.fighters[id] = v == 0 ? nil : v
        if giving { give = s } else { want = s }
    }
}

/// How even a deal looks at market prices, from your side.
public struct Fairness: Sendable, Equatable {
    public let youGive: Int
    public let youGet: Int

    public init(youGive: Int, youGet: Int) {
        self.youGive = youGive
        self.youGet = youGet
    }

    public enum Verdict: String, Sendable { case great, fair, poor }

    /// -1 (you lose everything) ... 0 (even) ... +1 (you only gain).
    public var balance: Double {
        let total = youGive + youGet
        return total == 0 ? 0 : Double(youGet - youGive) / Double(total)
    }

    public var verdict: Verdict {
        balance > 0.15 ? .great : balance < -0.15 ? .poor : .fair
    }
}
