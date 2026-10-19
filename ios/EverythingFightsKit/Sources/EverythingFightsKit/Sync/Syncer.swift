import Foundation

public struct SyncReport: Sendable, Equatable {
    public var sent = 0
    public var accepted = 0
    public var rejected = 0
    public var replayed = 0
    /// We stopped early because the server was unreachable. The rest waits for next time.
    public var stoppedOffline = false
}

/// Sends queued actions in order. Safe to run as often as you like: each action keeps its key,
/// so anything that already went through just gets replayed.
public struct Syncer: Sendable {
    public let api: APIClient
    public let catalog: Catalog

    public init(api: APIClient, catalog: Catalog) {
        self.api = api
        self.catalog = catalog
    }

    /// `persist` runs after each action, so a crash halfway loses nothing.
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
