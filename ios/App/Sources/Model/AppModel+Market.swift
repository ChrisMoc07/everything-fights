import SwiftUI
import EverythingFightsKit

extension AppModel {
    func market(_ market: String) async -> MarketSnapshot? {
        if isDemo { return DemoData.snapshot(market: market, catalog: catalog) }
        return try? await api?.market(market)
    }

    func history(_ market: String, bucket: Int) async -> PriceHistory? {
        let limit = bucket >= 86400 ? 30 : 48
        if isDemo { return DemoData.history(market: market, catalog: catalog, bucket: bucket, limit: limit) }
        return try? await api?.history(market, bucket: bucket, limit: limit)
    }

    func refreshMarketList() async {
        if let list = try? await api?.markets() { marketList = list.markets }
        checkAlerts()
    }

    func summary(for type: FighterType) -> MarketSummary? {
        let m = catalog.market(for: type)
        return marketList.first { $0.market == m }
    }

    func refreshLeaderboard() async {
        guard let api else { return }
        if let b = try? await api.leaderboard(limit: 25) { leaderboard = b }
    }

    /// Online orders go out now. Offline ones become drafts you confirm later.
    func placeOrder(market: String, side: Side, price: Int, quantity: Int) async {
        celebrate(state.record(.orderPlaced, catalog: catalog))
        Haptics.shared.tap(0.5)
        SoundPlayer.shared.play(.coin)
        if isDemo {
            lastSyncMessage = "Demo mode: order not sent."
            return
        }
        _ = state.placeOrder(market: market, side: side, price: price, quantity: quantity, online: token != nil)
        save()
        await sync()
    }

    func cancelOrder(_ id: String) async {
        state.cancelOrder(id)
        save()
        await sync()
    }

    func confirmDraft(_ id: UUID) async {
        state.confirmDraft(id)
        save()
        await sync()
    }

    func discardDraft(_ id: UUID) {
        state.discardDraft(id)
        save()
    }

    // MARK: watchlist

    var watchedTypes: [FighterType] { state.watchlist.typeIDs.compactMap { catalog.type($0) } }

    func isWatched(_ type: FighterType) -> Bool { state.watchlist.contains(type.id) }

    func toggleWatch(_ type: FighterType) {
        state.watchlist.toggle(type.id)
        save()
        Haptics.shared.selection()
        SoundPlayer.shared.play(.toggle, volume: 0.6)
    }

    func addAlert(_ type: FighterType, direction: PriceAlert.Direction, price: Int) {
        guard state.watchlist.addAlert(typeID: type.id, direction: direction, price: price) != nil else { return }
        save()
        Haptics.shared.tap(0.4)
        checkAlerts()
    }

    func removeAlert(_ id: UUID) {
        state.watchlist.removeAlert(id)
        save()
    }

    func rearmAlert(_ id: UUID) {
        state.watchlist.rearm(id)
        save()
        checkAlerts()
    }

    /// Looks at the latest prices and pops a toast for every alert that just went off.
    func checkAlerts() {
        let fired = state.watchlist.check(marketList, catalog: catalog)
        guard !fired.isEmpty else { return }
        save()
        for a in fired {
            let name = catalog.type(a.typeID)?.name ?? a.typeID
            let last = catalog.type(a.typeID).flatMap { summary(for: $0)?.last } ?? a.price
            toast("\(name) is \(a.direction == .above ? "up" : "down") to \(last)",
                  "Your alert at \(a.price) went off", symbol: a.direction == .above ? "arrow.up.right" : "arrow.down.right",
                  color: a.direction == .above ? Theme.positive : Theme.negative)
        }
        Haptics.shared.success()
        SoundPlayer.shared.play(.coin)
    }
}
