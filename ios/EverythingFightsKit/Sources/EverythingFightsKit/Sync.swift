import Foundation

/// Something the player did that the server has to confirm. Each action gets its idempotency key
/// once, when it is created, and keeps it through every retry.
public struct PendingAction: Codable, Sendable, Equatable, Identifiable {
    public enum Kind: Codable, Sendable, Equatable {
        case claimScan(cardID: UUID, typeID: String)
        case placeOrder(market: String, side: Side, price: Int, quantity: Int)
        case cancelOrder(orderID: String)
    }

    public enum Status: Codable, Sendable, Equatable {
        /// Waiting to be sent (sent automatically when online).
        case queued
        /// An order made while offline. Prices may have moved, so it is never sent until the player confirms it.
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

/// Everything the app keeps on the device. Saved after every change.
public struct GameState: Codable, Sendable, Equatable {
    public var schema = 1
    public var playerID: String?
    public var cards: [PersonalCard] = []
    public var ownedUnits: [String: Int] = [:]
    public var actions: [PendingAction] = []
    public var allowance = ScanAllowance()
    public var coins: Int?
    public var lastSync: Date?

    public init() {}

    // MARK: actions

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

    public var queued: [PendingAction] { actions.filter { $0.status == .queued } }
    public var drafts: [PendingAction] { actions.filter { $0.status == .draft } }
}

public struct SyncReport: Sendable, Equatable {
    public var sent = 0
    public var accepted = 0
    public var rejected = 0
    public var replayed = 0
    /// Set when sending stopped early because the server couldn't be reached. Everything after it waits.
    public var stoppedOffline = false
}

/// Sends queued actions in order and records each outcome. Safe to run any number of times:
/// keys are fixed per action, so a request whose answer was lost is simply replayed by the server.
public struct Syncer: Sendable {
    public let api: APIClient
    public let catalog: Catalog

    public init(api: APIClient, catalog: Catalog) {
        self.api = api
        self.catalog = catalog
    }

    /// - Parameter persist: called after every resolved action, so a crash mid-sync loses nothing.
    public func run(_ start: GameState, persist: (GameState) async throws -> Void = { _ in }) async throws -> (GameState, SyncReport) {
        var state = start
        var report = SyncReport()
        for action in start.actions where action.status == .queued {
            guard let i = state.actions.firstIndex(where: { $0.id == action.id }) else { continue }
            state.actions[i].attempts += 1
            report.sent += 1
            do {
                let detail: String
                var replayed = false
                switch action.kind {
                case let .claimScan(cardID, typeID):
                    let r = try await api.claimScan(fighterType: typeID, claimId: action.key)
                    replayed = r.replayed
                    detail = "claimed \(r.value.market)"
                    setClaim(&state, cardID, .claimed)
                case let .placeOrder(market, side, price, quantity):
                    let r = try await api.placeOrder(market: market, side: side, price: price, quantity: quantity, key: action.key)
                    replayed = r.replayed
                    detail = "\(r.value.orderId ?? "?") \(r.value.orderState ?? "")"
                case let .cancelOrder(orderID):
                    let r = try await api.cancelOrder(orderID, key: action.key)
                    replayed = r.replayed
                    detail = "canceled \(orderID)"
                }
                state.actions[i].status = .accepted(detail: detail)
                report.accepted += 1
                if replayed { report.replayed += 1 }
            } catch let e as APIError where e.isRetryable {
                report.stoppedOffline = true
                try await persist(state)
                return (state, report)
            } catch let APIError.rejected(_, code) {
                state.actions[i].status = .rejected(code: code)
                report.rejected += 1
                if case let .claimScan(cardID, _) = action.kind { setClaim(&state, cardID, .rejected(reason: code)) }
            }
            try await persist(state)
        }
        // refresh balances from the server's view
        if let me = try? await api.me() {
            state.coins = me.coins.available
            var book = CollectionBook(catalog: catalog, cards: state.cards, ownedUnits: state.ownedUnits)
            book.applyServerHoldings(Dictionary(me.holdings.map { ($0.market, $0.owned) }, uniquingKeysWith: +))
            state.ownedUnits = book.ownedUnits
            state.lastSync = Date()
            try await persist(state)
        }
        return (state, report)
    }

    private func setClaim(_ state: inout GameState, _ cardID: UUID, _ status: ClaimStatus) {
        if let j = state.cards.firstIndex(where: { $0.id == cardID }) { state.cards[j].claim = status }
    }
}

/// Saves the game state as one JSON file, written atomically (never half a file).
public struct FileStore: Sendable {
    public let url: URL

    public init(directory: URL) {
        url = directory.appendingPathComponent("game-state.json")
    }

    public func load() throws -> GameState {
        guard FileManager.default.fileExists(atPath: url.path) else { return GameState() }
        // default date strategy: exact round-trip (ISO-8601 would drop sub-second precision)
        return try JSONDecoder().decode(GameState.self, from: Data(contentsOf: url))
    }

    public func save(_ state: GameState) throws {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try e.encode(state).write(to: url, options: .atomic)
    }
}
