import Foundation

/// How a catalog slot looks in the collection book.
public enum SlotState: Equatable, Sendable {
    /// Never found. A silhouette that glows in its rarity color (commons don't glow).
    case missing(glow: String?, symbol: String)
    /// Found once but none owned now (you sold it). Greyed-out photo.
    case discoveredNotOwned(cards: Int)
    /// You own at least one.
    case owned(cards: Int)
}

public struct SetProgress: Equatable, Sendable {
    public let set: FighterSet
    public let discovered: Int
    public let owned: Int
    public let total: Int
    public var complete: Bool { owned == total }
}

/// Your cards plus how many units of each fighter you own. "Discovered" and "owned" are
/// separate so selling never wipes out progress.
public struct CollectionBook: Sendable {
    public let catalog: Catalog
    public private(set) var cards: [PersonalCard]
    /// Units owned per fighter, from the server (or local finds that haven't synced yet).
    public private(set) var ownedUnits: [String: Int]

    public init(catalog: Catalog, cards: [PersonalCard] = [], ownedUnits: [String: Int] = [:]) {
        self.catalog = catalog
        self.cards = cards
        self.ownedUnits = ownedUnits
    }

    public mutating func add(_ card: PersonalCard) {
        cards.append(card)
        if ownedUnits[card.typeID] == nil || ownedUnits[card.typeID] == 0 {
            // a fresh local find counts as owned until the server says otherwise
            ownedUnits[card.typeID] = max(ownedUnits[card.typeID] ?? 0, 1)
        }
    }

    public mutating func update(_ card: PersonalCard) {
        if let i = cards.firstIndex(where: { $0.id == card.id }) { cards[i] = card }
    }

    /// Replace owned counts with the server's holdings (market name -> owned).
    public mutating func applyServerHoldings(_ holdings: [String: Int]) {
        var owned: [String: Int] = [:]
        for t in catalog.types { owned[t.id] = holdings[catalog.market(for: t)] ?? 0 }
        // unsynced local finds still count until their claim resolves
        for c in cards where c.claim == .local || c.claim == .pending { owned[c.typeID] = max(owned[c.typeID] ?? 0, 1) }
        ownedUnits = owned
    }

    public func cards(of typeID: String) -> [PersonalCard] { cards.filter { $0.typeID == typeID } }

    public func state(of type: FighterType) -> SlotState {
        let n = cards(of: type.id).count
        if (ownedUnits[type.id] ?? 0) > 0 { return .owned(cards: n) }
        if n > 0 { return .discoveredNotOwned(cards: n) }
        let info = catalog.info(type.tier)
        return .missing(glow: info.glow, symbol: info.symbol)
    }

    public func progress() -> [SetProgress] {
        catalog.sets.map { s in
            let types = catalog.types(in: s.id)
            return SetProgress(
                set: s,
                discovered: types.filter { !cards(of: $0.id).isEmpty }.count,
                owned: types.filter { (ownedUnits[$0.id] ?? 0) > 0 }.count,
                total: types.count
            )
        }
    }

    public var discoveredCount: Int { Set(cards.map(\.typeID)).count }

    /// The rarest fighters you haven't found yet.
    public func mostWanted(limit: Int = 3) -> [FighterType] {
        catalog.types
            .filter { cards(of: $0.id).isEmpty }
            .sorted { ($0.tier, $0.catalogValue) > ($1.tier, $1.catalogValue) }
            .prefix(limit)
            .map { $0 }
    }
}
