import SwiftUI
import EverythingFightsKit

extension AppModel {
    func signIn(playerID: String) async {
        guard let url = URL(string: serverURL) else { lastSyncMessage = "That server address isn't valid."; return }
        do {
            let login = try await APIClient(transport: URLSessionTransport(baseURL: url)).devLogin(playerId: playerID)
            token = login.token
            Keychain.set(login.token, for: "token")
            state.playerID = login.playerId
            save()
            await sync()
            await refreshDaily()
        } catch {
            lastSyncMessage = describe(error)
        }
    }

    func signOut() {
        token = nil
        Keychain.set(nil, for: "token")
        me = nil
        claimsLeftToday = nil
        daily = nil
        activity = []
        arena = nil
        season = nil
        offers = OfferInbox()
        setBonuses = []
    }

    /// Sends whatever's queued, then pulls fresh balances.
    func sync() async {
        guard let api, token != nil, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        let store = self.store
        do {
            let (newState, report) = try await Syncer(api: api, catalog: catalog).run(state) { s in try store.save(s) }
            state = newState
            me = try? await api.me()
            lastSyncMessage = report.stoppedOffline
                ? "Offline. \(state.queued.count) waiting to send."
                : "Synced\(report.accepted > 0 ? ": \(report.accepted) sent" : "")."
        } catch {
            if (error as? APIError) == .unauthorized { signOut() }
            lastSyncMessage = describe(error)
        }
    }

    /// Everything a fresh launch (or pull-to-refresh) needs.
    func refreshAll() async {
        guard !isDemo else { return }
        await sync()
        await refreshMarketList()
        await refreshDaily()
        await refreshActivity()
        await refreshOffers()
        await refreshSetBonuses()
    }
}
