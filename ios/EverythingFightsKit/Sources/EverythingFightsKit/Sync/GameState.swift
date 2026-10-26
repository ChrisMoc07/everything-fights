import Foundation

/// Everything saved on the phone. Written after every change.
public struct GameState: Codable, Sendable, Equatable {
    public var schema = 2
    public var playerID: String?
    public var cards: [PersonalCard] = []
    public var ownedUnits: [String: Int] = [:]
    public var actions: [PendingAction] = []
    public var allowance = ScanAllowance()
    public var coins: Int?
    public var lastSync: Date?
    /// XP, quests, achievements, streaks. New in schema 2.
    public var progress = Progression()
    public var gauntlet: GauntletRun?
    public var onboarded = false
    public var watchlist = Watchlist()
    /// Fighter types you've opened since finding them. The rest wear a NEW tag.
    public var seenTypes: Set<String> = []

    public init() {}

    // older saves are missing newer keys, so everything is optional on the way in
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        schema = try c.decodeIfPresent(Int.self, forKey: .schema) ?? 1
        playerID = try c.decodeIfPresent(String.self, forKey: .playerID)
        cards = try c.decodeIfPresent([PersonalCard].self, forKey: .cards) ?? []
        ownedUnits = try c.decodeIfPresent([String: Int].self, forKey: .ownedUnits) ?? [:]
        actions = try c.decodeIfPresent([PendingAction].self, forKey: .actions) ?? []
        allowance = try c.decodeIfPresent(ScanAllowance.self, forKey: .allowance) ?? ScanAllowance()
        coins = try c.decodeIfPresent(Int.self, forKey: .coins)
        lastSync = try c.decodeIfPresent(Date.self, forKey: .lastSync)
        progress = try c.decodeIfPresent(Progression.self, forKey: .progress) ?? Progression()
        gauntlet = try c.decodeIfPresent(GauntletRun.self, forKey: .gauntlet)
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? !cards.isEmpty
        watchlist = try c.decodeIfPresent(Watchlist.self, forKey: .watchlist) ?? Watchlist()
        // older saves: everything they already had counts as seen
        seenTypes = try c.decodeIfPresent(Set<String>.self, forKey: .seenTypes) ?? Set(cards.map(\.typeID))
        schema = 2
    }

    /// Feeds an event into progression and returns what to celebrate.
    @discardableResult
    public mutating func record(_ event: GameEvent, catalog: Catalog, on date: Date = Date()) -> [Reward] {
        let book = CollectionBook(catalog: catalog, cards: cards, ownedUnits: ownedUnits)
        return progress.apply(event, book: book, on: date)
    }

    /// A new find: the card is saved locally right away and its claim is queued.
    public mutating func recordScan(_ card: PersonalCard) {
        var c = card
        c.claim = .pending
        cards.append(c)
        ownedUnits[c.typeID] = max(ownedUnits[c.typeID] ?? 0, 1)
        actions.append(PendingAction(kind: .claimScan(cardID: c.id, typeID: c.typeID)))
    }

    /// Orders placed while offline become drafts; online ones are queued to send now.
    public mutating func placeOrder(market: String, side: Side, price: Int, quantity: Int, online: Bool) -> PendingAction {
        let a = PendingAction(kind: .placeOrder(market: market, side: side, price: price, quantity: quantity),
                              status: online ? .queued : .draft)
        actions.append(a)
        return a
    }

    public mutating func cancelOrder(_ orderID: String) {
        actions.append(PendingAction(kind: .cancelOrder(orderID: orderID)))
    }

    public mutating func confirmDraft(_ id: UUID) {
        if let i = actions.firstIndex(where: { $0.id == id }), actions[i].status == .draft { actions[i].status = .queued }
    }

    public mutating func discardDraft(_ id: UUID) {
        actions.removeAll { $0.id == id && $0.status == .draft }
    }

    /// Found but not looked at yet.
    public func isNew(_ typeID: String) -> Bool {
        !seenTypes.contains(typeID) && cards.contains { $0.typeID == typeID }
    }

    public var newTypeCount: Int { Set(cards.map(\.typeID)).subtracting(seenTypes).count }

    public mutating func markSeen(_ typeID: String) { seenTypes.insert(typeID) }

    public var queued: [PendingAction] { actions.filter { $0.status == .queued } }
    public var drafts: [PendingAction] { actions.filter { $0.status == .draft } }
}
